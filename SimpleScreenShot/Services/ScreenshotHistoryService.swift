import AppKit
import ImageIO
import Observation
import UniformTypeIdentifiers

struct HistoryEntry: Codable, Identifiable {
    let id: UUID
    let filename: String
    let source: String
    let capturedAt: Date
}

@MainActor @Observable
final class ScreenshotHistoryService {
    private(set) var entries: [HistoryEntry] = []
    private(set) var errorMessage: String?
    private var directory: URL?
    private var isReady = false

    init(directory: URL? = nil) {
        do {
            let folder: URL
            if let directory {
                folder = directory
            } else {
                let support = try FileManager.default.url(for: .applicationSupportDirectory,
                                                          in: .userDomainMask,
                                                          appropriateFor: nil, create: true)
                folder = support.appendingPathComponent("SimpleScreenShot/History", isDirectory: true)
            }
            // Only this user can open the folder that holds the unredacted originals (like clipboard history).
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            self.directory = folder
            let index = folder.appendingPathComponent("history.json")
            if FileManager.default.fileExists(atPath: index.path) {
                entries = try JSONDecoder().decode([HistoryEntry].self, from: Data(contentsOf: index))
            }
            isReady = true
        } catch {
            errorMessage = "Could not load screenshot history: \(error.localizedDescription)"
        }
    }

    func fileURL(for entry: HistoryEntry) -> URL? {
        directory?.appendingPathComponent("\(entry.id.uuidString).png")
    }

    /// Stores `screenshot` as the newest entry, then trims the history to its limit. Returns the new entry,
    /// or nil when history is off or the screenshot could not be stored.
    @discardableResult
    func add(_ screenshot: CapturedScreenshot) async -> HistoryEntry? {
        guard UserDefaults.standard.object(forKey: "historyEnabled") as? Bool ?? true else { return nil }
        guard isReady, let directory else {
            errorMessage = errorMessage ?? "Screenshot history is unavailable."
            return nil
        }
        let entry: HistoryEntry
        do {
            let image = screenshot.image
            let data = try await Task.detached(priority: .utility) {
                try Self.pngData(image)
            }.value
            // History may have been turned off while the image was encoding.
            guard UserDefaults.standard.object(forKey: "historyEnabled") as? Bool ?? true else { return nil }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            entry = HistoryEntry(id: UUID(),
                                 filename: "Screenshot_\(formatter.string(from: screenshot.capturedAt)).png",
                                 source: screenshot.source, capturedAt: screenshot.capturedAt)
            let file = directory.appendingPathComponent("\(entry.id.uuidString).png")
            try data.write(to: file, options: .atomic)
            entries.insert(entry, at: 0)
            do {
                try saveIndex()
            } catch {
                entries.removeFirst()
                do {
                    try FileManager.default.removeItem(at: file)
                } catch let cleanupError {
                    throw HistoryError.indexAndCleanupFailed(error.localizedDescription, cleanupError.localizedDescription)
                }
                throw error
            }
        } catch {
            errorMessage = "Could not save screenshot history: \(error.localizedDescription)"
            return nil
        }
        trimToLimit()
        return entry
    }

    /// Removes the oldest entries beyond Settings › Maximum screenshots in one pass with a single index
    /// write, carrying on past images that cannot be removed. The new capture is already stored by then.
    private func trimToLimit() {
        let configured = UserDefaults.standard.object(forKey: "historyLimit") as? Int ?? 100
        let limit = max(1, configured)
        guard entries.count > limit else {
            errorMessage = nil
            return
        }
        let outcome = removeAll(Array(entries[limit...]))
        if outcome.failed > 0, let reason = outcome.firstError?.localizedDescription {
            let older = outcome.failed == 1 ? "an older screenshot" : "\(outcome.failed) older screenshots"
            errorMessage = "The screenshot was saved, but \(older) could not be removed to stay within the history limit: \(reason)"
        } else if let indexError = outcome.indexError {
            errorMessage = "Could not update the history index: \(indexError.localizedDescription)"
        } else {
            errorMessage = nil
        }
    }

    func delete(_ entry: HistoryEntry) {
        do {
            try remove(entry)
            errorMessage = nil
        } catch {
            errorMessage = "Could not delete history entry: \(error.localizedDescription)"
        }
    }

    /// Deletes every entry in `ids`. Keeps going when one fails, removes everything it can,
    /// writes the index once, and reports how many could not be deleted.
    func delete(_ ids: Set<UUID>) {
        let targets = entries.filter { ids.contains($0.id) }
        guard !targets.isEmpty else { return }
        let outcome = removeAll(targets)
        if outcome.failed > 0, let reason = outcome.firstError?.localizedDescription {
            errorMessage = targets.count == 1
                ? "Could not delete history entry: \(reason)"
                : "Could not delete \(outcome.failed) of \(targets.count) screenshots: \(reason)"
        } else if let indexError = outcome.indexError {
            errorMessage = "Could not update the history index: \(indexError.localizedDescription)"
        } else {
            errorMessage = nil
        }
    }

    func clear() {
        let targets = entries
        guard !targets.isEmpty else {
            errorMessage = nil
            return
        }
        let outcome = removeAll(targets)
        if outcome.failed > 0, let reason = outcome.firstError?.localizedDescription {
            errorMessage = "Could not clear screenshot history: \(outcome.failed) of \(targets.count) screenshots could not be deleted (\(reason))."
        } else if let indexError = outcome.indexError {
            errorMessage = "Could not clear screenshot history: \(indexError.localizedDescription)"
        } else {
            errorMessage = nil
        }
    }

    /// Copies the images of `entries` into `folder`, which the user chose, named after each entry's filename.
    /// Existing files are never overwritten: a clash gets " 2", " 3"… before the extension.
    /// Only `folder` is written to, and the file work runs off the main actor.
    func export(_ entries: [HistoryEntry], to folder: URL) async -> HistoryExportResult {
        var unavailable: [String] = []
        var items: [HistoryExportItem] = []
        for entry in entries {
            if let source = fileURL(for: entry) {
                items.append(HistoryExportItem(source: source, filename: entry.filename))
            } else {
                unavailable.append("\(entry.filename): \(HistoryError.unavailable.localizedDescription)")
            }
        }
        var result = await Task.detached(priority: .userInitiated) {
            Self.copyImages(items, into: folder)
        }.value
        result.failures.insert(contentsOf: unavailable, at: 0)
        return result
    }

    private func remove(_ entry: HistoryEntry) throws {
        try removeImage(of: entry)
        entries.removeAll { $0.id == entry.id }
        try saveIndex()
    }

    /// Deletes the images of `targets`, carrying on past failures, then drops every entry whose image is gone
    /// and writes the index once.
    private func removeAll(_ targets: [HistoryEntry]) -> HistoryRemovalOutcome {
        var outcome = HistoryRemovalOutcome()
        var removed = Set<UUID>()
        for entry in targets {
            do {
                try removeImage(of: entry)
                removed.insert(entry.id)
            } catch {
                outcome.failed += 1
                if outcome.firstError == nil { outcome.firstError = error }
            }
        }
        guard !removed.isEmpty else { return outcome }
        entries.removeAll { removed.contains($0.id) }
        do {
            try saveIndex()
        } catch {
            // The images are already gone, so keep them out of the list; the next save rewrites the index.
            outcome.indexError = error
        }
        return outcome
    }

    /// Deletes the app-managed image of `entry`. An image that is already missing counts as deleted.
    private func removeImage(of entry: HistoryEntry) throws {
        guard isReady, let file = fileURL(for: entry) else { throw HistoryError.unavailable }
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            try FileManager.default.removeItem(at: file)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            // Removed by something else in the meantime, which is the outcome we wanted.
        }
    }

    private func saveIndex() throws {
        guard let directory else { throw HistoryError.unavailable }
        let data = try JSONEncoder().encode(entries)
        try data.write(to: directory.appendingPathComponent("history.json"), options: .atomic)
    }

    nonisolated private static func pngData(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw HistoryError.encodingFailed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw HistoryError.encodingFailed }
        return data as Data
    }

    /// Copies each item into `folder`, reporting every item that could not be copied instead of stopping.
    nonisolated static func copyImages(_ items: [HistoryExportItem], into folder: URL) -> HistoryExportResult {
        var result = HistoryExportResult()
        for item in items {
            do {
                result.saved.append(try copyImage(at: item.source, named: exportName(for: item.filename), into: folder))
            } catch {
                result.failures.append("\(item.filename): \(error.localizedDescription)")
            }
        }
        return result
    }

    /// Copies `source` into `folder` as `name`, or as "name 2", "name 3"… when that name is taken.
    /// Never replaces an existing file, even one that appears while copying.
    nonisolated static func copyImage(at source: URL, named name: String, into folder: URL) throws -> URL {
        let manager = FileManager.default
        let stem = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        for number in 1...10_000 {
            var candidate = number == 1 ? name : "\(stem) \(number)"
            if number > 1, !pathExtension.isEmpty { candidate += ".\(pathExtension)" }
            let destination = folder.appendingPathComponent(candidate, isDirectory: false)
            if manager.fileExists(atPath: destination.path) { continue }
            do {
                try manager.copyItem(at: source, to: destination)
                return destination
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                continue
            }
        }
        throw HistoryError.noAvailableName
    }

    /// A file name that stays inside the destination folder: a single, visible path component ending in .png.
    nonisolated static func exportName(for filename: String) -> String {
        var name = filename
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        if name.isEmpty { name = "Screenshot" }
        if (name as NSString).pathExtension.lowercased() != "png" { name += ".png" }
        return name
    }
}

/// One history image to copy into a folder the user chose.
nonisolated struct HistoryExportItem: Sendable {
    let source: URL
    let filename: String
}

/// The outcome of copying history images into a folder.
nonisolated struct HistoryExportResult: Sendable {
    /// The files that were written, in the order they were requested.
    var saved: [URL] = []
    /// One "filename: reason" message for each image that could not be copied.
    var failures: [String] = []
}

/// What happened while deleting several history entries at once.
private struct HistoryRemovalOutcome {
    var failed = 0
    var firstError: Error?
    var indexError: Error?
}

/// Nonisolated so its messages are also available to the file copying that runs off the main actor.
nonisolated private enum HistoryError: LocalizedError {
    case unavailable
    case encodingFailed
    case indexAndCleanupFailed(String, String)
    case noAvailableName

    var errorDescription: String? {
        switch self {
        case .unavailable: "History storage is unavailable."
        case .encodingFailed: "The screenshot could not be encoded."
        case .indexAndCleanupFailed(let indexError, let cleanupError):
            "The history index could not be saved (\(indexError)), and its image could not be removed (\(cleanupError))."
        case .noAvailableName: "No unused file name was found in the chosen folder."
        }
    }
}

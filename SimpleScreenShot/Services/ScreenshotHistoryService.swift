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
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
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

    func add(_ screenshot: CapturedScreenshot) async {
        guard UserDefaults.standard.object(forKey: "historyEnabled") as? Bool ?? true else { return }
        guard isReady, let directory else {
            errorMessage = errorMessage ?? "Screenshot history is unavailable."
            return
        }
        do {
            let image = screenshot.image
            let data = try await Task.detached(priority: .utility) {
                try Self.pngData(image)
            }.value
            guard UserDefaults.standard.object(forKey: "historyEnabled") as? Bool ?? true else { return }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let entry = HistoryEntry(id: UUID(),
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
            let configured = UserDefaults.standard.object(forKey: "historyLimit") as? Int ?? 100
            let limit = max(1, configured)
            while entries.count > limit {
                try remove(entries[entries.count - 1])
            }
            errorMessage = nil
        } catch {
            errorMessage = "Could not save screenshot history: \(error.localizedDescription)"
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

    func clear() {
        do {
            while let entry = entries.last {
                try remove(entry)
            }
            errorMessage = nil
        } catch {
            errorMessage = "Could not clear screenshot history: \(error.localizedDescription)"
        }
    }

    private func remove(_ entry: HistoryEntry) throws {
        guard isReady, let file = fileURL(for: entry) else { throw HistoryError.unavailable }
        if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
        entries.removeAll { $0.id == entry.id }
        try saveIndex()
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
}

private enum HistoryError: LocalizedError {
    case unavailable
    case encodingFailed
    case indexAndCleanupFailed(String, String)

    var errorDescription: String? {
        switch self {
        case .unavailable: "History storage is unavailable."
        case .encodingFailed: "The screenshot could not be encoded."
        case .indexAndCleanupFailed(let indexError, let cleanupError):
            "The history index could not be saved (\(indexError)), and its image could not be removed (\(cleanupError))."
        }
    }
}

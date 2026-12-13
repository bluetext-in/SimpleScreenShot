import AppKit

@MainActor
enum SaveLocationService {
    private static let bookmarkKey = "defaultSaveFolderBookmark"
    private static let nameKey = "defaultSaveFolderName"

    static var folderName: String? { UserDefaults.standard.string(forKey: nameKey) }

    static func chooseFolder() throws -> Bool {
        let panel = NSOpenPanel()
        panel.message = "Choose the default folder for saved screenshots."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK else { return false }
        guard let url = panel.url else { throw SaveLocationError.missingFolder }
        let bookmark = try url.bookmarkData(options: .withSecurityScope,
                                            includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
        UserDefaults.standard.set(url.path, forKey: nameKey)
        return true
    }

    static func clearFolder() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: nameKey)
    }

    static func accessFolder() throws -> URL? {
        guard let bookmark = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, options: .withSecurityScope,
                          relativeTo: nil, bookmarkDataIsStale: &stale)
        guard url.startAccessingSecurityScopedResource() else { throw SaveLocationError.accessDenied }
        do {
            if stale {
                let refreshed = try url.bookmarkData(options: .withSecurityScope,
                                                     includingResourceValuesForKeys: nil, relativeTo: nil)
                UserDefaults.standard.set(refreshed, forKey: bookmarkKey)
                UserDefaults.standard.set(url.path, forKey: nameKey)
            }
        } catch {
            url.stopAccessingSecurityScopedResource()
            throw error
        }
        return url
    }
}

private enum SaveLocationError: LocalizedError {
    case accessDenied
    case missingFolder
    var errorDescription: String? {
        switch self {
        case .accessDenied: "The default save folder is no longer accessible. Choose it again in Settings."
        case .missingFolder: "The folder selection did not provide a location."
        }
    }
}

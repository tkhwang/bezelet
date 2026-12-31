import Foundation

public final class Settings {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var edge: Edge {
        get { defaults.string(forKey: "edge").flatMap(Edge.init) ?? .right }
        set { defaults.set(newValue.rawValue, forKey: "edge") }
    }

    /// Where along its edge the tape sits, from 0 (left or top) to 1.
    public var position: Double {
        get { defaults.object(forKey: "position") == nil ? 0.5 : min(max(defaults.double(forKey: "position"), 0), 1) }
        set { defaults.set(newValue, forKey: "position") }
    }

    public var hidesHandle: Bool {
        get { defaults.bool(forKey: "hidesHandle") }
        set { defaults.set(newValue, forKey: "hidesHandle") }
    }

    /// Never empty: falls back to Downloads.
    public var folders: [URL] {
        get {
            let paths = defaults.stringArray(forKey: "folders") ?? []
            guard !paths.isEmpty else {
                return [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)]
            }
            return paths.map { URL(fileURLWithPath: $0, isDirectory: true) }
        }
        set { defaults.set(newValue.map(\.path), forKey: "folders") }
    }

    /// The folder the island shows. Falls back to the first one when the chosen folder is gone from the list.
    public var selectedFolder: URL {
        get {
            let path = defaults.string(forKey: "selectedFolder")
            let folders = folders
            return folders.first { $0.path == path } ?? folders[0]
        }
        set { defaults.set(newValue.path, forKey: "selectedFolder") }
    }

    public func add(_ folder: URL) {
        guard !folders.contains(where: { $0.path == folder.path }) else { return }
        folders += [folder]
    }

    public func remove(_ folder: URL) {
        folders = folders.filter { $0.path != folder.path }
        displays[folder.path] = nil
    }

    /// By folder path.
    private var displays: [String: [String: String]] {
        get { defaults.dictionary(forKey: "displays") as? [String: [String: String]] ?? [:] }
        set { defaults.set(newValue, forKey: "displays") }
    }

    /// Each folder keeps its own: photos may be icons while downloads are a list.
    public func display(of folder: URL) -> FolderDisplay {
        FolderDisplay(stored: displays[folder.path] ?? [:])
    }

    public func setDisplay(_ display: FolderDisplay, of folder: URL) {
        displays[folder.path] = display.stored
    }
}

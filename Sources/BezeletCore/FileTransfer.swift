import Foundation

public enum FileTransfer {
    /// A path in `folder` that nothing occupies: "a.txt", then "a 2.txt", "a 3.txt"...
    public static func freeDestination(for source: URL, in folder: URL) -> URL {
        let ext = source.pathExtension
        let base = source.deletingPathExtension().lastPathComponent
        var candidate = folder.appendingPathComponent(source.lastPathComponent)
        var number = 2
        while (try? candidate.checkResourceIsReachable()) == true {
            candidate = folder.appendingPathComponent(ext.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(ext)")
            number += 1
        }
        return candidate
    }

    /// Whether dropping `source` on `folder` would change anything and is possible.
    public static func canTransfer(_ source: URL, to folder: URL) -> Bool {
        let from = entry(source)
        let to = folder.resolvingSymlinksInPath().standardizedFileURL
        guard from.deletingLastPathComponent().path != to.path, !(to.path + "/").hasPrefix(from.path + "/") else { return false }
        return !isNeeded(from, toReach: folder)
    }

    /// Whether the path of `folder` goes through `item`, a link, directly or by way of other links.
    private static func isNeeded(_ item: URL, toReach folder: URL) -> Bool {
        var paths = [folder.standardizedFileURL]
        var followed: Set<String> = []
        while var step = paths.popLast() {
            while step.path != "/" {
                let current = entry(step)
                if current.path == item.path { return true }
                if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: current.path),
                   followed.insert(current.path).inserted {
                    paths.append(URL(fileURLWithPath: target, relativeTo: current.deletingLastPathComponent()).standardizedFileURL)
                }
                step.deleteLastPathComponent()
            }
        }
        return false
    }

    /// The item itself: a link stays a link, only the folders above it are resolved.
    private static func entry(_ url: URL) -> URL {
        url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.appendingPathComponent(url.lastPathComponent)
    }

    /// Moves or copies without ever replacing an existing file.
    @discardableResult
    public static func transfer(_ source: URL, to folder: URL, copy: Bool) throws -> URL {
        let destination = freeDestination(for: source, in: folder)
        if copy {
            try FileManager.default.copyItem(at: source, to: destination)
        } else {
            try FileManager.default.moveItem(at: source, to: destination)
        }
        return destination
    }
}

import Foundation

public struct FolderItem: Equatable, Sendable {
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let size: Int64?
    /// When the item was added to the folder.
    public let date: Date
    /// When its contents last changed.
    public let modified: Date?
    /// What the system calls this type of file, such as "PDF document".
    public let kind: String?
}

public enum FolderListing {
    /// Visible items of a folder, in no particular order.
    public static func load(_ folder: URL) throws -> [FolderItem] {
        let keys: Set<URLResourceKey> = [
            .localizedNameKey, .localizedTypeDescriptionKey, .isDirectoryKey, .isPackageKey, .fileSizeKey,
            .addedToDirectoryDateKey, .contentModificationDateKey,
        ]
        let urls = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        )
        return urls.map { url in
            // A file can vanish between listing and reading; show what is known.
            let values = try? url.resourceValues(forKeys: keys)
            let isDirectory = values?.isDirectory == true && values?.isPackage != true
            return FolderItem(
                url: url,
                name: values?.localizedName ?? url.lastPathComponent,
                isDirectory: isDirectory,
                size: values?.fileSize.map(Int64.init),
                date: values?.addedToDirectoryDate ?? values?.contentModificationDate ?? .distantPast,
                modified: values?.contentModificationDate,
                kind: values?.localizedTypeDescription
            )
        }
    }

    public static func filter(_ items: [FolderItem], query: String) -> [FolderItem] {
        // macOS file names may hold decomposed Hangul; the standard compare handles both forms.
        let words = query.split(whereSeparator: \.isWhitespace)
        return items.filter { item in words.allSatisfy { item.name.localizedStandardContains($0) } }
    }
}

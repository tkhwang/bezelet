import AppKit
import BezeletCore
import QuickLookThumbnailing

/// The preview of a file, or its icon until there is one.
final class ThumbnailView: NSImageView {
    private static let thumbnails = NSCache<NSString, NSImage>()
    private var request: QLThumbnailGenerator.Request?

    /// `side` is the length of the square it is shown in.
    func show(_ item: FolderItem, side: CGFloat) {
        if let request { QLThumbnailGenerator.shared.cancel(request) }
        request = nil
        // The date shown is when the file was added; only `modified` tells that its contents changed.
        let key = "\(item.url.path)|\(item.size ?? 0)|\(item.modified?.timeIntervalSince1970 ?? 0)|\(side)" as NSString
        if let cached = Self.thumbnails.object(forKey: key) { image = cached; return }
        let icon = NSWorkspace.shared.icon(forFile: item.url.path)
        icon.size = NSSize(width: side, height: side) // it is 32 points otherwise, and not scaled up
        image = icon
        guard !item.isDirectory else { return }
        let new = QLThumbnailGenerator.Request(
            fileAt: item.url, size: CGSize(width: side, height: side), scale: 2, representationTypes: .thumbnail
        )
        request = new
        QLThumbnailGenerator.shared.generateBestRepresentation(for: new) { [weak self] thumbnail, _ in
            guard let image = thumbnail?.nsImage else { return } // no preview for this type: keep the icon
            DispatchQueue.main.async {
                Self.thumbnails.setObject(image, forKey: key)
                // The view may show another file by now.
                if self?.request === new { self?.image = image }
            }
        }
    }
}

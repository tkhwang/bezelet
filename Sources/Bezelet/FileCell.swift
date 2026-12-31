import AppKit
import BezeletCore
import QuickLookThumbnailing

final class FileCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("FileCell")
    private static let thumbnails = NSCache<NSString, NSImage>()
    private static let relativeDate: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    private let icon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private var request: QLThumbnailGenerator.Request?

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        textField = name
        name.lineBreakMode = .byTruncatingMiddle
        name.font = Style.font(12)
        detail.font = Style.font(11)
        detail.textColor = .secondaryLabelColor
        for view in [icon, name, detail] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)
        detail.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 20),
            icon.heightAnchor.constraint(equalToConstant: 20),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            name.centerYAnchor.constraint(equalTo: centerYAnchor),
            detail.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: 10),
            detail.trailingAnchor.constraint(equalTo: trailingAnchor),
            detail.firstBaselineAnchor.constraint(equalTo: name.firstBaselineAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ item: FolderItem) {
        name.stringValue = item.name
        // The row keeps to the name and the time; the size is a hover away.
        let size = item.isDirectory ? nil : item.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
        toolTip = [item.name, size].compactMap { $0 }.joined(separator: "\n")
        // A file from this very second would otherwise read "in 0 seconds".
        detail.stringValue = item.date > Date().addingTimeInterval(-60)
            ? text("now", "방금")
            : Self.relativeDate.localizedString(for: item.date, relativeTo: Date())
        showThumbnail(item)
    }

    private func showThumbnail(_ item: FolderItem) {
        if let request { QLThumbnailGenerator.shared.cancel(request) }
        request = nil
        // The date shown is when the file was added; only `modified` tells that its contents changed.
        let key = "\(item.url.path)|\(item.size ?? 0)|\(item.modified?.timeIntervalSince1970 ?? 0)" as NSString
        if let cached = Self.thumbnails.object(forKey: key) { icon.image = cached; return }
        icon.image = NSWorkspace.shared.icon(forFile: item.url.path)
        guard !item.isDirectory else { return }
        let new = QLThumbnailGenerator.Request(
            fileAt: item.url, size: CGSize(width: 20, height: 20), scale: 2, representationTypes: .thumbnail
        )
        request = new
        QLThumbnailGenerator.shared.generateBestRepresentation(for: new) { [weak self] thumbnail, _ in
            guard let image = thumbnail?.nsImage else { return } // no preview for this type: keep the icon
            DispatchQueue.main.async {
                Self.thumbnails.setObject(image, forKey: key)
                // The cell may show another file by now.
                if self?.request === new { self?.icon.image = image }
            }
        }
    }
}

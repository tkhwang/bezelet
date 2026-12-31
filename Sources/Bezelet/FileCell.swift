import AppKit
import BezeletCore

final class FileCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("FileCell")
    private static let relativeDate: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    private let icon = ThumbnailView()
    private let name = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")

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

    /// Beside the name is what the folder is sorted by, or else when the file was added.
    func show(_ item: FolderItem, order: FolderDisplay.Order) {
        name.stringValue = item.name
        toolTip = item.summary
        detail.stringValue = switch order {
        case .size: item.sizeText ?? "—"
        case .dateModified: item.modified.map(Self.age) ?? "—"
        case .name, .kind, .dateAdded: Self.age(item.date)
        }
        icon.show(item, side: 20)
    }

    private static func age(_ date: Date) -> String {
        // A file from this very second would otherwise read "in 0 seconds".
        date > Date().addingTimeInterval(-60)
            ? text("now", "방금")
            : relativeDate.localizedString(for: date, relativeTo: Date())
    }
}

extension FolderItem {
    var sizeText: String? {
        isDirectory ? nil : size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
    }

    /// For the tooltip: the full name, and the size.
    var summary: String { [name, sizeText].compactMap { $0 }.joined(separator: "\n") }
}

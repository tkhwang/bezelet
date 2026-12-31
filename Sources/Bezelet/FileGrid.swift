import AppKit
import BezeletCore

/// Files as icons, with the keys and clicks of the list.
final class FileGridView: NSCollectionView {
    var onSpace: () -> Void = {}
    var onOpen: () -> Void = {}
    /// The item a menu is opened for, like `clickedRow` of a table.
    private(set) var clickedItem: Int?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 49: onSpace()
        case 36, 76: onOpen()
        default: super.keyDown(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if event.clickCount == 2, item(under: event) != nil { onOpen() }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        clickedItem = item(under: event)
        return clickedItem == nil ? nil : menu
    }

    private func item(under event: NSEvent) -> Int? {
        indexPathForItem(at: convert(event.locationInWindow, from: nil))?.item
    }

    // The app is never active, so the first click must already act.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class FileGridItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("FileGridItem")
    private static let nameHeight: CGFloat = 30 // two lines

    static func size(iconSide: CGFloat) -> NSSize {
        NSSize(width: iconSide + 24, height: iconSide + nameHeight + 16)
    }

    private let thumbnail = ThumbnailView()
    private let name = NSTextField(wrappingLabelWithString: "")
    private lazy var side = thumbnail.widthAnchor.constraint(equalToConstant: 0)

    override func loadView() {
        let tile = TileView()
        name.isSelectable = false
        name.font = Style.font(11)
        name.alignment = .center
        name.maximumNumberOfLines = 2
        name.lineBreakMode = .byCharWrapping // file names often have no spaces
        name.cell?.truncatesLastVisibleLine = true
        for view in [thumbnail, name] {
            view.translatesAutoresizingMaskIntoConstraints = false
            tile.addSubview(view)
        }
        NSLayoutConstraint.activate([
            side,
            thumbnail.heightAnchor.constraint(equalTo: thumbnail.widthAnchor),
            thumbnail.topAnchor.constraint(equalTo: tile.topAnchor, constant: 6),
            thumbnail.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            name.topAnchor.constraint(equalTo: thumbnail.bottomAnchor, constant: 4),
            name.leadingAnchor.constraint(equalTo: tile.leadingAnchor, constant: 4),
            name.trailingAnchor.constraint(equalTo: tile.trailingAnchor, constant: -4),
            name.heightAnchor.constraint(lessThanOrEqualToConstant: Self.nameHeight),
        ])
        view = tile
        textField = name
        imageView = thumbnail
    }

    func show(_ item: FolderItem, iconSide: CGFloat) {
        _ = view
        side.constant = iconSide
        name.stringValue = item.name
        view.toolTip = item.summary
        thumbnail.show(item, side: iconSide)
    }

    override var isSelected: Bool { didSet { updateHighlight() } }
    override var highlightState: NSCollectionViewItem.HighlightState { didSet { updateHighlight() } }

    private func updateHighlight() {
        (view as? TileView)?.isHighlighted = highlightState == .forSelection || (isSelected && highlightState != .forDeselection)
    }
}

private final class TileView: NSView {
    var isHighlighted = false { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        guard isHighlighted else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.3).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }
}

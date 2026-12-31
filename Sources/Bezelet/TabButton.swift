import AppKit

/// A plain word that selects a utility on click, or when files are dragged over it.
final class TabButton: NSButton {
    private let isSelected: Bool
    private let onSelect: () -> Void

    init(title: String, isSelected: Bool, onSelect: @escaping () -> Void) {
        self.isSelected = isSelected
        self.onSelect = onSelect
        super.init(frame: .zero)
        isBordered = false
        setButtonType(.momentaryChange)
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: Style.font(12, .medium),
            .foregroundColor: isSelected ? NSColor.labelColor : NSColor.secondaryLabelColor,
        ])
        setAccessibilityValue(isSelected)
        lineBreakMode = .byTruncatingMiddle
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        target = self
        action = #selector(choose)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError() }

    // Selecting rebuilds the tabs; let this event finish first.
    // The rebuilt tab may enter the same drag again, so the selected one must do nothing.
    @objc private func choose() {
        if !isSelected { DispatchQueue.main.async(execute: onSelect) }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        choose()
        return []
    }
}

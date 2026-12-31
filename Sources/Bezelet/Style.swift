import AppKit

/// The few visual choices shared by the whole app.
enum Style {
    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        .systemFont(ofSize: size, weight: weight)
    }

    static func icon(_ symbolName: String, _ label: String) -> NSImage {
        NSImage(systemSymbolName: symbolName, accessibilityDescription: label)!
            .withSymbolConfiguration(.init(pointSize: 12, weight: .regular))!
    }

    /// An icon without a frame around it.
    static func iconButton(_ symbolName: String, _ label: String, target: AnyObject, action: Selector) -> NSButton {
        let button = NSButton(image: icon(symbolName, label), target: target, action: action)
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = label
        return button
    }
}

extension NSMenuItem {
    convenience init(_ title: String, _ action: Selector, target: AnyObject) {
        self.init(title: title, action: action, keyEquivalent: "")
        self.target = target
    }

    convenience init(_ title: String, submenu items: [NSMenuItem]) {
        self.init(title: title, action: nil, keyEquivalent: "")
        submenu = NSMenu()
        submenu?.items = items
    }
}

import AppKit

/// One feature of the app, with its own tape on the edge. To add one, such as a clipboard
/// manager, conform to this and list it in `AppDelegate.utilities`.
protocol Utility: NSViewController {
    /// The feature's name, which is also the title of its settings menu.
    var name: String { get }
    /// What its tape says right now.
    var tapeLabel: String { get }
    /// Set by the island; call it when `tapeLabel` changes.
    var onTapeLabelChange: () -> Void { get set }
    /// Shown at the top of the island, beside the gear.
    var header: NSView { get }
    /// The feature's own settings, built each time the menu opens.
    func settingsItems() -> [NSMenuItem]

    /// The island is showing this feature; `focus` is true when it was opened from the keyboard.
    func activate(focus: Bool)
    func deactivate()
}

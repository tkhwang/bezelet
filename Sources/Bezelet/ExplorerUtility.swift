import AppKit
import BezeletCore

/// Shows one of the user's folders at a time.
final class ExplorerUtility: NSViewController, Utility {
    let name = "Explorer"
    var tapeLabel: String { current.title ?? "" }
    var onTapeLabelChange: () -> Void = {}
    var header: NSView { tabs }

    private let settings: Settings
    private let tabs = NSStackView()
    private var current: FolderViewController
    private var isActive = false

    init(settings: Settings) {
        self.settings = settings
        current = Self.controller(settings)
        super.init(nibName: nil, bundle: nil)
        tabs.spacing = 14
        tabs.setClippingResistancePriority(.defaultLow, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = NSView()
        showCurrent()
    }

    func activate(focus: Bool) {
        isActive = true
        current.activate(focus: focus)
    }

    func deactivate() {
        isActive = false
        current.deactivate()
    }

    private static func controller(_ settings: Settings) -> FolderViewController {
        let folder = settings.selectedFolder
        let controller = FolderViewController(folder: folder, display: settings.display(of: folder))
        controller.onDisplayChange = { settings.setDisplay($0, of: folder) }
        return controller
    }

    /// Brings the view in line with the settings.
    private func reload() {
        if current.folder != settings.selectedFolder {
            if isActive { current.deactivate() }
            current = Self.controller(settings)
        }
        showCurrent()
        onTapeLabelChange()
    }

    private func showCurrent() {
        if current.view.superview !== view {
            view.subviews.forEach { $0.removeFromSuperview() }
            current.view.frame = view.bounds
            current.view.autoresizingMask = [.width, .height]
            view.addSubview(current.view)
            if isActive { current.activate(focus: false) }
        }
        tabs.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for folder in settings.folders {
            let title = FileManager.default.displayName(atPath: folder.path)
            tabs.addArrangedSubview(TabButton(title: title, isSelected: folder == current.folder) { [weak self] in
                self?.select(folder)
            })
        }
    }

    private func select(_ folder: URL) {
        settings.selectedFolder = folder
        reload()
    }

    // MARK: Settings

    func settingsItems() -> [NSMenuItem] {
        let folders = settings.folders
        func items(_ action: Selector) -> [NSMenuItem] {
            folders.map { folder in
                let item = NSMenuItem(FileManager.default.displayName(atPath: folder.path), action, target: self)
                item.representedObject = folder
                item.toolTip = folder.path
                return item
            }
        }
        let choices = items(#selector(chooseFolder))
        for item in choices { item.state = item.representedObject as? URL == current.folder ? .on : .off }
        var result = choices + [.separator(), NSMenuItem(text("Add Folder…", "폴더 추가…"), #selector(addFolder), target: self)]
        // There is always a folder to show.
        if folders.count > 1 {
            result.append(NSMenuItem(text("Remove from List", "목록에서 빼기"), submenu: items(#selector(removeFolder))))
        }
        return result
    }

    @objc private func chooseFolder(_ sender: NSMenuItem) {
        if let folder = sender.representedObject as? URL { select(folder) }
    }

    @objc private func addFolder() {
        view.window?.cancelOperation(nil) // the island would float above the dialog
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.allowsMultipleSelection = true
        picker.prompt = text("Add", "추가")
        NSApp.activate()
        guard picker.runModal() == .OK, let first = picker.urls.first else { return }
        picker.urls.forEach(settings.add)
        select(first) // adding a folder is a wish to see it
    }

    @objc private func removeFolder(_ sender: NSMenuItem) {
        guard let folder = sender.representedObject as? URL else { return }
        settings.remove(folder)
        reload()
    }
}

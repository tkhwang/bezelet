import AppKit
import BezeletCore
import Carbon.HIToolbox
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings()
    private let menu = NSMenu()
    private lazy var utilities: [any Utility] = [ExplorerUtility(settings: settings)]
    private lazy var island = IslandController(settings: settings, menu: menu, utilities: utilities)
    private var statusItem: NSStatusItem?
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "sidebar.squares.right", accessibilityDescription: "Bezelet")
        menu.delegate = self
        item.menu = menu
        statusItem = item

        island.reposition()
        hotKey = HotKey(keyCode: kVK_ANSI_B, modifiers: controlKey | optionKey) { [weak self] in
            self?.island.toggle(focus: true)
        }
        // For trying a build without touching the pointer: Bezelet -openAtLaunch YES
        if UserDefaults.standard.bool(forKey: "openAtLaunch") { island.toggle(focus: false) }
    }

    /// Never visible, but it is what makes ⌘C, ⌘V and ⌘A work in the search field.
    private func installEditMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem()
        item.submenu = edit
        let main = NSMenu()
        main.addItem(item)
        NSApp.mainMenu = main
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        let open = NSMenuItem(text("Open Bezelet", "Bezelet 열기"), #selector(toggle), target: self)
        if hotKey != nil {
            open.keyEquivalent = "b"
            open.keyEquivalentModifierMask = [.control, .option]
        }

        let names: [Edge: String] = [
            .top: text("Top", "위"), .bottom: text("Bottom", "아래"),
            .left: text("Left", "왼쪽"), .right: text("Right", "오른쪽"),
        ]
        let edges = Edge.allCases.map { edge in
            let item = NSMenuItem(names[edge]!, #selector(chooseEdge), target: self)
            item.representedObject = edge.rawValue
            item.state = settings.edge == edge ? .on : .off
            return item
        }
        let hide = NSMenuItem(text("Hide the Tape", "테이프 숨기기"), #selector(toggleHandle), target: self)
        hide.state = settings.hidesHandle ? .on : .off
        let login = NSMenuItem(text("Open at Login", "로그인할 때 열기"), #selector(toggleLogin), target: self)
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        let quit = NSMenuItem(title: text("Quit Bezelet", "Bezelet 종료"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        menu.items = [open, .separator()]
            + utilities.map { NSMenuItem($0.name, submenu: $0.settingsItems()) }
            + [.separator(), NSMenuItem(text("Position", "위치"), submenu: edges), hide, login, .separator(), quit]
    }

    @objc private func toggle() { island.toggle(focus: true) }

    @objc private func chooseEdge(_ sender: NSMenuItem) {
        guard let edge = (sender.representedObject as? String).flatMap(Edge.init) else { return }
        settings.edge = edge
        island.reposition()
    }

    @objc private func toggleHandle() {
        settings.hidesHandle.toggle()
        island.reposition()
    }

    @objc private func toggleLogin() {
        do {
            let service = SMAppService.mainApp
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSApp.activate()
            NSAlert(error: error).runModal()
        }
    }
}

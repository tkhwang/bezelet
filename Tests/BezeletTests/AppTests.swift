import AppKit
import Testing
@testable import Bezelet
@testable import BezeletCore

private func item(_ name: String) -> FolderItem {
    FolderItem(url: URL(fileURLWithPath: "/x/\(name)"), name: name, isDirectory: false, size: 1, date: .now, modified: nil, kind: nil)
}

@MainActor private func wait(_ condition: () -> Bool) async throws -> Bool {
    for _ in 0..<500 {
        if condition() { return true }
        try await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

private func descendants<T: NSView>(_ type: T.Type, of view: NSView) -> [T] {
    view.subviews.flatMap { [$0 as? T].compactMap { $0 } + descendants(type, of: $0) }
}

/// Loads that finish only when the test says so.
private final class Loads: @unchecked Sendable {
    private let lock = NSLock()
    private var started = 0
    private let gates = [DispatchSemaphore(value: 0), DispatchSemaphore(value: 0)]
    var count: Int { lock.withLock { started } }

    func load(_ folder: URL) throws -> [FolderItem] {
        let index = lock.withLock { defer { started += 1 }; return started }
        gates[index].wait()
        return [item(index == 0 ? "outdated" : "latest")]
    }

    func finish(_ index: Int) { gates[index].signal() }
}

@MainActor @Suite struct FolderViewTests {
    private let folder = URL(fileURLWithPath: "/no/such/folder", isDirectory: true)

    @Test func outdatedListingIsNotShown() async throws {
        let loads = Loads()
        let controller = FolderViewController(folder: folder, load: loads.load)
        let table = try #require(descendants(NSTableView.self, of: controller.view).first)
        func shown() -> String? {
            table.numberOfRows == 1 ? (controller.tableView(table, pasteboardWriterForRow: 0) as? NSURL)?.lastPathComponent : nil
        }
        // Closed and opened again before the first listing arrived.
        controller.activate(focus: false)
        #expect(try await wait { loads.count == 1 })
        controller.deactivate()
        controller.activate(focus: false)
        #expect(try await wait { loads.count == 2 })
        loads.finish(1)
        #expect(try await wait { shown() == "latest" })
        loads.finish(0)
        try await Task.sleep(for: .milliseconds(200))
        #expect(shown() == "latest")
        controller.deactivate()
    }

    @Test func folderThatKeepsChangingIsShown() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bezelet-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // Slower to read than the watcher reports changes.
        let controller = FolderViewController(folder: folder) {
            let items = try FolderListing.load($0)
            Thread.sleep(forTimeInterval: 0.4)
            return items
        }
        let table = try #require(descendants(NSTableView.self, of: controller.view).first)
        controller.activate(focus: false)
        var written = 0
        for _ in 0..<40 {
            try Data().write(to: folder.appendingPathComponent("\(written).txt"))
            written += 1
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(table.numberOfRows > 1) // more than the first listing, while still being written
        #expect(try await wait { table.numberOfRows == written }) // and the last change is not missed
        controller.deactivate()
    }

    @Test func searchKeepsTheFolderError() async throws {
        struct Failure: LocalizedError { var errorDescription: String? { "No access" } }
        let controller = FolderViewController(folder: folder) { _ in throw Failure() }
        let fields = descendants(NSTextField.self, of: controller.view)
        func message() -> NSTextField? { fields.first { $0.stringValue == "No access" && !$0.isHidden } }
        controller.activate(focus: false)
        #expect(try await wait { message() != nil })
        controller.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        #expect(message() != nil)
        controller.deactivate()
    }

    @Test func viewAndOrderCanBeChanged() async throws {
        let names = ["b", "c", "a"]
        let controller = FolderViewController(folder: folder) { _ in names.map(item) }
        var saved: FolderDisplay?
        controller.onDisplayChange = { saved = $0 }
        controller.view.frame = NSRect(x: 0, y: 0, width: 300, height: 400)
        let table = try #require(descendants(NSTableView.self, of: controller.view).first)
        controller.activate(focus: false)
        #expect(try await wait { table.numberOfRows == 3 })
        table.selectRowIndexes([1], byExtendingSelection: false)
        let selected = (controller.tableView(table, pasteboardWriterForRow: 1) as? NSURL)?.lastPathComponent

        _ = NSApplication.shared // sends the actions
        func choose(_ menuItem: NSMenuItem?) throws {
            let menuItem = try #require(menuItem)
            #expect(NSApp.sendAction(try #require(menuItem.action), to: menuItem.target, from: menuItem))
        }
        try choose(controller.sortItems().first { $0.representedObject as? FolderDisplay.Order == .name })
        try choose(controller.sortItems().first { $0.representedObject as? Bool == false })
        try choose(controller.viewItems().first { $0.representedObject as? FolderDisplay.View == .icons })
        let grid = try #require(descendants(NSCollectionView.self, of: controller.view).first)
        #expect(descendants(NSTableView.self, of: controller.view).isEmpty)
        func name(_ index: Int) -> String? {
            (controller.collectionView(grid, pasteboardWriterForItemAt: [0, index]) as? NSURL)?.lastPathComponent
        }
        #expect(grid.numberOfItems(inSection: 0) == 3)
        #expect((0..<3).map(name) == ["c", "b", "a"])
        #expect(grid.selectionIndexPaths.map { name($0.item) } == [selected]) // the same file, in its new place
        #expect(saved?.view == .icons && saved?.order == .name && saved?.isAscending == false)
        controller.deactivate()
        #expect(grid.selectionIndexPaths.isEmpty)
    }

    @Test func iconsAnswerToKeysAndClicks() async throws {
        let names = (0..<7).map { $0 == 1 ? "a very long name of a file that needs more than two lines to show.txt" : "\($0)" }
        var display = FolderDisplay()
        display.sort(by: .name)
        display.isAscending = false
        let controller = FolderViewController(folder: folder, display: display) { _ in names.map(item) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = controller.view
        let table = try #require(descendants(NSTableView.self, of: controller.view).first)
        controller.activate(focus: false)
        #expect(try await wait { table.numberOfRows == 7 })
        window.makeFirstResponder(table)

        _ = NSApplication.shared // sends the action
        table.selectRowIndexes([2], byExtendingSelection: false)
        var previewed: [Set<IndexPath>] = []
        controller.reloadPreview = { [weak controller] in
            previewed.append(controller.flatMap { descendants(FileGridView.self, of: $0.view).first }?.selectionIndexPaths ?? [])
        }
        let icons = try #require(controller.viewItems().first { $0.representedObject as? FolderDisplay.View == .icons })
        NSApp.sendAction(try #require(icons.action), to: icons.target, from: icons)
        let grid = try #require(descendants(FileGridView.self, of: controller.view).first)
        #expect(previewed.last == [[0, 2]]) // Quick Look keeps the file that was selected in the list
        #expect(window.firstResponder === grid) // the keyboard stays with the files
        window.layoutIfNeeded()
        #expect(grid.visibleItems().count == 7)
        grid.selectionIndexPaths = [[0, 0]]

        func press(_ keyCode: UInt16, _ character: Int) throws {
            grid.keyDown(with: try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: String(UnicodeScalar(character)!), charactersIgnoringModifiers: String(UnicodeScalar(character)!),
                isARepeat: false, keyCode: keyCode
            )))
        }
        try press(124, NSRightArrowFunctionKey)
        #expect(grid.selectionIndexPaths == [[0, 1]])
        try press(125, NSDownArrowFunctionKey)
        #expect(grid.selectionIndexPaths == [[0, 4]]) // three in a row

        var opened = 0
        grid.onOpen = { opened += 1 }
        try press(36, 13)
        #expect(opened == 1)

        func click(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: grid.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
        }
        let third = try #require(grid.item(at: 2)).view.frame
        #expect(grid.menu(for: try click(.rightMouseDown, at: NSPoint(x: third.midX, y: third.midY))) != nil)
        #expect(grid.clickedItem == 2)
        #expect(grid.menu(for: try click(.rightMouseDown, at: NSPoint(x: 1, y: 1))) == nil)

        // Files can be dropped anywhere, also when there are none yet.
        #expect(grid.frame.height >= (grid.enclosingScrollView?.contentView.bounds.height ?? .infinity))
        controller.deactivate()
        window.close()
    }

    @Test func menuItemsKeepTheFilesTheyWereOpenedFor() {
        let controller = FolderViewController(folder: folder)
        let menu = NSMenu()
        let urls = [URL(fileURLWithPath: "/x/a"), URL(fileURLWithPath: "/x/b")]
        controller.fill(menu, for: urls)
        let actions = menu.items.filter { !$0.isSeparatorItem }
        #expect(actions.count == 5)
        #expect(actions.allSatisfy { $0.representedObject as? [URL] == urls && $0.target === controller })
        controller.fill(menu, for: [])
        #expect(menu.items.isEmpty)
    }
}

@MainActor @Suite struct WatcherTests {
    @Test func followsThePathWhenTheFolderIsReplaced() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("bezelet-\(UUID().uuidString)")
        let folder = root.appendingPathComponent("folder")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        var changes = 0
        let watcher = FolderWatcher(folder) { changes += 1 }

        try files.moveItem(at: folder, to: root.appendingPathComponent("renamed"))
        #expect(try await wait { changes == 1 }) // the folder is gone
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(try await wait { changes == 2 }) // a new one is there
        try Data().write(to: folder.appendingPathComponent("a.txt"))
        #expect(try await wait { changes == 3 }) // and is watched
        withExtendedLifetime(watcher) {}
    }
}

@MainActor @Suite struct BusyFolderTests {
    @Test func reportsWhileChangesGoOn() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bezelet-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var changes = 0
        let watcher = FolderWatcher(folder) { changes += 1 }
        for index in 0..<30 {
            try Data().write(to: folder.appendingPathComponent("\(index).txt"))
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect((2...10).contains(changes)) // several times, but not for every file
        withExtendedLifetime(watcher) {}
    }
}

@MainActor @Suite struct SmallPartsTests {
    @Test(arguments: [true, false]) func onlyAnotherTabCanBeSelected(isSelected: Bool) async throws {
        var selections = 0
        let tab = TabButton(title: "Downloads", isSelected: isSelected) { selections += 1 }
        _ = NSApplication.shared // sends the action
        #expect(tab.sendAction(tab.action, to: tab.target))
        if isSelected {
            try await Task.sleep(for: .milliseconds(50))
            #expect(selections == 0)
        } else {
            #expect(try await wait { selections == 1 })
        }
    }

    @Test func tapeStaysWhenTheAppIsNotActive() {
        let geometry = IslandGeometry(edge: .right, area: CGRect(x: 0, y: 0, width: 1000, height: 800))
        #expect(!HandlePanel(geometry: geometry, label: "x", menu: nil, onOpen: {}, onDrag: { _ in }).hidesOnDeactivate)
    }

    @Test func firstSupportedLanguageWins() {
        #expect(supportedLanguage(for: ["fr-FR", "ko-KR", "en"]) == "ko")
        #expect(supportedLanguage(for: ["en-US", "ko-KR"]) == "en")
        #expect(supportedLanguage(for: ["fr-FR"]) == "en")
    }
}

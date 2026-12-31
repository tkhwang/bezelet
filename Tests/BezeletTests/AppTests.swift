import AppKit
import Testing
@testable import Bezelet
@testable import BezeletCore

private func item(_ name: String) -> FolderItem {
    FolderItem(url: URL(fileURLWithPath: "/x/\(name)"), name: name, isDirectory: false, size: 1, date: .now, modified: nil)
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

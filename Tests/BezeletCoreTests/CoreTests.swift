import Foundation
import Testing
@testable import BezeletCore

private func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("bezelet-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func write(_ name: String, in folder: URL, _ text: String = "x") throws -> URL {
    let url = folder.appendingPathComponent(name)
    try text.write(to: url, atomically: false, encoding: .utf8)
    return url
}

@Suite struct GeometryTests {
    // A second display left of the main one, so origins are negative.
    static let area = CGRect(x: -2560, y: 100, width: 2560, height: 1400)

    @Test(arguments: Edge.allCases) func framesStayInsideTheArea(edge: Edge) {
        let geometry = IslandGeometry(edge: edge, area: Self.area)
        #expect(Self.area.contains(geometry.handleFrame))
        #expect(Self.area.contains(geometry.islandFrame))
        #expect(geometry.keepOpenFrame.contains(geometry.handleFrame))
        #expect(geometry.keepOpenFrame.contains(geometry.islandFrame))
    }

    @Test(arguments: Edge.allCases, [true, false]) func islandLeavesTheHandleUncovered(edge: Edge, showsTape: Bool) {
        let geometry = IslandGeometry(edge: edge, area: Self.area, showsTape: showsTape)
        #expect(!geometry.islandFrame.intersects(geometry.handleFrame))
    }

    @Test(arguments: Edge.allCases) func severalHandlesDoNotOverlap(edge: Edge) {
        let lengths: [CGFloat] = [81, 56, 120]
        let frames = zip(lengths, IslandGeometry.handleOffsets(lengths: lengths, available: edge.length(in: Self.area))).map {
            IslandGeometry(edge: edge, area: Self.area, handleLength: $0, handleOffset: $1).handleFrame
        }
        #expect(!frames[0].intersects(frames[1]) && !frames[1].intersects(frames[2]))
        #expect(frames.allSatisfy(Self.area.contains))
        // The first one comes first in reading order.
        #expect(edge.isVertical ? frames[0].minY > frames[1].maxY : frames[0].maxX < frames[1].minX)
        #expect(IslandGeometry.handleOffsets(lengths: [88], available: 1000) == [0])
    }

    @Test(arguments: Edge.allCases, [0, 0.03, 0.4, 1]) func movedTapeAndIslandStayOnScreen(edge: Edge, position: CGFloat) {
        let lengths: [CGFloat] = [81, 56]
        let offsets = IslandGeometry.handleOffsets(lengths: lengths, position: position, available: edge.length(in: Self.area))
        for (length, offset) in zip(lengths, offsets) {
            let geometry = IslandGeometry(edge: edge, area: Self.area, handleLength: length, handleOffset: offset)
            #expect(Self.area.contains(geometry.handleFrame))
            #expect(Self.area.contains(geometry.islandFrame))
            #expect(!geometry.islandFrame.intersects(geometry.handleFrame))
        }
    }

    @Test(arguments: Edge.allCases) func positionMatchesWhereTheTapeIsPut(edge: Edge) {
        let offset = IslandGeometry.handleOffsets(lengths: [80], position: 0.25, available: edge.length(in: Self.area))[0]
        let handle = IslandGeometry(edge: edge, area: Self.area, handleLength: 80, handleOffset: offset).handleFrame
        let position = edge.position(of: CGPoint(x: handle.midX, y: handle.midY), in: Self.area)
        #expect(abs(position - 0.25) < 0.002)
    }

    @Test func tapeChangesEdgeOnlyWhenClearlyCloser() {
        let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
        #expect(Edge.right.following(CGPoint(x: 990, y: 795), in: area) == .right) // in the corner
        #expect(Edge.right.following(CGPoint(x: 900, y: 790), in: area) == .top)
        #expect(Edge.top.following(CGPoint(x: 990, y: 795), in: area) == .top)
        #expect(Edge.top.following(CGPoint(x: 5, y: 400), in: area) == .left)
        #expect(Edge.top.following(CGPoint(x: 500, y: 5), in: area) == .bottom)
    }

    @Test func handleTouchesItsEdge() {
        func handle(_ edge: Edge) -> CGRect { IslandGeometry(edge: edge, area: Self.area).handleFrame }
        #expect(handle(.left).minX == Self.area.minX)
        #expect(handle(.right).maxX == Self.area.maxX)
        #expect(handle(.top).maxY == Self.area.maxY)
        #expect(handle(.bottom).minY == Self.area.minY)
    }

    @Test(arguments: Edge.allCases) func framesAreOnWholePoints(edge: Edge) {
        let geometry = IslandGeometry(edge: edge, area: CGRect(x: 0, y: 0, width: 1679, height: 1011))
        for frame in [geometry.handleFrame, geometry.islandFrame] { #expect(frame == frame.integral) }
    }

    @Test func islandShrinksOnASmallScreen() {
        let area = CGRect(x: 0, y: 0, width: 300, height: 300)
        #expect(area.contains(IslandGeometry(edge: .right, area: area).islandFrame))
    }
}

@Suite struct ListingTests {
    @Test func newestFirstWithoutHiddenFiles() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try write("old.txt", in: folder)
        Thread.sleep(forTimeInterval: 1.1) // the added date may have one-second resolution
        _ = try write("new.txt", in: folder, "12345")
        _ = try write(".hidden", in: folder)
        let items = FolderDisplay().sorted(try FolderListing.load(folder))
        #expect(items.map(\.url.lastPathComponent) == ["new.txt", "old.txt"])
        #expect(items.first?.size == 5)
    }

    @Test func editInPlaceChangesOnlyTheModifiedDate() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try write("a.txt", in: folder)
        let before = try #require(FolderListing.load(folder).first)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: file.path)
        let after = try #require(FolderListing.load(folder).first)
        #expect(before.date == after.date)
        #expect(before.modified != after.modified)
    }

    @Test func missingFolderThrows() {
        #expect(throws: (any Error).self) { try FolderListing.load(URL(fileURLWithPath: "/no/such/folder")) }
    }

    @Test func filterMatchesEveryWordAndDecomposedHangul() {
        func item(_ name: String) -> FolderItem {
            FolderItem(url: URL(fileURLWithPath: "/x"), name: name, isDirectory: false, size: nil, date: .now, modified: nil, kind: nil)
        }
        let items = [item("보고서 Final.pdf".decomposedStringWithCanonicalMapping), item("photo.png")]
        #expect(FolderListing.filter(items, query: "final 보고서").count == 1)
        #expect(FolderListing.filter(items, query: " ").count == 2)
        #expect(FolderListing.filter(items, query: "zip").isEmpty)
    }
}

@Suite struct DisplayTests {
    private static func item(_ name: String, size: Int64?, added: Double, modified: Double, kind: String) -> FolderItem {
        FolderItem(
            url: URL(fileURLWithPath: "/x/\(name)"), name: name, isDirectory: size == nil, size: size,
            date: Date(timeIntervalSince1970: added), modified: Date(timeIntervalSince1970: modified), kind: kind
        )
    }
    private static let items = [
        item("file 10", size: 5, added: 3, modified: 1, kind: "PDF"),
        item("file 2", size: 90, added: 1, modified: 2, kind: "Text"),
        item("folder", size: nil, added: 2, modified: 3, kind: "Folder"),
    ]

    @Test(arguments: [
        (FolderDisplay.Order.name, ["file 2", "file 10", "folder"]),
        (.kind, ["folder", "file 10", "file 2"]),
        (.dateAdded, ["file 10", "folder", "file 2"]),
        (.dateModified, ["folder", "file 2", "file 10"]),
        (.size, ["file 2", "file 10", "folder"]),
    ]) func sortsInTheUsualDirectionFirst(order: FolderDisplay.Order, expected: [String]) {
        var display = FolderDisplay()
        display.sort(by: order)
        #expect(display.sorted(Self.items).map(\.name) == expected)
        display.isAscending.toggle()
        #expect(display.sorted(Self.items).map(\.name) == expected.reversed())
        display.sort(by: order) // again: keeps the direction
        #expect(display.isAscending != order.isUsuallyAscending)
    }

    @Test(arguments: [true, false]) func equalItemsGoByName(isAscending: Bool) {
        var display = FolderDisplay()
        display.isAscending = isAscending
        let items = ["b", "a", "c"].map { Self.item($0, size: 1, added: 0, modified: 0, kind: "") }
        #expect(display.sorted(items).map(\.name) == ["a", "b", "c"])
    }
}

@Suite struct TransferTests {
    @Test func neverOverwrites() throws {
        let from = try temporaryFolder(), to = try temporaryFolder()
        defer { [from, to].forEach { try? FileManager.default.removeItem(at: $0) } }
        let existing = try write("a.txt", in: to, "keep")
        let source = try write("a.txt", in: from, "new")
        let copied = try FileTransfer.transfer(source, to: to, copy: true)
        let moved = try FileTransfer.transfer(source, to: to, copy: false)
        #expect(copied.lastPathComponent == "a 2.txt")
        #expect(moved.lastPathComponent == "a 3.txt")
        #expect(try String(contentsOf: existing, encoding: .utf8) == "keep")
        #expect(!FileManager.default.fileExists(atPath: source.path))
    }

    @Test func rejectsPointlessOrRecursiveTargets() {
        let folder = URL(fileURLWithPath: "/a/b", isDirectory: true)
        #expect(!FileTransfer.canTransfer(URL(fileURLWithPath: "/a/b/c.txt"), to: folder))
        #expect(!FileTransfer.canTransfer(folder, to: folder))
        #expect(!FileTransfer.canTransfer(folder, to: URL(fileURLWithPath: "/a/b/c/d")))
        #expect(FileTransfer.canTransfer(URL(fileURLWithPath: "/a/bc"), to: folder))
    }

    @Test func linkMovesToItsTargetButNotFromUnderTheFolder() throws {
        let root = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("target"), inner = target.appendingPathComponent("inner")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        #expect(FileTransfer.canTransfer(link, to: target))
        #expect(FileTransfer.canTransfer(link, to: inner))
        // Moving the link would break the very path of the folder.
        #expect(!FileTransfer.canTransfer(link, to: link))
        #expect(!FileTransfer.canTransfer(link, to: link.appendingPathComponent("inner")))
        #expect(!FileTransfer.canTransfer(target, to: link.appendingPathComponent("inner")))
        #expect(!FileTransfer.canTransfer(inner, to: link))

        let moved = try FileTransfer.transfer(link, to: target, copy: false)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: moved.path) == target.path)
        #expect(FileManager.default.fileExists(atPath: inner.path))
    }
}

@Suite struct LinkChainTests {
    @Test(arguments: [true, false]) func linkNeededByAnotherLinkStays(isRelative: Bool) throws {
        let files = FileManager.default
        let root = try temporaryFolder()
        defer { try? files.removeItem(at: root) }
        let data = root.appendingPathComponent("data"), work = root.appendingPathComponent("work")
        try files.createDirectory(at: data.appendingPathComponent("inner"), withIntermediateDirectories: true)
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        func link(_ name: String, to target: String) throws -> URL {
            let url = work.appendingPathComponent(name)
            try files.createSymbolicLink(atPath: url.path, withDestinationPath: isRelative ? target : work.path + "/" + target)
            return url
        }
        let first = try link("A", to: "../data")
        let second = try link("B", to: "A/inner")
        let unrelated = try link("C", to: "../data")
        #expect(!FileTransfer.canTransfer(first, to: second))
        #expect(FileTransfer.canTransfer(unrelated, to: second))
        #expect(FileTransfer.canTransfer(first, to: data.appendingPathComponent("inner")))
    }

    @Test func linksInACircleEnd() throws {
        let files = FileManager.default
        let root = try temporaryFolder()
        defer { try? files.removeItem(at: root) }
        let one = root.appendingPathComponent("one"), two = root.appendingPathComponent("two")
        try files.createSymbolicLink(at: one, withDestinationURL: two)
        try files.createSymbolicLink(at: two, withDestinationURL: one)
        #expect(!FileTransfer.canTransfer(one, to: two))
        #expect(FileTransfer.canTransfer(URL(fileURLWithPath: "/a/b"), to: two))
    }
}

@Suite struct SettingsTests {
    @Test func defaultsAndRoundTrip() throws {
        let name = "bezelet-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = Settings(defaults: defaults)
        #expect(settings.edge == .right)
        #expect(settings.folders.map(\.lastPathComponent) == ["Downloads"])
        #expect(settings.position == 0.5)
        settings.position = 0
        #expect(settings.position == 0)
        settings.edge = .top
        let extra = URL(fileURLWithPath: "/tmp", isDirectory: true)
        settings.add(extra)
        settings.add(extra)
        #expect(settings.edge == .top)
        #expect(settings.folders.count == 2)
        #expect(settings.selectedFolder.lastPathComponent == "Downloads")
        settings.selectedFolder = extra
        #expect(Settings(defaults: defaults).selectedFolder.path == extra.path)
        var display = FolderDisplay()
        #expect(settings.display(of: extra) == display)
        display.view = .icons
        display.sort(by: .size)
        display.isAscending = true
        settings.setDisplay(display, of: extra)
        #expect(Settings(defaults: defaults).display(of: extra) == display)
        #expect(settings.display(of: settings.folders[0]) == FolderDisplay()) // the others keep theirs
        settings.remove(extra)
        #expect(settings.display(of: extra) == FolderDisplay())
        #expect(settings.selectedFolder.lastPathComponent == "Downloads")
        settings.folders.forEach(settings.remove)
        #expect(settings.folders.map(\.lastPathComponent) == ["Downloads"])
    }
}

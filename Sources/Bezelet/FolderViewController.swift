import AppKit
import BezeletCore
import Quartz

/// Shows a folder, newest items first.
final class FolderViewController: NSViewController {
    let folder: URL
    private let load: (URL) throws -> [FolderItem]
    private let search = NSTextField()
    private let table = FileTableView()
    private let message = NSTextField(wrappingLabelWithString: "")
    private var watcher: FolderWatcher?
    private var allItems: [FolderItem] = []
    private var items: [FolderItem] = []
    private var loadError: Error?
    /// Counts closings, so that a listing requested before the last one is not shown.
    private var generation = 0
    private var isLoading = false
    /// The folder changed while it was being read.
    private var needsReload = false

    init(folder: URL, load: @escaping (URL) throws -> [FolderItem] = FolderListing.load) {
        self.folder = folder
        self.load = load
        super.init(nibName: nil, bundle: nil)
        title = FileManager.default.displayName(atPath: folder.path)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView()
        search.placeholderString = text("Search", "검색")
        search.delegate = self

        search.isBordered = false
        search.drawsBackground = false
        search.focusRingType = .none
        search.font = Style.font(12)
        search.cell?.isScrollable = true

        let reveal = Style.iconButton(
            "arrow.up.forward", text("Open in Finder", "Finder에서 열기"), target: self, action: #selector(openFolder)
        )

        table.addTableColumn(NSTableColumn(identifier: .init("file")))
        table.headerView = nil
        table.rowHeight = 30
        table.intercellSpacing = .zero
        table.style = .inset
        table.backgroundColor = .clear
        table.allowsMultipleSelection = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelected)
        table.onSpace = { [weak self] in self?.togglePreview() }
        table.onReturn = { [weak self] in self?.openSelected() }
        table.previewSource = self
        table.setDraggingSourceOperationMask([.copy, .move, .generic, .link], forLocal: false)
        table.registerForDraggedTypes([.fileURL])
        let menu = NSMenu()
        menu.delegate = self
        table.menu = menu

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay

        message.alignment = .center
        message.font = Style.font(12)
        message.textColor = .secondaryLabelColor
        message.isHidden = true

        for view in [search, reveal, scroll, message] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: root.topAnchor),
            search.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 17),
            search.trailingAnchor.constraint(equalTo: reveal.leadingAnchor, constant: -6),
            reveal.centerYAnchor.constraint(equalTo: search.centerYAnchor),
            reveal.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -17),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 6),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -8),
            message.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            message.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            message.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
        ])
        view = root
    }

    func activate(focus: Bool) {
        // Watching only while visible; opening always reads the folder afresh.
        watcher = FolderWatcher(folder) { [weak self] in self?.reload() }
        reload()
        if focus { view.window?.makeFirstResponder(search) }
    }

    func deactivate() {
        generation += 1
        isLoading = false
        needsReload = false
        watcher = nil
        search.stringValue = ""
        table.deselectAll(nil)
        showItems()
        if !items.isEmpty { table.scrollRowToVisible(0) }
    }

    /// Reads the folder once at a time: listings arrive in order, and a folder that keeps
    /// changing faster than it can be read is still shown.
    private func reload() {
        guard !isLoading else { needsReload = true; return }
        isLoading = true
        let (folder, load, current) = (folder, load, generation)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try load(folder) }
            DispatchQueue.main.async {
                guard let self, self.generation == current else { return }
                switch result {
                case .success(let items): self.allItems = items; self.loadError = nil
                case .failure(let error): self.allItems = []; self.loadError = error
                }
                self.showItems()
                self.isLoading = false
                if self.needsReload {
                    self.needsReload = false
                    self.reload()
                }
            }
        }
    }

    private func showItems() {
        let selection = Set(selectedURLs)
        items = FolderListing.filter(allItems, query: search.stringValue)
        table.reloadData()
        table.selectRowIndexes(IndexSet(items.indices.filter { selection.contains(items[$0].url) }), byExtendingSelection: false)
        message.isHidden = !items.isEmpty
        message.stringValue = loadError?.localizedDescription
            ?? (allItems.isEmpty ? text("This folder is empty.", "폴더가 비어 있습니다.") : text("No matches.", "검색 결과가 없습니다."))
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QLPreviewPanel.shared().reloadData() }
    }

    // MARK: Actions

    private var selectedURLs: [URL] { urls(at: table.selectedRowIndexes) }
    private func urls(at rows: IndexSet) -> [URL] { rows.filter(items.indices.contains).map { items[$0].url } }

    /// A right-clicked row outside the selection is the target on its own, as in Finder.
    private var menuURLs: [URL] {
        let row = table.clickedRow
        guard row >= 0 else { return [] }
        return table.selectedRowIndexes.contains(row) ? selectedURLs : urls(at: [row])
    }

    @objc private func openFolder() { NSWorkspace.shared.open(folder) }
    @objc private func openSelected() { selectedURLs.forEach { NSWorkspace.shared.open($0) } }

    /// The files a menu was opened for. The rows may have moved since then.
    private func targets(_ sender: NSMenuItem) -> [URL] { sender.representedObject as? [URL] ?? [] }

    @objc private func openFromMenu(_ sender: NSMenuItem) { targets(sender).forEach { NSWorkspace.shared.open($0) } }
    @objc private func revealFromMenu(_ sender: NSMenuItem) { NSWorkspace.shared.activateFileViewerSelecting(targets(sender)) }

    @objc private func copyFromMenu(_ sender: NSMenuItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(targets(sender) as [NSURL])
    }

    @objc private func copyPathFromMenu(_ sender: NSMenuItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(targets(sender).map(\.path).joined(separator: "\n"), forType: .string)
    }

    @objc private func trashFromMenu(_ sender: NSMenuItem) {
        NSWorkspace.shared.recycle(targets(sender)) { _, error in
            if let error { DispatchQueue.main.async { Self.present(error) } }
        }
    }

    private func togglePreview() {
        guard let preview = QLPreviewPanel.shared() else { return }
        if preview.isVisible { preview.orderOut(nil); return }
        guard !selectedURLs.isEmpty else { return }
        preview.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
        preview.makeKeyAndOrderFront(nil)
    }

    private static func present(_ error: Error) {
        NSApp.activate()
        let alert = NSAlert(error: error)
        alert.window.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
        alert.runModal()
    }
}

// MARK: - Table

extension FolderViewController: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: FileCell.identifier, owner: nil) as? FileCell ?? FileCell()
        cell.show(items[row])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QLPreviewPanel.shared().reloadData() }
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        items[row].url as NSURL
    }

    private func droppedURLs(_ info: any NSDraggingInfo) -> [URL] {
        let objects = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return (objects as? [URL] ?? []).filter { FileTransfer.canTransfer($0, to: folder) }
    }

    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        guard !droppedURLs(info).isEmpty else { return [] }
        tableView.setDropRow(-1, dropOperation: .on) // the whole folder, not one row
        // Holding Option leaves only .copy in the mask. Some sources never allow a move.
        return info.draggingSourceOperationMask.contains(.move) ? .move : info.draggingSourceOperationMask.intersection(.copy)
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        let urls = droppedURLs(info)
        let copy = !info.draggingSourceOperationMask.contains(.move)
        let folder = folder
        DispatchQueue.global(qos: .userInitiated).async {
            for url in urls {
                do { try FileTransfer.transfer(url, to: folder, copy: copy) } catch {
                    DispatchQueue.main.async { Self.present(error) }
                }
            }
        }
        return true
    }
}

extension FolderViewController: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) { showItems() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertNewline(_:)):
            guard !items.isEmpty else { return true }
            view.window?.makeFirstResponder(table)
            if table.selectedRow < 0 { table.selectRowIndexes([0], byExtendingSelection: false) }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            // The first Escape clears the search, the next one closes the island.
            if search.stringValue.isEmpty { view.window?.cancelOperation(nil) } else { search.stringValue = ""; showItems() }
            return true
        default:
            return false
        }
    }
}

extension FolderViewController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) { fill(menu, for: menuURLs) }

    func fill(_ menu: NSMenu, for urls: [URL]) {
        menu.removeAllItems()
        guard !urls.isEmpty else { return }
        func add(_ title: String, _ action: Selector) {
            let item = NSMenuItem(title, action, target: self)
            item.representedObject = urls
            menu.addItem(item)
        }
        add(text("Open", "열기"), #selector(openFromMenu))
        add(text("Show in Finder", "Finder에서 보기"), #selector(revealFromMenu))
        menu.addItem(.separator())
        add(text("Copy", "복사"), #selector(copyFromMenu))
        add(text("Copy Path", "경로 복사"), #selector(copyPathFromMenu))
        menu.addItem(.separator())
        add(text("Move to Trash", "휴지통으로 이동"), #selector(trashFromMenu))
    }
}

extension FolderViewController: QLPreviewPanelDataSource {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { selectedURLs.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! { selectedURLs[index] as NSURL }
}

private final class FileTableView: NSTableView, QLPreviewPanelDelegate {
    var onSpace: () -> Void = {}
    var onReturn: () -> Void = {}
    weak var previewSource: (any QLPreviewPanelDataSource)?

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 49: onSpace()
        case 36, 76: onReturn()
        default: super.keyDown(with: event)
        }
    }

    // The app is never active, so the first click must already act.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = previewSource
        panel.delegate = self
    }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    /// Arrow keys keep moving the selection while the preview has the keyboard.
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown, [125, 126].contains(event.keyCode) else { return false }
        keyDown(with: event)
        return true
    }
}

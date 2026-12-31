import AppKit
import BezeletCore
import Quartz

/// Shows a folder as a list or as icons.
final class FolderViewController: NSViewController {
    let folder: URL
    private let load: (URL) throws -> [FolderItem]
    private let search = NSTextField()
    private let table = FileTableView()
    private let grid = FileGridView()
    private let scroll = NSScrollView()
    private lazy var viewButton = Style.iconButton(
        "list.bullet", text("View", "보기 방식"), target: self, action: #selector(showViewMenu)
    )
    private lazy var sortButton = Style.iconButton(
        "arrow.up.arrow.down", text("Sort", "정렬"), target: self, action: #selector(showSortMenu)
    )
    private var display: FolderDisplay
    /// Called when the user chooses another view or order.
    var onDisplayChange: (FolderDisplay) -> Void = { _ in }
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

    init(folder: URL, display: FolderDisplay = FolderDisplay(), load: @escaping (URL) throws -> [FolderItem] = FolderListing.load) {
        self.folder = folder
        self.display = display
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
        table.setDraggingSourceOperationMask([.copy, .move, .generic, .link], forLocal: false)
        table.registerForDraggedTypes([.fileURL])
        let menu = NSMenu()
        menu.delegate = self
        table.menu = menu

        grid.collectionViewLayout = NSCollectionViewFlowLayout()
        grid.register(FileGridItem.self, forItemWithIdentifier: FileGridItem.identifier)
        grid.backgroundColors = [.clear]
        grid.isSelectable = true
        grid.allowsMultipleSelection = true
        grid.dataSource = self
        grid.delegate = self
        grid.onSpace = { [weak self] in self?.togglePreview() }
        grid.onOpen = { [weak self] in self?.openSelected() }
        grid.setDraggingSourceOperationMask([.copy, .move, .generic, .link], forLocal: false)
        grid.registerForDraggedTypes([.fileURL])
        grid.menu = menu

        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay

        message.alignment = .center
        message.font = Style.font(12)
        message.textColor = .secondaryLabelColor
        message.isHidden = true

        for view in [search, viewButton, sortButton, reveal, scroll, message] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: root.topAnchor),
            search.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 17),
            search.trailingAnchor.constraint(equalTo: viewButton.leadingAnchor, constant: -6),
            viewButton.centerYAnchor.constraint(equalTo: search.centerYAnchor),
            viewButton.trailingAnchor.constraint(equalTo: sortButton.leadingAnchor, constant: -8),
            sortButton.centerYAnchor.constraint(equalTo: search.centerYAnchor),
            sortButton.trailingAnchor.constraint(equalTo: reveal.leadingAnchor, constant: -8),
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
        applyView()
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
        selection = []
        showItems()
        scrollToTop()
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
                case .success(let items): self.allItems = self.display.sorted(items); self.loadError = nil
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

    private func showItems() { showItems(selecting: Set(selectedURLs)) }

    private func showItems(selecting selected: Set<URL>) {
        items = FolderListing.filter(allItems, query: search.stringValue)
        if showsIcons { grid.reloadData() } else { table.reloadData() }
        selection = IndexSet(items.indices.filter { selected.contains(items[$0].url) })
        message.isHidden = !items.isEmpty
        message.stringValue = loadError?.localizedDescription
            ?? (allItems.isEmpty ? text("This folder is empty.", "폴더가 비어 있습니다.") : text("No matches.", "검색 결과가 없습니다."))
        reloadPreview()
    }

    /// Shows the selected files in Quick Look, if it is open. A variable for the tests.
    var reloadPreview: () -> Void = {
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QLPreviewPanel.shared().reloadData() }
    }

    // MARK: View and order

    private var showsIcons: Bool { display.view != .list }
    private var iconSide: CGFloat { display.view == .largeIcons ? 104 : 56 }
    /// The list or the icons, whichever is shown.
    private var fileView: NSView { showsIcons ? grid : table }

    /// In the view that is shown.
    private var selection: IndexSet {
        get { showsIcons ? IndexSet(grid.selectionIndexPaths.map(\.item)) : table.selectedRowIndexes }
        set {
            if showsIcons {
                grid.selectionIndexPaths = Set(newValue.map { IndexPath(item: $0, section: 0) })
            } else {
                table.selectRowIndexes(newValue, byExtendingSelection: false)
            }
        }
    }

    private func scrollToTop() {
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private static func name(_ view: FolderDisplay.View) -> (title: String, symbol: String) {
        switch view {
        case .list: (text("List", "목록"), "list.bullet")
        case .icons: (text("Icons", "아이콘"), "square.grid.3x3")
        case .largeIcons: (text("Large Icons", "큰 아이콘"), "square.grid.2x2")
        }
    }

    private static func name(_ order: FolderDisplay.Order) -> String {
        switch order {
        case .name: text("Name", "이름")
        case .kind: text("Kind", "종류")
        case .dateAdded: text("Date Added", "추가된 날짜")
        case .dateModified: text("Date Modified", "수정된 날짜")
        case .size: text("Size", "크기")
        }
    }

    private func applyView() {
        if let layout = grid.collectionViewLayout as? NSCollectionViewFlowLayout {
            layout.itemSize = FileGridItem.size(iconSide: iconSide)
            layout.sectionInset = NSEdgeInsets(top: 2, left: 12, bottom: 2, right: 12)
            layout.minimumInteritemSpacing = 4
            layout.minimumLineSpacing = 6
        }
        if scroll.documentView !== fileView {
            fileView.frame = scroll.contentView.bounds
            fileView.autoresizingMask = .width
            scroll.documentView = fileView
        }
        let (title, symbol) = Self.name(display.view)
        viewButton.image = Style.icon(symbol, viewButton.toolTip ?? "")
        viewButton.setAccessibilityValue(title)
        sortButton.setAccessibilityValue(Self.name(display.order))
    }

    private func change(_ new: FolderDisplay) {
        guard new != display else { return }
        let selected = Set(selectedURLs) // read before the view changes, as each has a selection of its own
        let hadKeyboard = view.window?.firstResponder === fileView
        display = new
        allItems = new.sorted(allItems)
        applyView()
        showItems(selecting: selected)
        scrollToTop()
        if hadKeyboard { view.window?.makeFirstResponder(fileView) }
        onDisplayChange(new)
    }

    func viewItems() -> [NSMenuItem] {
        FolderDisplay.View.allCases.map { view in
            let (title, symbol) = Self.name(view)
            let item = NSMenuItem(title, #selector(chooseView), target: self)
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            item.representedObject = view
            item.state = view == display.view ? .on : .off
            return item
        }
    }

    func sortItems() -> [NSMenuItem] {
        let orders = FolderDisplay.Order.allCases.map { order in
            let item = NSMenuItem(Self.name(order), #selector(chooseOrder), target: self)
            item.representedObject = order
            item.state = order == display.order ? .on : .off
            return item
        }
        let directions = [(text("Ascending", "오름차순"), true), (text("Descending", "내림차순"), false)].map { title, isAscending in
            let item = NSMenuItem(title, #selector(chooseDirection), target: self)
            item.representedObject = isAscending
            item.state = isAscending == display.isAscending ? .on : .off
            return item
        }
        return orders + [.separator()] + directions
    }

    private func popUp(_ items: [NSMenuItem], under button: NSButton) {
        let menu = NSMenu()
        menu.items = items
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
    }

    @objc private func showViewMenu(_ sender: NSButton) { popUp(viewItems(), under: sender) }
    @objc private func showSortMenu(_ sender: NSButton) { popUp(sortItems(), under: sender) }

    @objc private func chooseView(_ sender: NSMenuItem) {
        guard let view = sender.representedObject as? FolderDisplay.View else { return }
        var new = display
        new.view = view
        change(new)
    }

    @objc private func chooseOrder(_ sender: NSMenuItem) {
        guard let order = sender.representedObject as? FolderDisplay.Order else { return }
        var new = display
        new.sort(by: order)
        change(new)
    }

    @objc private func chooseDirection(_ sender: NSMenuItem) {
        guard let isAscending = sender.representedObject as? Bool else { return }
        var new = display
        new.isAscending = isAscending
        change(new)
    }

    // MARK: Actions

    private var selectedURLs: [URL] { urls(at: selection) }
    private func urls(at rows: IndexSet) -> [URL] { rows.filter(items.indices.contains).map { items[$0].url } }

    /// A right-clicked file outside the selection is the target on its own, as in Finder.
    private var menuURLs: [URL] {
        let clicked = showsIcons ? grid.clickedItem ?? -1 : table.clickedRow
        guard clicked >= 0 else { return [] }
        return selection.contains(clicked) ? selectedURLs : urls(at: [clicked])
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
        cell.show(items[row], order: display.order)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) { reloadPreview() }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        items[row].url as NSURL
    }

    private func droppedURLs(_ info: any NSDraggingInfo) -> [URL] {
        let objects = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return (objects as? [URL] ?? []).filter { FileTransfer.canTransfer($0, to: folder) }
    }

    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        tableView.setDropRow(-1, dropOperation: .on) // the whole folder, not one row
        return allowedOperation(for: info)
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        accept(info)
        return true
    }

    private func allowedOperation(for info: any NSDraggingInfo) -> NSDragOperation {
        guard !droppedURLs(info).isEmpty else { return [] }
        // Holding Option leaves only .copy in the mask. Some sources never allow a move.
        return info.draggingSourceOperationMask.contains(.move) ? .move : info.draggingSourceOperationMask.intersection(.copy)
    }

    private func accept(_ info: any NSDraggingInfo) {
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
    }
}

// MARK: - Icons

extension FolderViewController: NSCollectionViewDataSource, NSCollectionViewDelegate {
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { items.count }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: FileGridItem.identifier, for: indexPath)
        (item as? FileGridItem)?.show(items[indexPath.item], iconSide: iconSide)
        return item
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) { reloadPreview() }
    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) { reloadPreview() }

    func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> (any NSPasteboardWriting)? {
        items[indexPath.item].url as NSURL
    }

    func collectionView(
        _ collectionView: NSCollectionView, validateDrop info: any NSDraggingInfo,
        proposedIndexPath: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
        dropOperation: UnsafeMutablePointer<NSCollectionView.DropOperation>
    ) -> NSDragOperation {
        allowedOperation(for: info)
    }

    func collectionView(
        _ collectionView: NSCollectionView, acceptDrop info: any NSDraggingInfo, indexPath: IndexPath,
        dropOperation: NSCollectionView.DropOperation
    ) -> Bool {
        accept(info)
        return true
    }
}

extension FolderViewController: NSTextFieldDelegate {
    func controlTextDidChange(_ notification: Notification) { showItems() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertNewline(_:)):
            guard !items.isEmpty else { return true }
            view.window?.makeFirstResponder(fileView)
            if selection.isEmpty { selection = [0] }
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

// MARK: - Quick Look

// The preview panel looks for its controller from the focused view upward, and finds this one.
extension FolderViewController: QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { selectedURLs.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! { selectedURLs[index] as NSURL }

    /// Arrow keys keep moving the selection while the preview has the keyboard.
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        let arrows: [UInt16] = showsIcons ? [123, 124, 125, 126] : [125, 126]
        guard event.type == .keyDown, arrows.contains(event.keyCode) else { return false }
        fileView.keyDown(with: event)
        return true
    }
}

private final class FileTableView: NSTableView {
    var onSpace: () -> Void = {}
    var onReturn: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 49: onSpace()
        case 36, 76: onReturn()
        default: super.keyDown(with: event)
        }
    }

    // The app is never active, so the first click must already act.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

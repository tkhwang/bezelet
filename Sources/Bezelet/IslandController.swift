import AppKit
import BezeletCore
import Quartz

private final class IslandPanel: NSPanel {
    var onCancel: () -> Void = {}
    /// Off after a hover, so that typing keeps going to the app in use, until the island is clicked.
    var takesKeyboard = false
    override var canBecomeKey: Bool { takesKeyboard }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            takesKeyboard = true
            makeKey()
        }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) { onCancel() }
}

/// Owns the handles and the island: where they are, and when the island opens and closes.
final class IslandController {
    private let settings: Settings
    private let menu: NSMenu
    private let panel: IslandPanel
    private let header = NSView()
    private let content = NSView()
    private let utilities: [any Utility]
    private var selected = 0
    /// For each screen, one handle per utility.
    private var handles: [(screen: NSScreen, panels: [HandlePanel])] = []
    private var geometry: IslandGeometry?
    private var closeTimer: Timer?
    private var outsideClicks: Any?
    /// Opened from the keyboard, the pointer is elsewhere; stay open until it has been inside once.
    private var pointerHasEntered = false
    private var pointerLeftAt: Date?
    /// Keeps the tape from jumping to the pointer when a drag starts.
    private var grabOffset = 0.0

    private var isOpen: Bool { geometry != nil }

    /// `menu` holds the settings; the island and its handles offer it too.
    init(settings: Settings, menu: NSMenu, utilities: [any Utility]) {
        self.settings = settings
        self.utilities = utilities
        self.menu = menu
        panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.onCancel = { [weak self] in self?.close() }
        buildContent()
        for utility in utilities {
            utility.onTapeLabelChange = { [weak self] in self?.updateHandles() }
        }
        show(0)
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.reposition() }
    }

    private func buildContent() {
        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.blendingMode = .behindWindow
        background.maskImage = .roundedMask(radius: 12)
        let gear = Style.iconButton("gearshape", text("Settings", "설정"), target: self, action: #selector(showMenu))
        for view in [header, gear, content] {
            view.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(view)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: background.topAnchor, constant: 12),
            header.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 15),
            header.trailingAnchor.constraint(equalTo: gear.leadingAnchor, constant: -12),
            gear.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            gear.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -16),
            header.heightAnchor.constraint(equalToConstant: 20),
            content.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            content.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        panel.contentView = background
    }

    @objc private func showMenu(_ sender: NSButton) {
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
    }

    private func show(_ index: Int) {
        let utility = utilities[index]
        guard index != selected || utility.view.superview !== content else { return }
        if isOpen { utilities[selected].deactivate() }
        selected = index
        content.subviews.forEach { $0.removeFromSuperview() }
        utility.view.frame = content.bounds
        utility.view.autoresizingMask = [.width, .height]
        content.addSubview(utility.view)

        header.subviews.forEach { $0.removeFromSuperview() }
        utility.header.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(utility.header)
        NSLayoutConstraint.activate([
            utility.header.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            utility.header.trailingAnchor.constraint(lessThanOrEqualTo: header.trailingAnchor),
            utility.header.centerYAnchor.constraint(equalTo: header.centerYAnchor),
        ])
        if isOpen { utility.activate(focus: false) }
    }

    // MARK: Position

    /// One geometry per utility.
    private func geometries(on screen: NSScreen) -> [IslandGeometry] {
        let lengths = utilities.map { HandlePanel.length(for: $0.tapeLabel) }
        let offsets = IslandGeometry.handleOffsets(
            lengths: lengths, position: settings.position, available: settings.edge.length(in: screen.visibleFrame)
        )
        return zip(lengths, offsets).map { length, offset in
            IslandGeometry(
                edge: settings.edge, area: screen.visibleFrame,
                showsTape: !settings.hidesHandle, handleLength: length, handleOffset: offset
            )
        }
    }

    private func updateHandles() {
        for (screen, panels) in handles {
            for (panel, (geometry, utility)) in zip(panels, zip(geometries(on: screen), utilities)) {
                panel.update(geometry: geometry, label: utility.tapeLabel)
            }
        }
    }

    /// Moves the tapes with the pointer, along their edge or over to another one.
    private func dragTape(_ phase: HandlePanel.DragPhase) {
        let pointer = NSEvent.mouseLocation
        guard let area = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })?.visibleFrame else { return }
        switch phase {
        case .began:
            close(animated: false)
            grabOffset = settings.position - settings.edge.position(of: pointer, in: area)
        case .moved:
            let edge = settings.edge.following(pointer, in: area)
            if edge != settings.edge {
                settings.edge = edge
                grabOffset = 0
            }
            settings.position = edge.position(of: pointer, in: area) + grabOffset
            updateHandles()
        }
    }

    func reposition() {
        close(animated: false)
        handles.forEach { $0.panels.forEach { $0.close() } }
        handles = NSScreen.screens.map { screen in
            let panels = geometries(on: screen).enumerated().map { index, geometry in
                let panel = HandlePanel(geometry: geometry, label: utilities[index].tapeLabel, menu: menu, onOpen: { [weak self] in
                    self?.open(index, on: screen, focus: false)
                }, onDrag: { [weak self] in
                    self?.dragTape($0)
                })
                panel.orderFrontRegardless()
                return panel
            }
            return (screen, panels)
        }
    }

    // MARK: Open and close

    /// Opens on the display with the pointer. `focus` puts the keyboard in the island.
    func toggle(focus: Bool) {
        if isOpen { close(); return }
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? NSScreen.main else { return }
        open(selected, on: screen, focus: focus)
    }

    private func open(_ index: Int, on screen: NSScreen, focus: Bool) {
        let geometry = geometries(on: screen)[index]
        // Already open: the pointer moved on to another tape, perhaps on another display.
        if let current = self.geometry {
            show(index)
            if current.area != geometry.area { move(to: geometry) }
            return
        }
        show(index)
        self.geometry = geometry
        pointerHasEntered = false
        pointerLeftAt = nil
        panel.setFrame(geometry.islandStartFrame, display: true)
        panel.alphaValue = 0
        panel.takesKeyboard = focus
        if focus { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
        utilities[selected].activate(focus: focus)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(geometry.islandFrame, display: true)
            panel.animator().alphaValue = 1
        }
        // In the default run loop mode only, so it rests while a menu is open.
        closeTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.closeIfPointerLeft() }
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, !Self.isPreviewing else { return }
            self.close()
        }
    }

    /// Takes the open island to another display, with its search and selection.
    private func move(to geometry: IslandGeometry) {
        self.geometry = geometry
        pointerHasEntered = true // it is on the tape there
        pointerLeftAt = nil
        // Through the animator, to replace an opening slide that is still running.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().setFrame(geometry.islandFrame, display: true)
            panel.animator().alphaValue = 1
        }
    }

    private static var isPreviewing: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
    }

    private func closeIfPointerLeft() {
        guard let geometry else { return }
        // A pressed button may be a file on its way out of the island, or on its way in.
        let isBusy = Self.isPreviewing || NSEvent.pressedMouseButtons != 0
        if geometry.keepOpenFrame.contains(NSEvent.mouseLocation) {
            pointerHasEntered = true
            pointerLeftAt = nil
        } else if isBusy {
            pointerLeftAt = nil
        } else if pointerHasEntered {
            let left = pointerLeftAt ?? Date()
            pointerLeftAt = left
            if Date().timeIntervalSince(left) > 0.35 { close() }
        }
    }

    func close(animated: Bool = true) {
        guard let geometry else { return }
        self.geometry = nil
        closeTimer?.invalidate()
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        if Self.isPreviewing { QLPreviewPanel.shared().orderOut(nil) }
        utilities[selected].deactivate()
        guard animated else { panel.orderOut(nil); return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().setFrame(geometry.islandStartFrame, display: true)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            // It may have been opened again meanwhile.
            guard let self, !self.isOpen else { return }
            self.panel.orderOut(nil)
        }
    }
}

private extension NSImage {
    static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

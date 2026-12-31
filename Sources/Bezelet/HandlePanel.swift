import AppKit
import BezeletCore

/// The index tape on the edge of a screen. Hovering it, or dragging files to it, opens the island.
final class HandlePanel: NSPanel {
    enum DragPhase { case began, moved }

    /// The length a tape needs for its label. Long names are cut short.
    static func length(for label: String) -> CGFloat {
        min(max(HandleView.string(label).size().width.rounded(.up) + 24, 56), 180)
    }

    init(geometry: IslandGeometry, label: String, menu: NSMenu?, onOpen: @escaping () -> Void, onDrag: @escaping (DragPhase) -> Void) {
        super.init(contentRect: geometry.handleFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        let view = HandleView(geometry: geometry, label: label, onOpen: onOpen, onDrag: onDrag)
        view.menu = menu // on right-click
        contentView = view
    }

    func update(geometry: IslandGeometry, label: String) {
        setFrame(geometry.handleFrame, display: false)
        guard let view = contentView as? HandleView else { return }
        view.edge = geometry.edge
        view.label = label
        view.needsDisplay = true
    }
}

private final class HandleView: NSView {
    var edge: Edge
    private let showsTape: Bool
    var label: String
    private let onOpen: () -> Void
    private let onDrag: (HandlePanel.DragPhase) -> Void
    private var pressedAt: NSPoint?
    private var isDragging = false
    private var pending: DispatchWorkItem?

    init(geometry: IslandGeometry, label: String, onOpen: @escaping () -> Void, onDrag: @escaping (HandlePanel.DragPhase) -> Void) {
        edge = geometry.edge
        showsTape = geometry.showsTape
        self.label = label
        self.onOpen = onOpen
        self.onDrag = onDrag
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        // A fully clear window lets the pointer through, so keep a trace of colour everywhere.
        NSColor.black.withAlphaComponent(0.02).setFill()
        bounds.fill()
        guard showsTape else { return }

        // Round only the corners that face the screen: the others lie outside the view.
        let radius: CGFloat = 4
        var tape = bounds
        switch edge {
        case .left: tape.origin.x -= radius; tape.size.width += radius
        case .right: tape.size.width += radius
        case .top: tape.size.height += radius
        case .bottom: tape.origin.y -= radius; tape.size.height += radius
        }
        let path = NSBezierPath(roundedRect: tape, xRadius: radius, yRadius: radius)
        NSColor(srgbRed: 0.98, green: 0.87, blue: 0.55, alpha: 0.92).setFill()
        path.fill()
        drawLabel()
    }

    static func string(_ label: String) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingMiddle
        return NSAttributedString(string: label, attributes: [
            .font: Style.font(11, .medium),
            .foregroundColor: NSColor.black.withAlphaComponent(0.65),
            .paragraphStyle: style,
        ])
    }

    private func drawLabel() {
        let string = Self.string(label)
        let height = string.size().height
        let width = max(bounds.width, bounds.height) - 16
        let transform = NSAffineTransform()
        transform.translateX(by: bounds.midX, yBy: bounds.midY)
        // Reads from top to bottom, like the spine of a book.
        if edge.isVertical { transform.rotate(byDegrees: -90) }
        transform.concat()
        string.draw(in: NSRect(x: -width / 2, y: -height / 2, width: width, height: height))
    }

    // A short delay keeps the island closed when the pointer only passes by, e.g. to another display.
    private func openSoon() {
        pending?.cancel()
        let work = DispatchWorkItem(block: onOpen)
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    override func mouseEntered(with event: NSEvent) { if NSEvent.pressedMouseButtons == 0 { openSoon() } }
    override func mouseExited(with event: NSEvent) { pending?.cancel() }
    override func rightMouseDown(with event: NSEvent) { pending?.cancel(); super.rightMouseDown(with: event) }

    // A click opens the island; moving with the button down moves the tape.
    override func mouseDown(with event: NSEvent) {
        pending?.cancel()
        pressedAt = NSEvent.mouseLocation
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressedAt else { return }
        let pointer = NSEvent.mouseLocation
        if !isDragging {
            guard hypot(pointer.x - pressedAt.x, pointer.y - pressedAt.y) > 4 else { return }
            isDragging = true
            pending?.cancel()
            onDrag(.began)
        }
        onDrag(.moved)
    }

    override func mouseUp(with event: NSEvent) {
        if !isDragging, pressedAt != nil { onOpen() }
        pressedAt = nil
        isDragging = false
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { openSoon(); return [] }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { pending?.cancel() }
}

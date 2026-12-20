import AppKit
import PDFKit
import CoreImage
import QuartzCore

/// Compositor-only filters: the PDF, annotations, search, and export data are untouched.
enum PDFPageDisplay {
    static func darkFilters() -> [CIFilter] {
        guard let invert = CIFilter(name: "CIColorInvert"),
              let hue = CIFilter(name: "CIHueAdjust"),
              let contrast = CIFilter(name: "CIColorControls") else { return [] }
        // Recover approximate hues after inversion, then soften white text and black paper.
        hue.setValue(Double.pi, forKey: kCIInputAngleKey)
        contrast.setValue(0.88, forKey: kCIInputContrastKey)
        contrast.setValue(-0.02, forKey: kCIInputBrightnessKey)
        return [invert, hue, contrast]
    }
}

enum AnnotationTool: String, CaseIterable { case select = "Select", pen = "Pen", marker = "Marker", eraser = "Eraser" }

/// The preview and PDF use the same midpoint curves, including the exact final endpoint.
/// Only the short live tail changes as samples arrive; completed segments stay fixed.
@MainActor final class SmoothInkPath {
    private let committed = NSBezierPath()
    private var previous: NSPoint?
    private var last: NSPoint?
    private var control: NSPoint?
    private let sampleRadius: CGFloat

    init(viewScale: CGFloat = 1) {
        sampleRadius = 3 / viewScale
    }

    func append(_ point: NSPoint, newSegment: Bool = false) {
        if newSegment {
            finishSegment(in: committed)
            previous = nil
            last = nil
        }
        defer { previous = last; last = point }
        guard let last else {
            committed.move(to: point)
            control = point
            return
        }
        guard let previous else { return }
        // A slow diagonal can arrive as a staircase of whole-pixel pointer events.
        // Smooth only closely spaced interior samples, leaving endpoints and fast
        // movements untouched. The radius is measured in view points at any zoom.
        var knot = last
        if hypot(last.x - previous.x, last.y - previous.y) <= sampleRadius,
           hypot(point.x - last.x, point.y - last.y) <= sampleRadius {
            knot.x = (previous.x + 2 * last.x + point.x) / 4
            knot.y = (previous.y + 2 * last.y + point.y) / 4
        }
        curve(toward: knot, in: committed)
        control = knot
    }

    private func curve(toward point: NSPoint, in path: NSBezierPath) {
        guard let control else { return }
        let midpoint = NSPoint(x: (control.x + point.x) / 2, y: (control.y + point.y) / 2)
        let start = path.currentPoint
        path.curve(to: midpoint,
            controlPoint1: NSPoint(x: start.x + (control.x - start.x) * 2 / 3, y: start.y + (control.y - start.y) * 2 / 3),
            controlPoint2: NSPoint(x: midpoint.x + (control.x - midpoint.x) * 2 / 3, y: midpoint.y + (control.y - midpoint.y) * 2 / 3))
    }

    private func finishSegment(in path: NSBezierPath) {
        guard let last else { return }
        if previous != nil { curve(toward: last, in: path) }
        path.line(to: previous == nil ? NSPoint(x: last.x + 0.01, y: last.y) : last)
    }

    var path: NSBezierPath {
        let result = committed.copy() as! NSBezierPath
        finishSegment(in: result)
        result.flatness = 0.05
        result.lineCapStyle = .round; result.lineJoinStyle = .round
        return result
    }
}

/// AppKit owns the plain backing layer; ink lives in a separate vector sublayer.
/// Publish paths directly during input rather than waiting for NSView's redraw cycle.
@MainActor final class InkPreviewView: NSView {
    let geometry = SmoothInkPath()
    let strokeLayer = CAShapeLayer()
    var lineWidth: CGFloat = 2.5
    var color = NSColor.systemBlue
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        renderStroke()
    }
    required init?(coder: NSCoder) { fatalError("InkPreviewView is created programmatically") }
    override var wantsUpdateLayer: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        renderStroke()
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        renderStroke()
    }
    override func layout() {
        super.layout()
        renderStroke()
    }
    override func updateLayer() { renderStroke() }
    func renderStroke() {
        guard let layer else { return }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1
        CATransaction.begin(); CATransaction.setDisableActions(true)
        layer.shouldRasterize = false
        if strokeLayer.superlayer !== layer { layer.addSublayer(strokeLayer) }
        // Request two samples per display pixel on each axis. Limit a potential
        // backing surface to the ink, keeping the path in unscaled view coordinates.
        let path = geometry.path.cgPath
        let padding = lineWidth / 2 + 1
        let rect = path.isEmpty ? .zero : path.boundingBox.insetBy(dx: -padding, dy: -padding).integral
        strokeLayer.bounds = rect
        strokeLayer.position = CGPoint(x: rect.midX, y: rect.midY)
        strokeLayer.contentsScale = scale * 2
        strokeLayer.minificationFilter = .trilinear
        strokeLayer.shouldRasterize = false
        strokeLayer.fillColor = nil
        strokeLayer.strokeColor = color.cgColor
        strokeLayer.lineWidth = lineWidth
        strokeLayer.lineCap = .round; strokeLayer.lineJoin = .round
        strokeLayer.path = path
        CATransaction.commit()
    }
}

@MainActor final class AnnotationPDFView: PDFView {
    private(set) var darkPages = false
    func setDarkPages(_ enabled: Bool) {
        guard darkPages != enabled else { return }
        cancelStroke()
        darkPages = enabled
        // Filter the full reader subtree, including its live ink overlay, so lifting the
        // pen never switches between unfiltered preview ink and filtered committed ink.
        wantsLayer = true
        contentFilters = enabled ? PDFPageDisplay.darkFilters() : []
        backgroundColor = enabled ? .white : .windowBackgroundColor
        needsDisplay = true
    }

    var tool: AnnotationTool = .select {
        didSet { if oldValue != tool { cancelStroke(); window?.invalidateCursorRects(for: self) } }
    }
    var inkColor = NSColor.systemBlue
    var markerColor = NSColor.systemYellow
    var strokeWidth: CGFloat = 2.5
    var onStroke: ((PDFPage, PDFAnnotation) -> Void)?
    var onErase: (([(PDFPage, PDFAnnotation)]) -> Void)?
    var onLayout: (() -> Void)?
    var onMarkupZoom: ((CGFloat, NSPoint) -> Void)?
    var onCancelTool: (() -> Void)?
    private var strokePage: PDFPage?
    private var paths: [[NSPoint]] = []
    private var preview: InkPreviewView?
    private struct InkHandoff {
        let page: PDFPage
        let overlay: InkPreviewView
        let submitted = ContinuousClock.now
        var unpainted: [CGRect]
    }
    private var handoffs: [UUID: InkHandoff] = [:]
    private var startsNewPath = false
    private var activeColor = NSColor.systemBlue
    private var activeWidth: CGFloat = 2.5
    private var erased: [(PDFPage, PDFAnnotation)] = []
    private var lastErasePoint: NSPoint?
    override func layout() { super.layout(); onLayout?(); scheduleInkResolutionUpdate() }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        scheduleInkResolutionUpdate()
    }

    // PDFKit draws page tiles at zoom × backing scale, but can leave annotation
    // backing stores at 1× with nearest-neighbor magnification. Redraw those
    // surfaces at display resolution, without changing PDF or thumbnail data.
    private let inkSurfaces = NSHashTable<CALayer>.weakObjects()
    private var resolutionUpdatePending = false
    func scheduleInkResolutionUpdate() {
        guard !resolutionUpdatePending else { return }
        resolutionUpdatePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.resolutionUpdatePending = false
            guard let root = self.documentView?.layer, let window = self.window else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.updateInkResolution(in: root, scale: max(1, self.scaleFactor * window.backingScaleFactor))
            CATransaction.commit()
        }
    }

    private func updateInkResolution(in layer: CALayer, scale: CGFloat) {
        if let children = layer.sublayers, !children.isEmpty {
            for child in children { updateInkResolution(in: child, scale: scale) }
            return
        }
        // Only adjust independently drawn, nearest-filtered leaves. Leave
        // ordinary page tiles, views and image layers alone.
        guard layer.delegate == nil, !(layer is CATiledLayer), !(layer is CAShapeLayer),
              !layer.bounds.isEmpty, layer.contents != nil,
              layer.magnificationFilter == .nearest || inkSurfaces.contains(layer) else { return }
        inkSurfaces.add(layer)
        layer.magnificationFilter = .linear
        // Avoid oversized backing stores for page-spanning marks at maximum zoom.
        let target = min(scale, 8192 / max(layer.bounds.width, layer.bounds.height))
        guard target >= 1, abs(layer.contentsScale - target) > 0.001 else { return }
        layer.contentsScale = target
        layer.setNeedsDisplay()
    }
    override func drawPagePost(_ page: PDFPage, to context: CGContext) {
        let rendered = ContinuousClock.now
        let clip = context.boundingBoxOfClipPath
        super.drawPagePost(page, to: context)
        // Process tile coverage and remove overlays together on the main queue.
        // A delayed callback must never acknowledge a newer stroke.
        DispatchQueue.main.async { [weak self, weak page] in
            guard let self, let page else { return }
            self.scheduleInkResolutionUpdate()
            guard !self.handoffs.isEmpty else { return }
            let completed = self.inkRendered(on: page, in: clip, at: rendered)
            if !completed.isEmpty { self.finishInkHandoff(completed) }
        }
    }
    func inkRendered(on page: PDFPage, in clip: CGRect, at rendered: ContinuousClock.Instant = .now) -> [UUID] {
        var completed: [UUID] = []
        for id in Array(handoffs.keys) {
            guard var handoff = handoffs[id], handoff.page === page, handoff.submitted <= rendered else { continue }
            // PDFKit can render a page in tiles. One tile must not retire the whole stroke.
            handoff.unpainted = handoff.unpainted.flatMap { Self.subtract(clip, from: $0) }
            handoffs[id] = handoff
            if handoff.unpainted.isEmpty { completed.append(id) }
        }
        return completed
    }
    func finishInkHandoff(_ completed: [UUID]) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for id in completed { handoffs.removeValue(forKey: id)?.overlay.removeFromSuperview() }
        CATransaction.commit()
    }
    private static func subtract(_ painted: CGRect, from rect: CGRect) -> [CGRect] {
        let overlap = rect.intersection(painted)
        guard !overlap.isNull, !overlap.isEmpty else { return [rect] }
        return [
            CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: overlap.minY - rect.minY),
            CGRect(x: rect.minX, y: overlap.maxY, width: rect.width, height: rect.maxY - overlap.maxY),
            CGRect(x: rect.minX, y: overlap.minY, width: overlap.minX - rect.minX, height: overlap.height),
            CGRect(x: overlap.maxX, y: overlap.minY, width: rect.maxX - overlap.maxX, height: overlap.height)
        ].filter { !$0.isEmpty }
    }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { cancelStroke() }
        super.viewWillMove(toWindow: newWindow)
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); needsLayout = true }
    override func resignFirstResponder() -> Bool { cancelStroke(); return super.resignFirstResponder() }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        guard hit != nil, tool != .select, document?.allowsCommenting == true, document?.isLocked == false,
              let clip = documentView?.enclosingScrollView?.contentView,
              clip.bounds.contains(clip.convert(point, from: superview)) else { return hit }
        return self
    }
    override func resetCursorRects() {
        super.resetCursorRects()
        if tool != .select { addCursorRect(visibleRect, cursor: .crosshair) }
    }
    override func magnify(with event: NSEvent) {
        guard tool != .select else { super.magnify(with: event); return }
        zoomMarkup(by: 1 + event.magnification, at: convert(event.locationInWindow, from: nil))
    }
    private func zoomMarkup(by factor: CGFloat, at point: NSPoint) {
        guard factor.isFinite, factor > 0, factor != 1, let onMarkupZoom else { return }
        // Finish any pen input received before the gesture without drawing a
        // line to the pinch's center or dropping the stroke on scale change.
        if let page = strokePage, preview != nil { commitStroke(on: page) }
        onMarkupZoom(factor, point)
    }
    override func scrollWheel(with event: NSEvent) {
        if tool != .select, event.modifierFlags.contains(.command) {
            let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.01 : 0.12)
            zoomMarkup(by: exp(delta), at: convert(event.locationInWindow, from: nil))
            return
        }
        cancelStroke()
        if tool != .select, let scroll = documentView?.enclosingScrollView { scroll.scrollWheel(with: event) }
        else { super.scrollWheel(with: event) }
    }
    override func mouseDown(with event: NSEvent) {
        guard tool != .select else { super.mouseDown(with: event); return }
        cancelStroke(keepingHandoffs: true)
        guard document?.allowsCommenting == true, document?.isLocked == false else { return }
        let location = convert(event.locationInWindow, from: nil)
        guard let page = page(for: location, nearest: false), strokeWidth.isFinite, strokeWidth > 0 else { return }
        window?.makeFirstResponder(self)
        strokePage = page
        if tool == .eraser { erase(at: location); return }
        // Resolve dynamic system colors once so the saved stroke has the preview's exact color.
        let selectedColor = tool == .marker ? markerColor : inkColor
        activeColor = (selectedColor.usingColorSpace(.sRGB) ?? selectedColor).withAlphaComponent(tool == .marker ? 0.3 : 1)
        activeWidth = tool == .marker ? strokeWidth * 6 : strokeWidth
        let overlay = InkPreviewView(frame: bounds)
        overlay.autoresizingMask = [.width, .height]
        overlay.color = activeColor
        overlay.lineWidth = activeWidth * scaleFactor
        addSubview(overlay, positioned: .above, relativeTo: nil)
        preview = overlay
        appendPoint(convert(location, to: page), final: true)
    }
    override func mouseDragged(with event: NSEvent) {
        guard tool != .select else { super.mouseDragged(with: event); return }
        if tool == .eraser { if strokePage != nil { erase(at: convert(event.locationInWindow, from: nil)) }; return }
        guard let page = strokePage else { return }
        appendPoint(convert(convert(event.locationInWindow, from: nil), to: page))
    }
    override func mouseUp(with event: NSEvent) {
        guard tool != .select else { super.mouseUp(with: event); return }
        guard let page = strokePage else { return }
        if tool == .eraser {
            erase(at: convert(event.locationInWindow, from: nil))
            let removed = erased
            erased = []
            cancelStroke()
            if !removed.isEmpty { onErase?(removed) }
            return
        }
        // Mouse-up may be the only event after mouse-down, or extend the final drag sample.
        appendPoint(convert(convert(event.locationInWindow, from: nil), to: page), final: true)
        commitStroke(on: page)
    }
    private func commitStroke(on page: PDFPage) {
        let annotation = Self.ink(paths: paths, color: activeColor, width: activeWidth, viewScale: scaleFactor)
        // Keep the exact live layer until this PDFView draws the updated page. Forcing
        // displayIfNeeded here blocks pointer events and still cannot flush PDFKit's tiles.
        if let annotation, let preview {
            preview.renderStroke() // Include the mouse-up endpoint even before the next frame.
            let inkBounds = preview.geometry.path.bounds.insetBy(dx: -preview.lineWidth, dy: -preview.lineWidth)
            let visibleInk = convert(inkBounds, from: preview).intersection(visibleRect)
            handoffs[UUID()] = InkHandoff(page: page, overlay: preview, unpainted: visibleInk.isEmpty ? [] : [visibleInk])
            self.preview = nil
            cancelStroke(keepingHandoffs: true)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            page.addAnnotation(annotation)
            CATransaction.commit()
            scheduleInkResolutionUpdate()
            onStroke?(page, annotation)
        } else { cancelStroke() }
    }
    private func appendPoint(_ point: NSPoint, final: Bool = false) {
        guard let page = strokePage, let preview else { return }
        guard point.x.isFinite, point.y.isFinite, page.bounds(for: displayBox).contains(point) else {
            startsNewPath = true; return
        }
        let last = startsNewPath ? nil : paths.last?.last
        if let last {
            let distance = hypot(point.x - last.x, point.y - last.y)
            let pixelsPerPoint = max(scaleFactor, 0.1) * (window?.backingScaleFactor ?? 1)
            if distance < (final ? 0.001 : 0.25 / pixelsPerPoint) { return }
        }
        let position = preview.convert(convert(point, from: page), from: self)
        preview.geometry.append(position, newSegment: last == nil)
        if last == nil { paths.append([point]) }
        else { paths[paths.count - 1].append(point) }
        startsNewPath = false
        preview.renderStroke()
    }
    override func cancelOperation(_ sender: Any?) { cancelStroke(); tool = .select; onCancelTool?() }
    func cancelStroke(keepingHandoffs: Bool = false) {
        // An interrupted eraser gesture is rolled back, just like an unfinished pen stroke.
        erased.forEach { $0.0.addAnnotation($0.1) }; erased = []; lastErasePoint = nil
        preview?.removeFromSuperview(); preview = nil; strokePage = nil; paths = []; startsNewPath = false
        if !keepingHandoffs {
            handoffs.values.forEach { $0.overlay.removeFromSuperview() }
            handoffs.removeAll()
        }
    }
    private func erase(at location: NSPoint) {
        guard document?.allowsCommenting == true, document?.isLocked == false else { return }
        let start = lastErasePoint ?? location
        let distance = hypot(location.x - start.x, location.y - start.y)
        // Sweep between delivered events so a fast drag does not skip thin strokes.
        let steps = max(1, Int(ceil(distance / 4)))
        for step in 1...steps {
            let fraction = CGFloat(step) / CGFloat(steps)
            let sample = NSPoint(x: start.x + (location.x - start.x) * fraction, y: start.y + (location.y - start.y) * fraction)
            guard let page = page(for: sample, nearest: false) else { continue }
            let point = convert(sample, to: page)
            let radius = 6 / max(scaleFactor, 0.1)
            for annotation in page.annotations where Self.eraserHits(annotation, at: point, radius: radius) {
                page.removeAnnotation(annotation); erased.append((page, annotation))
            }
        }
        lastErasePoint = location
        needsDisplay = true
    }
    static func eraserHits(_ annotation: PDFAnnotation, at point: NSPoint, radius: CGFloat) -> Bool {
        let flags = (annotation.value(forAnnotationKey: .flags) as? NSNumber)?.intValue ?? 0
        guard annotation.shouldDisplay, flags & (128 | 512) == 0,
              annotation.bounds.insetBy(dx: -radius, dy: -radius).contains(point) else { return false }
        // PDFAnnotation.type omits the slash present in PDFAnnotationSubtype.rawValue.
        if annotation.type == "Highlight" { return true }
        guard annotation.type == "Ink" else { return false }
        let local = NSPoint(x: point.x - annotation.bounds.minX, y: point.y - annotation.bounds.minY)
        // Use actual ink geometry, not its bounding box: blank space inside a loop is not ink.
        for path in annotation.paths ?? [] {
            let cg = CGMutablePath()
            var controls = [NSPoint](repeating: .zero, count: 3)
            for index in 0..<path.elementCount {
                switch path.element(at: index, associatedPoints: &controls) {
                case .moveTo: cg.move(to: controls[0])
                case .lineTo: cg.addLine(to: controls[0])
                case .cubicCurveTo: cg.addCurve(to: controls[2], control1: controls[0], control2: controls[1])
                case .quadraticCurveTo: cg.addQuadCurve(to: controls[1], control: controls[0])
                case .closePath: cg.closeSubpath()
                @unknown default: break
                }
            }
            if cg.copy(strokingWithWidth: max(0.1, annotation.border?.lineWidth ?? 1) + radius * 2,
                       lineCap: .round, lineJoin: .round, miterLimit: 10).contains(local) { return true }
        }
        return false
    }
    static func ink(points: [NSPoint], page: PDFPage, color: NSColor, width: CGFloat) -> PDFAnnotation? {
        ink(paths: [points], color: color, width: width)
    }
    private static func ink(paths: [[NSPoint]], color: NSColor, width: CGFloat, viewScale: CGFloat = 1) -> PDFAnnotation? {
        let points = paths.flatMap { $0 }
        guard !points.isEmpty, width.isFinite, width > 0,
              points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        let minX = points.map(\.x).min()!, maxX = points.map(\.x).max()!
        let minY = points.map(\.y).min()!, maxY = points.map(\.y).max()!
        let bounds = CGRect(x: minX - width, y: minY - width, width: maxX - minX + width * 2, height: maxY - minY + width * 2)
        let annotation = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        annotation.color = color
        let border = PDFBorder(); border.lineWidth = width; annotation.border = border
        for points in paths where !points.isEmpty {
            let geometry = SmoothInkPath(viewScale: viewScale)
            for point in points { geometry.append(NSPoint(x: point.x - bounds.minX, y: point.y - bounds.minY)) }
            annotation.add(geometry.path)
        }
        annotation.modificationDate = .now
        return annotation
    }
}

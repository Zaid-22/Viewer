import AppKit
import PDFKit

enum AnnotationTool: String, CaseIterable { case select = "Select", pen = "Pen", marker = "Marker", eraser = "Eraser" }

/// A transient overlay keeps pointer tracking out of PDFKit's annotation/tile machinery.
@MainActor private final class InkPreviewView: NSView {
    let path = NSBezierPath()
    var color = NSColor.systemBlue
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        color.setStroke()
        path.stroke()
    }
}

@MainActor final class AnnotationPDFView: PDFView {
    var tool: AnnotationTool = .select {
        didSet { if oldValue != tool { cancelStroke(); window?.invalidateCursorRects(for: self) } }
    }
    var inkColor = NSColor.systemBlue
    var markerColor = NSColor.systemYellow
    var strokeWidth: CGFloat = 2.5
    var onStroke: ((PDFPage, PDFAnnotation) -> Void)?
    var onErase: (([(PDFPage, PDFAnnotation)]) -> Void)?
    var onLayout: (() -> Void)?
    var onCancelTool: (() -> Void)?
    private var strokePage: PDFPage?
    private var paths: [[NSPoint]] = []
    private var preview: InkPreviewView?
    private var startsNewPath = false
    private var activeColor = NSColor.systemBlue
    private var activeWidth: CGFloat = 2.5
    private var erased: [(PDFPage, PDFAnnotation)] = []
    private var lastErasePoint: NSPoint?
    override func layout() { super.layout(); onLayout?() }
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
    override func scrollWheel(with event: NSEvent) {
        cancelStroke()
        if tool != .select, let scroll = documentView?.enclosingScrollView { scroll.scrollWheel(with: event) }
        else { super.scrollWheel(with: event) }
    }
    override func mouseDown(with event: NSEvent) {
        guard tool != .select else { super.mouseDown(with: event); return }
        cancelStroke()
        guard document?.allowsCommenting == true, document?.isLocked == false else { return }
        let location = convert(event.locationInWindow, from: nil)
        guard let page = page(for: location, nearest: false), strokeWidth.isFinite, strokeWidth > 0 else { return }
        window?.makeFirstResponder(self)
        strokePage = page
        if tool == .eraser { erase(at: location); return }
        activeColor = tool == .marker ? markerColor.withAlphaComponent(0.3) : inkColor
        activeWidth = tool == .marker ? strokeWidth * 6 : strokeWidth
        let overlay = InkPreviewView(frame: bounds)
        overlay.autoresizingMask = [.width, .height]
        overlay.color = activeColor
        overlay.path.lineWidth = activeWidth * scaleFactor
        overlay.path.lineCapStyle = .round; overlay.path.lineJoinStyle = .round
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
        let annotation = Self.ink(paths: paths, color: activeColor, width: activeWidth)
        cancelStroke()
        if let annotation { page.addAnnotation(annotation); onStroke?(page, annotation) }
    }
    private func appendPoint(_ point: NSPoint, final: Bool = false) {
        guard let page = strokePage, let preview else { return }
        guard point.x.isFinite, point.y.isFinite, page.bounds(for: displayBox).contains(point) else {
            startsNewPath = true; return
        }
        let last = startsNewPath ? nil : paths.last?.last
        if let last {
            let distance = hypot(point.x - last.x, point.y - last.y)
            if distance < (final ? 0.001 : max(0.6, 1 / max(scaleFactor, 0.1))) { return }
        }
        let position = preview.convert(convert(point, from: page), from: self)
        if last == nil {
            paths.append([point]); preview.path.move(to: position)
            // A tiny round-capped segment makes a click visible as a dot in both preview and export.
            preview.path.line(to: NSPoint(x: position.x + 0.01 * scaleFactor, y: position.y))
            preview.path.move(to: position)
        } else {
            paths[paths.count - 1].append(point); preview.path.line(to: position)
        }
        startsNewPath = false
        let previous = last.map { preview.convert(convert($0, from: page), from: self) } ?? position
        let dirty = NSRect(x: min(previous.x, position.x), y: min(previous.y, position.y),
                           width: abs(previous.x - position.x), height: abs(previous.y - position.y))
            .insetBy(dx: -preview.path.lineWidth - 2, dy: -preview.path.lineWidth - 2)
        preview.setNeedsDisplay(dirty)
    }
    override func cancelOperation(_ sender: Any?) { cancelStroke(); tool = .select; onCancelTool?() }
    func cancelStroke() {
        // An interrupted eraser gesture is rolled back, just like an unfinished pen stroke.
        erased.forEach { $0.0.addAnnotation($0.1) }; erased = []; lastErasePoint = nil
        preview?.removeFromSuperview(); preview = nil; strokePage = nil; paths = []; startsNewPath = false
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
    private static func ink(paths: [[NSPoint]], color: NSColor, width: CGFloat) -> PDFAnnotation? {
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
            let path = NSBezierPath()
            let first = NSPoint(x: points[0].x - bounds.minX, y: points[0].y - bounds.minY)
            path.move(to: first)
            for p in points.dropFirst() { path.line(to: NSPoint(x: p.x - bounds.minX, y: p.y - bounds.minY)) }
            if points.count == 1 { path.line(to: NSPoint(x: first.x + 0.01, y: first.y)) }
            path.lineCapStyle = .round; path.lineJoinStyle = .round
            annotation.add(path)
        }
        annotation.modificationDate = .now
        return annotation
    }
}

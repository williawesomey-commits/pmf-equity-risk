// The app's own motion: a launch splash whose falling line draws itself while the
// dashboard loads, a progress line for refreshes, and a short "up to date" note.
// Everything holds still when System Settings → Accessibility → Reduce motion is on.

import Cocoa
import QuartzCore

func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
            blue: CGFloat(v & 0xFF) / 255, alpha: a)
}

/// Dashboard colours, light and dark, so the app's own pieces match the page.
enum Palette {
    static func dynamic(_ light: UInt32, _ dark: UInt32) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? hex(dark) : hex(light) }
    }
    static let page = dynamic(0xF3F5F8, 0x11151B)
    static let ink = dynamic(0x152130, 0xE7EBF0)
    static let warn = dynamic(0xB83A2E, 0xFF7B6B)
}

var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
private let easeOut = CAMediaTimingFunction(controlPoints: 0.2, 0.7, 0.2, 1)

// MARK: - Splash

final class SplashView: NSView {
    private let mark = CALayer()
    private let line = CAShapeLayer()
    private let area = CAGradientLayer()
    private let dot = CAShapeLayer()
    private let title = NSTextField(labelWithString: "PMF Equity Risk")
    private let status = NSTextField(labelWithString: "Loading the latest data")
    private let shownAt = Date()
    private var dismissing = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(mark)
        buildMark()
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        title.textColor = .labelColor
        title.alignment = .center
        status.font = .systemFont(ofSize: 13)
        status.textColor = .secondaryLabelColor
        status.alignment = .center
        addSubview(title)
        addSubview(status)
        if !reduceMotion { animateIn() }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = Palette.page.cgColor }
    // Swallow clicks while it covers the page.
    override func hitTest(_ point: NSPoint) -> NSView? { dismissing ? nil : self }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mark.position = CGPoint(x: bounds.midX, y: bounds.midY + 34)
        CATransaction.commit()
        let h: CGFloat = 22
        title.frame = NSRect(x: 0, y: mark.frame.minY - 44, width: bounds.width, height: h)
        status.frame = NSRect(x: 0, y: title.frame.minY - 22, width: bounds.width, height: 18)
    }

    /// The app icon, rebuilt from layers so its line can be drawn live.
    private func buildMark() {
        let side: CGFloat = 112, k = side / 824
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x - 100) * k, y: (y - 100) * k) }
        mark.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        mark.shadowColor = NSColor.black.cgColor
        mark.shadowOpacity = 0.28
        mark.shadowRadius = 12
        mark.shadowOffset = CGSize(width: 0, height: -5)

        let body = CAGradientLayer()
        body.frame = mark.bounds
        body.colors = [hex(0x26384F).cgColor, hex(0x111A25).cgColor]
        body.startPoint = CGPoint(x: 0.5, y: 1)
        body.endPoint = CGPoint(x: 0.5, y: 0)
        body.cornerRadius = 185 * k
        body.cornerCurve = .continuous
        body.masksToBounds = true
        mark.addSublayer(body)

        for y in [300.0, 440.0, 580.0, 720.0] {
            let g = CALayer()
            g.frame = CGRect(origin: p(190, y), size: CGSize(width: 644 * k, height: 0.75))
            g.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
            body.addSublayer(g)
        }

        let bench = CAShapeLayer()
        let bp = CGMutablePath(); bp.move(to: p(190, 580)); bp.addLine(to: p(834, 580))
        bench.path = bp
        bench.strokeColor = hex(0x8C99FF, 0.9).cgColor
        bench.lineWidth = 2.2
        bench.lineCap = .round
        bench.lineDashPattern = [0.01, 6.3]
        body.addSublayer(bench)

        let pts = [p(200, 720), p(330, 650), p(445, 700), p(565, 520), p(680, 560), p(800, 330)]
        let lp = CGMutablePath(); lp.addLines(between: pts)
        let ap = CGMutablePath()
        ap.move(to: CGPoint(x: pts[0].x, y: 0)); ap.addLines(between: pts)
        ap.addLine(to: CGPoint(x: pts.last!.x, y: 0)); ap.closeSubpath()
        let areaMask = CAShapeLayer(); areaMask.path = ap
        area.frame = mark.bounds
        area.colors = [hex(0xFF7B6B, 0.38).cgColor, hex(0xFF7B6B, 0).cgColor]
        area.startPoint = CGPoint(x: 0.5, y: 0.65)
        area.endPoint = CGPoint(x: 0.5, y: 0)
        area.mask = areaMask
        body.addSublayer(area)

        line.path = lp
        line.fillColor = nil
        line.strokeColor = hex(0xFF7B6B).cgColor
        line.lineWidth = 44 * k
        line.lineCap = .round
        line.lineJoin = .round
        body.addSublayer(line)

        let end = pts.last!
        let ring = CGMutablePath()
        ring.addEllipse(in: CGRect(x: end.x - 52 * k, y: end.y - 52 * k, width: 104 * k, height: 104 * k))
        let inner = CAShapeLayer()
        inner.path = CGPath(ellipseIn: CGRect(x: end.x - 36 * k, y: end.y - 36 * k, width: 72 * k, height: 72 * k), transform: nil)
        inner.fillColor = hex(0xFF7B6B).cgColor
        dot.path = ring
        dot.fillColor = hex(0x152130).cgColor
        dot.bounds = mark.bounds
        dot.anchorPoint = CGPoint(x: end.x / side, y: end.y / side)
        dot.position = end
        dot.addSublayer(inner)
        body.addSublayer(dot)
    }

    /// The mark settles in, then its line draws, holds, wipes and redraws until the data is in.
    private func animateIn() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0; fade.toValue = 1; fade.duration = 0.45
        let settle = CABasicAnimation(keyPath: "transform.scale")
        settle.fromValue = 0.9; settle.toValue = 1; settle.duration = 0.7; settle.timingFunction = easeOut
        mark.add(fade, forKey: "fade")
        mark.add(settle, forKey: "settle")

        let cycle: CFTimeInterval = 2.4, start = CACurrentMediaTime() + 0.3
        let times: [NSNumber] = [0, 0.45, 0.78, 0.96, 1]
        func loop(_ key: String, _ values: [Any], on layer: CALayer, timing: CAMediaTimingFunction? = nil) {
            let a = CAKeyframeAnimation(keyPath: key)
            a.values = values; a.keyTimes = times; a.duration = cycle
            a.beginTime = start; a.repeatCount = .infinity; a.fillMode = .backwards
            if let timing { a.timingFunctions = [timing, timing, timing, timing] }
            layer.add(a, forKey: key)
        }
        loop("strokeEnd", [0, 1, 1, 1, 1], on: line, timing: easeOut)
        loop("strokeStart", [0, 0, 0, 1, 1], on: line, timing: easeOut)
        loop("opacity", [0, 0.2, 1, 0, 0], on: area)
        loop("transform.scale", [0.01, 0.01, 1, 1, 0.01], on: dot, timing: CAMediaTimingFunction(controlPoints: 0.3, 1.6, 0.5, 1))
    }

    /// Fades away once the dashboard is drawn. Stays up at least 0.8 s so it never flickers.
    func dismiss() {
        guard !dismissing else { return }
        dismissing = true
        let wait = max(0, 0.8 - Date().timeIntervalSince(shownAt))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = reduceMotion ? 0.2 : 0.45
                ctx.timingFunction = easeOut
                self.animator().alphaValue = 0
            }, completionHandler: { self.removeFromSuperview() })
        }
    }
}

// MARK: - Progress line

final class ProgressLine: NSView {
    private let bar = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        bar.anchorPoint = CGPoint(x: 0, y: 0)
        bar.frame = CGRect(x: 0, y: 0, width: 0, height: frame.height)
        layer?.addSublayer(bar)
        alphaValue = 0
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { bar.backgroundColor = Palette.warn.cgColor }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private var shown = 0.0

    func begin() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        bar.bounds.size.width = 0
        CATransaction.commit()
        shown = 0
        alphaValue = 1
        set(0.08)
    }

    /// Moves forward only, so the line never jumps back.
    func set(_ fraction: Double) {
        guard alphaValue > 0, fraction > shown else { return }
        shown = fraction
        CATransaction.begin()
        CATransaction.setAnimationDuration(reduceMotion ? 0 : 0.35)
        CATransaction.setAnimationTimingFunction(easeOut)
        bar.bounds.size = CGSize(width: bounds.width * fraction, height: bounds.height)
        CATransaction.commit()
    }

    func finish() {
        guard alphaValue > 0 else { return }
        set(1)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.4
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.animator().alphaValue = 0
        })
    }

    func cancel() { alphaValue = 0 }
}

// MARK: - Toast

final class Toast: NSView {
    private let label = NSTextField(labelWithString: "")
    private var hide: DispatchWorkItem?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 15
        layer?.cornerCurve = .continuous
        layer?.shadowOpacity = 0.18
        layer?.shadowRadius = 10
        layer?.shadowOffset = CGSize(width: 0, height: -3)
        label.font = .systemFont(ofSize: 12.5, weight: .medium)
        label.textColor = Palette.page
        addSubview(label)
        alphaValue = 0
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = Palette.ink.cgColor }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ text: String, in parent: NSView) {
        label.stringValue = text
        label.sizeToFit()
        let w = ceil(label.frame.width) + 30, h: CGFloat = 30
        let restY = parent.bounds.height - h - 14
        frame = NSRect(x: round((parent.bounds.width - w) / 2), y: restY + (reduceMotion ? 0 : 12), width: w, height: h)
        autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        label.frame = NSRect(x: 15, y: round((h - label.frame.height) / 2), width: label.frame.width, height: label.frame.height)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            ctx.timingFunction = easeOut
            self.animator().alphaValue = 1
            self.animator().setFrameOrigin(NSPoint(x: self.frame.minX, y: restY))
        }
        hide?.cancel()
        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.4
                self?.animator().alphaValue = 0
            }
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8, execute: work)
    }
}

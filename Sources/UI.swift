import AppKit

// Two looks. Classic follows macOS: its font, its colors, light or dark. Eva is black with orange structure, a colored fill
// only for a state, and kanji next to English, never instead of it; see docs/DESIGN.md.
// The pieces below draw themselves in either, so the windows are written once and built again when the theme changes.
enum Theme: String, CaseIterable {
    case classic, eva

    static var current = Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .classic {
        didSet { UserDefaults.standard.set(current.rawValue, forKey: "theme") }
    }

    var name: String { self == .eva ? "Eva" : "Classic" }

    // The app's icon, in its own windows and in Finder. AppIcon is Classic's; Eva's goes on the way Get Info puts one on, next
    // to what's signed, so permissions stay. At launch it's only added if it's missing, as it is after an update, and an
    // icon someone put there themselves is left alone.
    static func showIcon(switched: Bool = false) {
        let app = Bundle.main.bundlePath
        guard let icon = Bundle.main.image(forResource: current == .eva ? "Eva" : "AppIcon") else { return }
        NSApp.applicationIconImage = icon
        guard app.hasSuffix(".app"), switched || current == .eva && !FileManager.default.fileExists(atPath: app + "/Icon\r") else { return }
        NSWorkspace.shared.setIcon(current == .eva ? icon : nil, forFile: app)
    }
}

var eva: Bool { Theme.current == .eva }

// Eva's palette.
enum Eva {
    static let orange = color("ff9a1f") // structure, keys, what's selected; warm
    static let ember = color("b0702a")  // kanji and quiet labels: orange, dimmed but still readable
    static let line = color("583916")   // rules, outlines, empty meter segments
    static let blue = color("3ea8e0")   // load and usage
    static let green = color("5be08a")  // fine
    static let red = color("e8302a")    // hot, error
    static let text = color("e9e6e0")
    static let dim = color("9a958c")
    static let panel = color("0b0907")
}

// What a color is for, in the current theme.
enum Ink {
    static var text: NSColor { eva ? Eva.text : .labelColor }
    static var dim: NSColor { eva ? Eva.dim : .secondaryLabelColor }
    static var title: NSColor { eva ? Eva.orange : .labelColor } // names and keys
    static var glyph: NSColor { eva ? Eva.ember : .secondaryLabelColor }
    static var accent: NSColor { eva ? Eva.orange : .controlAccentColor }
    static var fine: NSColor { eva ? Eva.green : .systemGreen }
    static var warm: NSColor { eva ? Eva.orange : .systemOrange }
    static var hot: NSColor { eva ? Eva.red : .systemRed }
}

func color(_ hex: String) -> NSColor {
    let v = Int(hex, radix: 16) ?? 0
    return NSColor(srgbRed: CGFloat(v >> 16 & 0xff) / 255, green: CGFloat(v >> 8 & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
}

func face(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
    eva ? .monospacedSystemFont(ofSize: size, weight: weight) : .monospacedDigitSystemFont(ofSize: size, weight: weight)
}

var strong: NSFont.Weight { eva ? .bold : .semibold }

func text(_ s: String, _ size: CGFloat = 12, _ weight: NSFont.Weight = .regular, _ c: NSColor = Ink.text) -> NSAttributedString {
    NSAttributedString(string: s, attributes: [.font: face(size, weight), .foregroundColor: c])
}

func + (a: NSAttributedString, b: NSAttributedString) -> NSAttributedString {
    let s = NSMutableAttributedString(attributedString: a)
    s.append(b)
    return s
}

// A section's name. VoiceOver gets only the English, as in name().
func heading(_ kanji: String, _ name: String, size: CGFloat = 12) -> NSTextField {
    guard eva else { return label(name, size: size, weight: .semibold) }
    let l = NSTextField(labelWithAttributedString: text(kanji + " ", 11, .semibold, Eva.ember) + text(name.uppercased(), 11, .bold, Eva.orange))
    l.cell?.setAccessibilityValue(name)
    steady(l, size)
    return l
}

// A box with its top-left and bottom-right corners cut at 45°.
func cut(_ r: NSRect, _ c: CGFloat, flipped: Bool = false) -> NSBezierPath {
    let (top, bottom) = flipped ? (r.minY, r.maxY) : (r.maxY, r.minY), d = flipped ? -c : c
    let p = NSBezierPath()
    p.move(to: NSPoint(x: r.minX + c, y: top))
    p.line(to: NSPoint(x: r.maxX, y: top))
    p.line(to: NSPoint(x: r.maxX, y: bottom + d))
    p.line(to: NSPoint(x: r.maxX - c, y: bottom))
    p.line(to: NSPoint(x: r.minX, y: bottom))
    p.line(to: NSPoint(x: r.minX, y: top - d))
    p.close()
    return p
}

func rounded(_ r: NSRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }

// Every border in Eva is this wide; only the rules between rows are thinner. A path to outline starts half of it inside its box.
let border: CGFloat = 2

func outline(_ p: NSBezierPath, _ c: NSColor, _ width: CGFloat = border) {
    p.lineWidth = width
    c.setStroke()
    p.stroke()
}

// Eva's one surface: near-black with an outline.
func drawPanel(_ r: NSRect, cut c: CGFloat = 12, fill: NSColor = Eva.panel, flipped: Bool = false) {
    let p = cut(r.insetBy(dx: border / 2, dy: border / 2), c, flipped: flipped)
    fill.setFill()
    p.fill()
    outline(p, Eva.line)
}

// A box around a group of rows, or a tile inside one.
final class Panel: NSView {
    private let tile: Bool

    init(_ content: NSView, inset: CGFloat = 12, tile: Bool = false) {
        self.tile = tile
        super.init(frame: .zero)
        pin(content, in: self, inset: inset)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_: NSRect) {
        if eva { return drawPanel(bounds, cut: tile ? 0 : 12) }
        if tile {
            NSColor.labelColor.withAlphaComponent(0.05).setFill()
            return rounded(bounds, 8).fill()
        }
        let p = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), 9.5)
        NSColor.controlBackgroundColor.setFill()
        p.fill()
        outline(p, .separatorColor, 1)
    }
}

// A permission that's granted. In Eva a state is black text on its color.
func allowedMark() -> NSView {
    eva ? Badge("許可", "Allowed", Eva.green)
        : stack([symbol("checkmark.circle.fill", size: 12, color: .systemGreen), label("Allowed", size: 12, color: Ink.dim)], vertical: false, spacing: 4)
}

private final class Badge: NSView {
    private let fill: NSColor, words: NSAttributedString

    init(_ kanji: String, _ name: String, _ fill: NSColor) {
        self.fill = fill
        words = text("\(kanji) \(name.uppercased())", 11, .bold, .black)
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(name)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: ceil(words.size().width) + 14, height: 20) }

    override func draw(_: NSRect) {
        fill.setFill()
        bounds.fill()
        words.draw(at: NSPoint(x: 7, y: bounds.midY - words.size().height / 2))
    }
}

// A slanted segment bar, ▰▰▰▱▱.
private func drawMeter(_ r: NSRect, _ percent: Double, _ c: NSColor, segments: Int) {
    let step = r.width / CGFloat(segments), slant = min(r.height * 0.5, step * 0.35)
    let lit = percent <= 0 ? 0 : max(1, Int((percent / 100 * Double(segments)).rounded()))
    for i in 0..<segments {
        let x = r.minX + CGFloat(i) * step, w = step - 2
        let p = NSBezierPath()
        p.move(to: NSPoint(x: x, y: r.minY))
        p.line(to: NSPoint(x: x + w - slant, y: r.minY))
        p.line(to: NSPoint(x: x + w, y: r.maxY))
        p.line(to: NSPoint(x: x + slant, y: r.maxY))
        p.close()
        (i < lit ? c : Eva.line.withAlphaComponent(0.55)).setFill()
        p.fill()
    }
}

// How busy something is, in percent. Blue in Eva, because blue is load.
final class Meter: NSView {
    private let bar = eva ? nil : NSProgressIndicator()
    var value = 0.0 {
        didSet {
            bar?.doubleValue = value
            setAccessibilityValue(value)
            if value != oldValue { needsDisplay = true }
        }
    }

    init() {
        super.init(frame: .zero)
        if let bar { // brings its own accessibility
            bar.isIndeterminate = false
            bar.controlSize = .small
            bar.maxValue = 100
            pin(bar, in: self)
            return
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
        setAccessibilityMinValue(0)
        setAccessibilityMaxValue(100)
        setAccessibilityValue(value)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: eva ? 12 : NSView.noIntrinsicMetric) }

    override func draw(_: NSRect) { if eva { drawMeter(bounds.insetBy(dx: 0, dy: 2), value, Eva.blue, segments: max(10, Int(bounds.width / 9))) } }
}

// Shows the hand over a control. Cursor rects do that too, but only in the active app's key window, and a menu bar app's windows
// often aren't: macOS can refuse to activate it, and its panel never does.
private final class Hand: NSObject {
    static let shared = Hand()

    @objc func mouseEntered(with e: NSEvent) { point(e) }
    @objc func mouseMoved(with e: NSEvent) { point(e) }
    @objc func mouseExited(with _: NSEvent) { NSCursor.arrow.set() }

    private func point(_ e: NSEvent) {
        let control = e.window?.contentView?.hitTest(e.locationInWindow) as? NSControl
        if control?.isEnabled != false { NSCursor.pointingHand.set() }
    }
}

extension NSView {
    func showsHand() {
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: Hand.shared))
    }
}

// An on/off switch: macOS's own, or Eva's.
protocol OnOff: NSControl { var state: NSControl.StateValue { get set } }
extension NSSwitch: OnOff {}
extension Switch: OnOff {}

func onOff(_ target: AnyObject, _ action: Selector) -> OnOff {
    if eva { return Switch(target: target, action: action) }
    let sw = NSSwitch()
    sw.controlSize = .small
    sw.target = target
    sw.action = action
    return sw
}

// Eva's. A checkbox underneath, which brings the keyboard, focus and VoiceOver support of NSSwitch.
final class Switch: NSButton {
    init(target: AnyObject?, action: Selector) {
        super.init(frame: .zero)
        setButtonType(.switch)
        title = ""
        self.target = target
        self.action = action
        cell?.setAccessibilityRole(.button) // what NSSwitch says it is
        cell?.setAccessibilitySubrole(.switch)
        showsHand()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: 40, height: 20) }

    override func draw(_: NSRect) {
        let on = state == .on, dimmed: CGFloat = isEnabled ? 1 : 0.35
        let p = cut(bounds.insetBy(dx: border / 2, dy: border / 2), 5, flipped: isFlipped)
        Eva.orange.withAlphaComponent((isHighlighted ? 0.24 : on ? 0.12 : 0) * dimmed).setFill()
        p.fill()
        outline(p, (on ? Eva.orange : Eva.line).withAlphaComponent(dimmed))
        (on ? Eva.orange : Eva.ember).withAlphaComponent(dimmed).setFill()
        cut(NSRect(x: on ? bounds.maxX - 20 : 4, y: 4, width: 16, height: bounds.height - 8), 3, flipped: isFlipped).fill()
    }

    override var isEnabled: Bool { didSet { if isEnabled != oldValue { window?.invalidateCursorRects(for: self) } } }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { cut(bounds, 5, flipped: isFlipped).fill() }
}

// Every button. In Eva it's outlined with small cuts: the one to press is orange, the rest are quiet.
// Kanji show only in Eva, the symbol only in Classic.
final class Chip: NSButton {
    private let kanji: String, icon: String?, primary: Bool, small: Bool

    init(_ kanji: String, _ name: String, symbol: String? = nil, primary: Bool = false, height: CGFloat = 32, target: AnyObject?, action: Selector) {
        self.kanji = kanji
        icon = symbol
        self.primary = primary
        small = height < 30
        super.init(frame: .zero)
        title = name
        isBordered = false
        self.target = target
        self.action = action
        heightAnchor.constraint(equalToConstant: height).isActive = true
        if eva { showsHand() }
    }

    required init?(coder: NSCoder) { fatalError() }

    private var ink: NSColor { eva ? primary ? Eva.orange : Eva.dim : primary ? .white : .labelColor }

    private var words: NSAttributedString {
        guard eva else { return text(title, small ? 12 : 13, .medium, ink) }
        let word = text(title.uppercased(), 12, primary ? .bold : .medium, ink)
        return kanji.isEmpty ? word : text(kanji + " ", 12, .semibold, primary ? Eva.orange : Eva.ember) + word
    }

    private var glyph: NSImage? {
        guard !eva, let icon else { return nil }
        return NSImage(systemSymbolName: icon, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium).applying(.init(paletteColors: [ink])))
    }

    override var intrinsicContentSize: NSSize {
        let w = ceil(words.size().width) + (glyph.map { $0.size.width + 5 } ?? 0) + 22
        return NSSize(width: eva ? w : max(w, 64), height: NSView.noIntrinsicMetric)
    }

    // The panel's glass would wash out the colors, so this draws as it would on a plain window.
    override var allowsVibrancy: Bool { false }
    override func draw(_: NSRect) {
        NSAppearance(named: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) ?? .aqua)?.performAsCurrentDrawingAppearance(paint)
    }

    private func paint() {
        if eva {
            let p = cut(bounds.insetBy(dx: border / 2, dy: border / 2), 6, flipped: isFlipped)
            Eva.orange.withAlphaComponent(isHighlighted ? 0.24 : primary ? 0.12 : 0).setFill()
            p.fill()
            outline(p, primary ? Eva.orange : Eva.line)
        } else if primary {
            NSColor.controlAccentColor.withSystemEffect(isHighlighted ? .pressed : .none).setFill()
            rounded(bounds, radius).fill()
        } else {
            let p = rounded(bounds.insetBy(dx: 0.5, dy: 0.5), radius - 0.5)
            (isHighlighted ? NSColor.labelColor.withAlphaComponent(0.08) : .controlBackgroundColor).setFill()
            p.fill()
            outline(p, .separatorColor, 1)
        }
        let s = words.size(), img = glyph, lead = img.map { $0.size.width + 5 } ?? 0
        let x = bounds.midX - (s.width + lead) / 2
        img?.draw(in: NSRect(x: x, y: bounds.midY - img!.size.height / 2, width: img!.size.width, height: img!.size.height),
                  from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        words.draw(at: NSPoint(x: x + lead, y: bounds.midY - s.height / 2))
    }

    private var radius: CGFloat { small ? 6 : 8 }

    override func resetCursorRects() { if eva { addCursorRect(bounds, cursor: .pointingHand) } }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { (eva ? cut(bounds, 6, flipped: isFlipped) : rounded(bounds, radius)).fill() }
}

// A pop-up menu of choices: macOS's own in Classic, since overriding how it draws changes its look.
func picker(_ titles: [String], selected: Int, width: CGFloat, target: AnyObject, action: Selector) -> NSPopUpButton {
    let p = eva ? PopUp() : NSPopUpButton()
    p.addItems(withTitles: titles)
    p.selectItem(at: selected)
    p.controlSize = .small
    p.font = eva ? face(11) : .systemFont(ofSize: 12)
    p.target = target
    p.action = action
    p.widthAnchor.constraint(equalToConstant: width).isActive = true
    if eva {
        p.heightAnchor.constraint(equalToConstant: 24).isActive = true
        p.showsHand()
    }
    return p
}

private final class PopUp: NSPopUpButton {
    override func draw(_: NSRect) {
        let dimmed: CGFloat = isEnabled ? 1 : 0.35
        let p = cut(bounds.insetBy(dx: border / 2, dy: border / 2), 6, flipped: isFlipped)
        Eva.orange.withAlphaComponent(isHighlighted ? 0.24 : 0).setFill()
        p.fill()
        outline(p, Eva.line.withAlphaComponent(dimmed))
        let arrow = text("▾", 12, .bold, Eva.orange.withAlphaComponent(dimmed)), s = arrow.size()
        arrow.draw(at: NSPoint(x: bounds.maxX - s.width - 9, y: bounds.midY - s.height / 2))
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        let words = NSMutableAttributedString(attributedString: text(titleOfSelectedItem ?? "", 11, .regular, Eva.text.withAlphaComponent(dimmed)))
        words.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: words.length))
        let h = ceil(words.size().height)
        words.draw(in: NSRect(x: 10, y: bounds.midY - h / 2, width: bounds.width - s.width - 24, height: h))
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

// Faint scanlines over a whole window, like a CRT. Never takes a click.
final class Scanlines: NSView {
    private let corner: CGFloat

    init(cut corner: CGFloat = 0) {
        self.corner = corner
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_: NSPoint) -> NSView? { nil }

    override func draw(_ r: NSRect) {
        cut(bounds, corner).addClip()
        NSColor.black.withAlphaComponent(0.15).setFill()
        for y in stride(from: (r.minY / 3).rounded(.down) * 3, to: r.maxY, by: 3) { NSRect(x: r.minX, y: y, width: r.width, height: 1).fill(using: .sourceOver) }
    }
}

// A layer's corner radius doesn't clip the blur behind a window; a mask image does, and the shadow follows it.
func roundedMask(radius r: CGFloat) -> NSImage {
    let img = NSImage(size: NSSize(width: 2 * r + 1, height: 2 * r + 1), flipped: false) { rect in
        NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
        return true
    }
    img.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
    img.resizingMode = .stretch
    return img
}

// What a window of ours needs for the theme: Eva is always dark, with scanlines over the content.
func dress(_ w: NSWindow, _ content: NSView) {
    w.appearance = eva ? NSAppearance(named: .darkAqua) : nil
    w.backgroundColor = eva ? .black : .windowBackgroundColor
    if eva {
        w.colorSpace = .sRGB // as in the switcher
        pin(Scanlines(), in: content)
    }
}

// A theme repaints, it never resizes: a line in Eva's font is as tall as one in macOS's at Classic's `size`.
func steady(_ l: NSTextField, _ size: CGFloat) {
    guard eva else { return }
    let classic = NSTextField(labelWithString: "0")
    classic.font = .systemFont(ofSize: size)
    l.heightAnchor.constraint(equalToConstant: classic.intrinsicContentSize.height).isActive = true
}

// `size` is Classic's. Eva's font is wider, so it's a point smaller where the text is 13, or `evaSize`.
func label(_ s: String, size: CGFloat = 13, evaSize: CGFloat? = nil, weight: NSFont.Weight = .regular, color: NSColor = Ink.text) -> NSTextField {
    let l = NSTextField(labelWithString: s)
    l.font = face(eva ? evaSize ?? (size == 13 ? 12 : size) : size, weight)
    l.textColor = color
    steady(l, size)
    return l
}

// In Eva a name is drawn in capitals, but VoiceOver gets it in normal case: it may spell capitals out.
// For a text field or a button it asks the cell, not the view.
func name(_ s: String, size: CGFloat = 13, evaSize: CGFloat? = nil, weight: NSFont.Weight = .regular, color: NSColor = Ink.text) -> NSTextField {
    let l = label(eva ? s.uppercased() : s, size: size, evaSize: evaSize, weight: weight, color: color)
    l.cell?.setAccessibilityValue(s)
    return l
}

func note(_ s: String) -> NSTextField {
    let l = NSTextField(wrappingLabelWithString: s)
    l.font = face(11)
    l.textColor = Ink.dim
    return l
}

func symbol(_ name: String, size: CGFloat = 13, color: NSColor = Ink.glyph, in v: NSImageView = NSImageView()) -> NSImageView {
    v.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)!
    v.symbolConfiguration = .init(pointSize: size, weight: .medium)
    v.contentTintColor = color
    return v
}

func stack(_ views: [NSView], vertical: Bool = true, spacing: CGFloat = 8, align: NSLayoutConstraint.Attribute? = nil) -> NSStackView {
    let s = NSStackView(views: views)
    s.orientation = vertical ? .vertical : .horizontal
    s.spacing = spacing
    s.alignment = align ?? (vertical ? .leading : .centerY)
    return s
}

// Make every arranged view as wide as its vertical stack.
func stretch(_ s: NSStackView) {
    for v in s.arrangedSubviews { v.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true }
}

func pin(_ v: NSView, in parent: NSView, inset: CGFloat = 0) {
    v.translatesAutoresizingMaskIntoConstraints = false
    parent.addSubview(v)
    NSLayoutConstraint.activate([
        v.topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
        v.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset),
        v.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
        v.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
    ])
}

// A thin rule that starts after the row's glyph.
func divider() -> NSView {
    let b = NSBox()
    if eva {
        b.boxType = .custom
        b.borderWidth = 0
        b.fillColor = Eva.line
        b.heightAnchor.constraint(equalToConstant: 1).isActive = true
    } else {
        b.boxType = .separator
    }
    b.translatesAutoresizingMaskIntoConstraints = false
    let v = NSView()
    v.addSubview(b)
    NSLayoutConstraint.activate([
        b.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 34),
        b.trailingAnchor.constraint(equalTo: v.trailingAnchor),
        b.topAnchor.constraint(equalTo: v.topAnchor),
        b.bottomAnchor.constraint(equalTo: v.bottomAnchor),
    ])
    return v
}

// A row's glyph: bare in Eva, white on a colored rounded square in Classic.
func rowGlyph(_ icon: String, _ tint: NSColor) -> NSView {
    if eva {
        let img = symbol(icon, size: 15)
        img.widthAnchor.constraint(equalToConstant: 24).isActive = true
        img.heightAnchor.constraint(equalToConstant: 24).isActive = true
        return img
    }
    let box = NSBox(), img = symbol(icon, size: 12, color: .white)
    box.boxType = .custom
    box.borderWidth = 0
    box.cornerRadius = 6
    box.fillColor = tint
    img.translatesAutoresizingMaskIntoConstraints = false
    box.addSubview(img)
    NSLayoutConstraint.activate([
        box.widthAnchor.constraint(equalToConstant: 24), box.heightAnchor.constraint(equalToConstant: 24),
        img.centerXAnchor.constraint(equalTo: box.centerXAnchor), img.centerYAnchor.constraint(equalTo: box.centerYAnchor),
    ])
    return box
}

// Glyph, title and detail on the left, a control on the right.
func featureRow(_ icon: String, _ title: String, _ detail: NSTextField, _ accessory: NSView, tint: NSColor) -> NSView {
    let words = stack([name(title, weight: eva ? .bold : .regular), detail], spacing: 1)
    words.setContentHuggingPriority(.defaultLow, for: .horizontal)
    words.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    accessory.setContentHuggingPriority(.required, for: .horizontal)
    accessory.setContentCompressionResistancePriority(.required, for: .horizontal)
    let row = stack([rowGlyph(icon, tint), words, accessory], vertical: false, spacing: 10)
    row.distribution = .fill
    return row
}

func sectionTitle(_ kanji: String, _ name: String) -> NSView {
    let pad = stack([eva ? heading(kanji, name, size: 11) : label(name.uppercased(), size: 11, weight: .semibold, color: Ink.dim)])
    pad.edgeInsets = NSEdgeInsets(top: 4, left: 4, bottom: 0, right: 0)
    return pad
}

enum Permission: String, CaseIterable {
    case accessibility, screenRecording

    var granted: Bool { self == .accessibility ? AXIsProcessTrusted() : CGPreflightScreenCaptureAccess() }

    // Clears Floe's own entry before asking. An entry left by another build still looks switched on in
    // System Settings but doesn't apply to this one, and macOS only prompts for apps it has no entry for.
    func request() {
        Permission.reset(self == .accessibility ? "Accessibility" : "ScreenCapture")
        if self == .accessibility {
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        } else {
            CGRequestScreenCaptureAccess()
        }
    }

    static func reset(_ service: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", service, Bundle.main.bundleIdentifier!]
        p.standardOutput = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }
}

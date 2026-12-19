// Daymark — a calendar wallpaper for macOS that redraws itself every day.
//
// It draws the month name, a small month grid and the month's number, huge,
// and circles today's date in the grid with a hand-drawn pen loop.
//
//   daymark apply  [--theme light|dark|auto] [--week-start sun|mon] [--force] [--no-iphone]
//   daymark restore    (puts back the wallpaper you had before)
//   daymark render --out file.png [--device mac|iphone] [--date 2026-11-11]
//                  [--size 1512x982] [--scale 2] [--theme light|dark] [--week-start sun|mon]

import AppKit
import CoreText
import ImageIO
import UniformTypeIdentifiers

/// Bump when the drawing changes, so `apply` redraws wallpapers made by an older build.
let designVersion = "2"

// MARK: - Options

enum Theme: String {
    case light, dark, auto

    var resolved: Theme {
        guard self == .auto else { return self }
        return UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" ? .dark : .light
    }
}

struct Options {
    var command = "apply"
    var date = Date()
    var out: String?
    var device = Device.mac
    var size: CGSize?   // nil: the device's default
    var scale: CGFloat?
    var theme = Theme.light
    var weekStartsMonday = false
    var force = false
    var iphone = true  // apply: also keep iPhone lock screens in iCloud Drive
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(("daymark: " + message + "\n").data(using: .utf8)!)
    exit(1)
}

let usage = """
    usage:
      daymark apply  [--theme light|dark|auto] [--week-start sun|mon] [--force] [--no-iphone]
      daymark restore
      daymark welcome [--theme ...] [--week-start sun|mon]   (the installer's closing screen)
      daymark render --out file.png [--device mac|iphone] [--date YYYY-MM-DD]
                     [--size WxH] [--scale N] [--theme light|dark] [--week-start sun|mon]
    """

func parseOptions() -> Options {
    var o = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    if let first = args.first, !first.hasPrefix("-") { o.command = first; args.removeFirst() }
    var i = 0
    func value() -> String {
        i += 1
        guard i < args.count else { fail("missing value for \(args[i - 1])") }
        return args[i]
    }
    while i < args.count {
        switch args[i] {
        case "--out": o.out = value()
        case "--date":
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.calendar = Calendar(identifier: .gregorian)
            f.dateFormat = "yyyy-MM-dd"
            guard let d = f.date(from: value()) else { fail("--date must look like 2026-11-11") }
            o.date = d
        case "--size":
            let parts = value().lowercased().split(separator: "x").compactMap { Double($0) }
            guard parts.count == 2 else { fail("--size must look like 1512x982") }
            o.size = CGSize(width: parts[0], height: parts[1])
        case "--scale":
            guard let s = Double(value()), s > 0 else { fail("--scale must be a number") }
            o.scale = CGFloat(s)
        case "--device":
            guard let d = Device(rawValue: value()) else { fail("--device must be mac or iphone") }
            o.device = d
        case "--theme":
            guard let t = Theme(rawValue: value()) else { fail("--theme must be light, dark or auto") }
            o.theme = t
        case "--week-start":
            let v = value().lowercased()
            guard v == "sun" || v == "mon" else { fail("--week-start must be sun or mon") }
            o.weekStartsMonday = v == "mon"
        case "--force": o.force = true
        case "--no-iphone": o.iphone = false
        case "-h", "--help": print(usage); exit(0)
        default: fail("unknown option \(args[i])\n\(usage)")
        }
        i += 1
    }
    return o
}

// MARK: - Colours and type

func hex(_ v: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
            green: CGFloat((v >> 8) & 0xFF) / 255,
            blue: CGFloat(v & 0xFF) / 255,
            alpha: alpha)
}

struct Palette {
    var background, ink, text, weekend, muted, rule, pen: CGColor

    static let light = Palette(background: hex(0xECECEA), ink: hex(0x0E0E0E), text: hex(0x343434),
                               weekend: hex(0xB9AEAC), muted: hex(0x9B9B98), rule: hex(0xD3D3D0),
                               pen: hex(0xD8432F))
    static let dark = Palette(background: hex(0x131313), ink: hex(0xF1F0EC), text: hex(0xCDCCC8),
                              weekend: hex(0x6D6563), muted: hex(0x7B7A77), rule: hex(0x2C2C2C),
                              pen: hex(0xF05A3E))

    static func of(_ theme: Theme) -> Palette { theme.resolved == .dark ? .dark : .light }
}

func font(_ name: String, _ size: CGFloat) -> CTFont {
    CTFontCreateWithName(name as CFString, size, nil)
}

let monthNames = ["January", "February", "March", "April", "May", "June", "July",
                  "August", "September", "October", "November", "December"]
let weekdayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]  // Calendar weekday 1...7

/// One line of text, with its glyph-ink bounds so things can be aligned to what is visible.
struct TextLine {
    let line: CTLine
    /// Ink bounds relative to the baseline origin, y pointing up.
    let ink: CGRect

    init(_ string: String, font: CTFont, color: CGColor, tracking: CGFloat = 0) {
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking,
        ]
        line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attrs))
        ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    }

    /// Visible bounds on the (y-down) canvas when the baseline starts at `origin`.
    func inkRect(at origin: CGPoint) -> CGRect {
        CGRect(x: origin.x + ink.minX, y: origin.y - ink.maxY, width: ink.width, height: ink.height)
    }

    func draw(_ ctx: CGContext, at origin: CGPoint) {
        ctx.textPosition = origin
        CTLineDraw(line, ctx)
    }
}

// MARK: - Hand-drawn pen loop

/// Small deterministic generator (SplitMix64), so a day's loops look the same on every screen.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> CGFloat { CGFloat(next() >> 11) / CGFloat(UInt64(1) << 53) }
    mutating func range(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * unit() }
    mutating func sign() -> CGFloat { unit() < 0.5 ? -1 : 1 }
}

func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
    let t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

/// An uneven loop drawn the way a hand does it: it starts top-left, goes round
/// counter-clockwise a little more than once, never quite meets itself, and the
/// pen line swells and thins along the way.
func drawPenLoop(_ ctx: CGContext, center: CGPoint, rx: CGFloat, ry: CGFloat, width: CGFloat,
                 maxTilt: CGFloat, color: CGColor, rng: inout SeededRandom) {
    let tilt = rng.range(-maxTilt, maxTilt * 0.4)
    let start = rng.range(-0.95, -0.62) * .pi
    let sweep = 2 * .pi + rng.range(0.22, 0.48)
    let spiral = rng.range(0.04, 0.08) * rng.sign()
    let a2 = rng.range(0.012, 0.028), p2 = rng.range(0, 2 * .pi)
    let a3 = rng.range(0.006, 0.015), p3 = rng.range(0, 2 * .pi)
    let drift = CGPoint(x: rng.range(-0.04, 0.04) * rx, y: rng.range(-0.06, 0.06) * ry)
    let pressurePhase = rng.range(0, 2 * .pi)

    let n = 600
    var points: [CGPoint] = []
    var widths: [CGFloat] = []
    let cosT = cos(tilt), sinT = sin(tilt)
    for i in 0...n {
        let s = CGFloat(i) / CGFloat(n)
        let t = start - sweep * s
        let k = 1 + a2 * sin(2 * t + p2) + a3 * sin(3 * t + p3) + spiral * (s - 0.5)
        let ex = rx * k * cos(t), ey = ry * k * sin(t)
        points.append(CGPoint(x: center.x + drift.x * s + ex * cosT - ey * sinT,
                              y: center.y + drift.y * s + ex * sinT + ey * cosT))
        let taperIn = 0.6 + 0.4 * smoothstep(0, 0.04, s)
        let taperOut = 1 - 0.5 * smoothstep(0.86, 1, s)
        let pressure = 1 + 0.12 * sin(3 * .pi * s + pressurePhase)
        widths.append(width * taperIn * taperOut * pressure)
    }

    // Outline the stroke as a ribbon: one side forward, the other side back.
    let path = CGMutablePath()
    var back: [CGPoint] = []
    for i in 0...n {
        let a = points[max(0, i - 1)], b = points[min(n, i + 1)]
        let len = max(hypot(b.x - a.x, b.y - a.y), 1e-6)
        let nx = -(b.y - a.y) / len, ny = (b.x - a.x) / len
        let h = widths[i] / 2
        let p = points[i]
        let front = CGPoint(x: p.x + nx * h, y: p.y + ny * h)
        if i == 0 { path.move(to: front) } else { path.addLine(to: front) }
        back.append(CGPoint(x: p.x - nx * h, y: p.y - ny * h))
    }
    for p in back.reversed() { path.addLine(to: p) }
    path.closeSubpath()

    ctx.setFillColor(color)
    ctx.addPath(path)
    ctx.fillPath()
    for i in [0, n] {  // round pen tips
        let r = widths[i] / 2
        ctx.fillEllipse(in: CGRect(x: points[i].x - r, y: points[i].y - r, width: 2 * r, height: 2 * r))
    }
}

// MARK: - Wallpaper

struct Day {
    let year, month, day: Int
    let weekdayOfFirst: Int  // 1 = Sunday ... 7 = Saturday
    let daysInMonth: Int

    init(_ date: Date) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let c = cal.dateComponents([.year, .month, .day], from: date)
        year = c.year!; month = c.month!; day = c.day!
        let first = cal.date(from: DateComponents(year: year, month: month, day: 1))!
        weekdayOfFirst = cal.component(.weekday, from: first)
        daysInMonth = cal.range(of: .day, in: .month, for: first)!.count
    }

    var stamp: String { String(format: "%04d-%02d-%02d", year, month, day) }
    var seed: UInt64 { UInt64(year * 10_000 + month * 100 + day) &* 0x2545_F491_4F6C_DD1D }
}

enum Device: String {
    case mac, iphone

    /// Default canvas: a 14" MacBook Pro, and the largest current iPhone (other iPhones scale it down).
    var defaultSize: CGSize { self == .mac ? CGSize(width: 1512, height: 982) : CGSize(width: 430, height: 932) }
    var defaultScale: CGFloat { self == .mac ? 2 : 3 }
}

/// Sizes of the small month grid, in points.
struct GridMetrics {
    var columnWidth, rowHeight, numberSize, headerSize, firstRowGap, ruleGap, penWidth: CGFloat

    /// Approximate visible width, from the first column to the end of the last.
    var width: CGFloat { 6 * columnWidth + 1.3 * numberSize }
}

/// Weekday headers, a hairline, and the days of the month, with today circled.
/// `origin` is where the first weekday header's baseline starts.
func drawMonthGrid(_ ctx: CGContext, day: Day, palette p: Palette, at origin: CGPoint, metrics m: GridMetrics,
                   weekStartsMonday: Bool, rng: inout SeededRandom) {
    let firstWeekday = weekStartsMonday ? 2 : 1
    let headerFont = font("HelveticaNeue", m.headerSize)
    for c in 0..<7 {
        let weekday = (firstWeekday - 1 + c) % 7 + 1
        TextLine(weekdayNames[weekday - 1], font: headerFont, color: p.muted, tracking: 0.02 * m.headerSize)
            .draw(ctx, at: CGPoint(x: origin.x + CGFloat(c) * m.columnWidth, y: origin.y))
    }
    ctx.setFillColor(p.rule)
    ctx.fill(CGRect(x: origin.x, y: origin.y + m.ruleGap, width: m.width,
                    height: max(m.headerSize / 14, 0.5)))

    let firstColumn = (day.weekdayOfFirst - firstWeekday + 7) % 7
    let numberFont = font("HelveticaNeue", m.numberSize)
    let todayFont = font("HelveticaNeue-Medium", m.numberSize)
    for d in 1...day.daysInMonth {
        let cell = firstColumn + d - 1
        let column = cell % 7, row = cell / 7
        let weekday = (firstWeekday - 1 + column) % 7 + 1
        let isWeekend = weekday == 1 || weekday == 7
        let isToday = d == day.day
        let color = isToday ? p.ink : (isWeekend ? p.weekend : p.text)
        let number = TextLine(String(d), font: isToday ? todayFont : numberFont, color: color)
        let at = CGPoint(x: origin.x + CGFloat(column) * m.columnWidth,
                         y: origin.y + m.firstRowGap + CGFloat(row) * m.rowHeight)
        number.draw(ctx, at: at)
        if isToday {
            let r = number.inkRect(at: at)
            drawPenLoop(ctx, center: CGPoint(x: r.midX, y: r.midY),
                        rx: max(r.width / 2 + 0.50 * m.numberSize, 0.78 * m.numberSize),
                        ry: r.height / 2 + 0.42 * m.numberSize, width: m.penWidth, maxTilt: 0.12,
                        color: p.pen, rng: &rng)
        }
    }
}

/// Draws `text` huge in Helvetica Neue Bold with its glyph tops at `top`: `capHeight` tall,
/// or smaller if it would be wider than `maxWidth`. It is placed so its visible right edge
/// (or, if `centered`, its centre) sits at `anchorX`.
func drawBigNumber(_ ctx: CGContext, _ text: String, color: CGColor, top: CGFloat, capHeight: CGFloat,
                   maxWidth: CGFloat, anchorX: CGFloat, centered: Bool) {
    let reference: CGFloat = 1000
    let bigFont = font("HelveticaNeue-Bold", reference)
    let digits = text.map { TextLine(String($0), font: bigFont, color: color) }
    let gap = 0.026 * reference  // tight, even spacing between the digits' ink
    let refWidth = digits.reduce(0) { $0 + $1.ink.width } + gap * CGFloat(digits.count - 1)
    let refTop = digits.map(\.ink.maxY).max()!
    let scale = min(capHeight / refTop, maxWidth / refWidth)
    let left = centered ? anchorX - refWidth * scale / 2 : anchorX - refWidth * scale

    ctx.saveGState()
    ctx.translateBy(x: left, y: top + refTop * scale)
    ctx.scaleBy(x: scale, y: scale)
    var x: CGFloat = 0
    for d in digits {
        d.draw(ctx, at: CGPoint(x: x - d.ink.minX, y: 0))
        x += d.ink.width + gap
    }
    ctx.restoreGState()
}

/// Draws the wallpaper into a y-down canvas of `size` points.
func drawWallpaper(_ ctx: CGContext, size: CGSize, day: Day, palette p: Palette, weekStartsMonday: Bool,
                   device: Device) {
    ctx.setFillColor(p.background)
    ctx.fill(CGRect(origin: .zero, size: size))
    var rng = SeededRandom(seed: day.seed)
    switch device {
    case .mac: drawDesktopLayout(ctx, size: size, day: day, palette: p, weekStartsMonday: weekStartsMonday, rng: &rng)
    case .iphone: drawPhoneLayout(ctx, size: size, day: day, palette: p, weekStartsMonday: weekStartsMonday, rng: &rng)
    }
}

/// Mac: month and grid on the left, the month's number huge on the right, bleeding off the bottom.
func drawDesktopLayout(_ ctx: CGContext, size: CGSize, day: Day, palette p: Palette, weekStartsMonday: Bool,
                       rng: inout SeededRandom) {
    let W = size.width, H = size.height
    let u = min(W / 1512, H / 982)  // 1 on a 14" MacBook Pro at its default resolution
    let left = (W * 0.086).rounded()

    let titleSize = 58 * u
    let title = TextLine(monthNames[day.month - 1], font: font("HelveticaNeue-Bold", titleSize),
                         color: p.ink, tracking: -0.022 * titleSize)
    let titleOrigin = CGPoint(x: left, y: (H * 0.355).rounded())
    title.draw(ctx, at: titleOrigin)

    let yearOrigin = CGPoint(x: left + 1 * u, y: titleOrigin.y + 36 * u)
    TextLine(String(day.year), font: font("HelveticaNeue-Medium", 12 * u), color: p.muted,
             tracking: 0.04 * 12 * u).draw(ctx, at: yearOrigin)

    let grid = GridMetrics(columnWidth: 44 * u, rowHeight: 40 * u, numberSize: 18 * u, headerSize: 10.5 * u,
                           firstRowGap: 44 * u, ruleGap: 11 * u, penWidth: 1.5 * u)
    drawMonthGrid(ctx, day: day, palette: p, at: CGPoint(x: left, y: yearOrigin.y + 48 * u), metrics: grid,
                  weekStartsMonday: weekStartsMonday, rng: &rng)

    let gridRight = left + 7 * grid.columnWidth
    let rightEdge = W * 0.905
    drawBigNumber(ctx, String(day.month), color: p.ink, top: H * 0.49, capHeight: H * 0.70,
                  maxWidth: min(W * 0.56, rightEdge - gridRight - W * 0.06), anchorX: rightEdge, centered: false)
}

/// iPhone lock screen: everything centred, starting below the clock, with the month's
/// number huge at the bottom, bleeding off the edge.
func drawPhoneLayout(_ ctx: CGContext, size: CGSize, day: Day, palette p: Palette, weekStartsMonday: Bool,
                     rng: inout SeededRandom) {
    let W = size.width, H = size.height
    let u = min(W / 430, H / 932)  // 1 on an iPhone Pro Max

    let titleSize = 36 * u
    let title = TextLine(monthNames[day.month - 1], font: font("HelveticaNeue-Bold", titleSize),
                         color: p.ink, tracking: -0.022 * titleSize)
    let titleOrigin = CGPoint(x: (W - title.ink.width) / 2 - title.ink.minX, y: (H * 0.385).rounded())
    title.draw(ctx, at: titleOrigin)

    let year = TextLine(String(day.year), font: font("HelveticaNeue-Medium", 11 * u), color: p.muted,
                        tracking: 0.04 * 11 * u)
    let yearOrigin = CGPoint(x: (W - year.ink.width) / 2 - year.ink.minX, y: titleOrigin.y + 26 * u)
    year.draw(ctx, at: yearOrigin)

    let grid = GridMetrics(columnWidth: 45 * u, rowHeight: 33 * u, numberSize: 16 * u, headerSize: 9.5 * u,
                           firstRowGap: 36 * u, ruleGap: 10 * u, penWidth: 1.4 * u)
    drawMonthGrid(ctx, day: day, palette: p, at: CGPoint(x: (W - grid.width) / 2, y: yearOrigin.y + 44 * u),
                  metrics: grid, weekStartsMonday: weekStartsMonday, rng: &rng)

    drawBigNumber(ctx, String(day.month), color: p.ink, top: H * 0.715, capHeight: H * 0.36,
                  maxWidth: W * 0.84, anchorX: W / 2, centered: true)
}

func renderImage(size: CGSize, scale: CGFloat, day: Day, palette: Palette, weekStartsMonday: Bool,
                 device: Device = .mac) -> CGImage {
    let pw = Int((size.width * scale).rounded()), ph = Int((size.height * scale).rounded())
    guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fail("could not create a \(pw)x\(ph) canvas") }
    // Work in points with y pointing down; flip the text matrix back so glyphs stay upright.
    ctx.scaleBy(x: scale, y: scale)
    ctx.translateBy(x: 0, y: size.height)
    ctx.scaleBy(x: 1, y: -1)
    ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    ctx.setShouldSmoothFonts(false)
    drawWallpaper(ctx, size: size, day: day, palette: palette, weekStartsMonday: weekStartsMonday, device: device)
    return ctx.makeImage()!
}

func tryWritePNG(_ image: CGImage, to url: URL) -> Bool {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { return false }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest)
}

func writePNG(_ image: CGImage, to url: URL) {
    guard tryWritePNG(image, to: url) else { fail("cannot write \(url.path)") }
}

// MARK: - Applying to the desktop

let supportDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Daymark", isDirectory: true)
let wallpaperDir = supportDir.appendingPathComponent("wallpapers", isDirectory: true)
/// The wallpaper each screen had before Daymark took over, for `daymark restore`.
let previousFile = supportDir.appendingPathComponent("previous-wallpapers.json")

func loadPrevious() -> [String: String] {
    guard let data = try? Data(contentsOf: previousFile),
          let map = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
    return map
}

/// Sets the wallpaper and checks that macOS took it. Recent macOS versions silently
/// ignore the request from a bare command-line tool, so daymark ships inside an app bundle.
func setWallpaper(_ url: URL, on screen: NSScreen) {
    do {
        try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [
            .imageScaling: NSNumber(value: NSImageScaling.scaleProportionallyUpOrDown.rawValue),
            .allowClipping: true,
        ])
    } catch {
        fail("could not set the wallpaper on \(screen.localizedName): \(error.localizedDescription)")
    }
    // macOS applies the change a moment later, so wait for it to show up.
    let deadline = Date().addingTimeInterval(5)
    var shown = NSWorkspace.shared.desktopImageURL(for: screen)
    while shown?.standardizedFileURL.path != url.standardizedFileURL.path, Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        shown = NSWorkspace.shared.desktopImageURL(for: screen)
    }
    guard shown?.standardizedFileURL.path == url.standardizedFileURL.path else {
        let hint = Bundle.main.bundleIdentifier == nil ? " (run it from Daymark.app/Contents/MacOS/daymark)" : ""
        fail("macOS did not accept the wallpaper on \(screen.localizedName)\(hint); it still shows \(shown?.path ?? "nothing")")
    }
}

func screensOrFail() -> [NSScreen] {
    _ = NSApplication.shared  // connects to the window server so NSScreen is populated
    let screens = NSScreen.screens
    guard !screens.isEmpty else { fail("no screens found") }
    return screens
}

func applyToScreens(_ o: Options) {
    let fm = FileManager.default
    try? fm.createDirectory(at: wallpaperDir, withIntermediateDirectories: true)

    let day = Day(o.date)
    let theme = o.theme.resolved
    let palette = Palette.of(theme)
    let workspace = NSWorkspace.shared
    let screens = screensOrFail()
    var previous = loadPrevious()
    var justSet: Set<String> = []

    for screen in screens {
        let current = workspace.desktopImageURL(for: screen)
        if let current, !current.lastPathComponent.hasPrefix("daymark-") {
            previous[screen.localizedName] = current.path
        }
        let size = screen.frame.size, scale = screen.backingScaleFactor
        let key = "daymark-v\(designVersion)-\(day.stamp)-\(Int(size.width))x\(Int(size.height))"
            + "@\(Int(scale))x-\(theme.rawValue)-\(o.weekStartsMonday ? "mon" : "sun")"
        if !o.force, let current, current.lastPathComponent.hasPrefix(key + "-"),
           fm.fileExists(atPath: current.path) {
            continue  // already showing today's wallpaper
        }
        // A new file name each time: macOS caches wallpapers by path.
        let url = wallpaperDir.appendingPathComponent("\(key)-\(Int(Date().timeIntervalSince1970)).png")
        writePNG(renderImage(size: size, scale: scale, day: day, palette: palette,
                             weekStartsMonday: o.weekStartsMonday), to: url)
        setWallpaper(url, on: screen)
        justSet.insert(url.lastPathComponent)
        print("daymark: \(screen.localizedName) → \(url.lastPathComponent)")
    }

    if let data = try? JSONEncoder().encode(previous) { try? data.write(to: previousFile) }

    // Remove wallpapers no screen is showing any more.
    let inUse = Set(screens.compactMap { workspace.desktopImageURL(for: $0)?.lastPathComponent }).union(justSet)
    for name in (try? fm.contentsOfDirectory(atPath: wallpaperDir.path)) ?? []
    where name.hasPrefix("daymark-") && name.hasSuffix(".png") && !inUse.contains(name) {
        try? fm.removeItem(at: wallpaperDir.appendingPathComponent(name))
    }

    if o.iphone { syncPhoneImages(o) }
}

/// Keeps iCloud Drive/Daymark filled with iPhone lock screens named by date (2026-12-19.png),
/// from yesterday to six weeks ahead, so a Shortcut on the iPhone can pick today's even when
/// this Mac was asleep at midnight.
func syncPhoneImages(_ o: Options) {
    let fm = FileManager.default
    let iCloud = fm.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    guard fm.fileExists(atPath: iCloud.path) else { return }  // iCloud Drive is off
    let dir = iCloud.appendingPathComponent("Daymark", isDirectory: true)
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

    let theme: Theme = o.theme == .dark ? .dark : .light  // drawn ahead of time, so auto means light
    let settings = "v\(designVersion)-\(theme.rawValue)-\(o.weekStartsMonday ? "mon" : "sun")"
    let settingsFile = dir.appendingPathComponent(".settings")
    let redrawAll = (try? String(contentsOf: settingsFile, encoding: .utf8)) != settings

    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = .current
    let today = cal.startOfDay(for: o.date)
    let days = (-1...42).map { Day(cal.date(byAdding: .day, value: $0, to: today)!) }
    var made = 0
    for day in days {
        let url = dir.appendingPathComponent(day.stamp + ".png")
        if !redrawAll && fm.fileExists(atPath: url.path) { continue }
        let image = renderImage(size: Device.iphone.defaultSize, scale: Device.iphone.defaultScale, day: day,
                                palette: .of(theme), weekStartsMonday: o.weekStartsMonday, device: .iphone)
        guard tryWritePNG(image, to: url) else {
            print("daymark: cannot write to iCloud Drive/Daymark, skipping the iPhone images")
            return
        }
        made += 1
    }
    try? settings.write(to: settingsFile, atomically: true, encoding: .utf8)

    let keep = Set(days.map { $0.stamp + ".png" })
    for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where name.hasSuffix(".png") && !keep.contains(name) {
        try? fm.removeItem(at: dir.appendingPathComponent(name))
    }
    if made > 0 { print("daymark: \(made) iPhone lock screens → iCloud Drive/Daymark") }
}

/// Puts back the wallpapers the screens had before Daymark.
func restoreScreens() {
    let previous = loadPrevious()
    for screen in screensOrFail() {
        guard let path = previous[screen.localizedName], FileManager.default.fileExists(atPath: path) else {
            print("daymark: no earlier wallpaper saved for \(screen.localizedName)")
            continue
        }
        setWallpaper(URL(fileURLWithPath: path), on: screen)
        print("daymark: \(screen.localizedName) → \(path)")
    }
}

// MARK: - Terminal welcome

let author = "KtLN2k"
let authorURL = "https://github.com/KtLN2k"

/// Seven-row block digits for the month number, drawn with three-column strokes.
let blockDigits: [Character: [String]] = [
    "0": [" ██████ ", "███  ███", "███  ███", "███  ███", "███  ███", "███  ███", " ██████ "],
    "1": ["  ████", "██████", "   ███", "   ███", "   ███", "   ███", "   ███"],
    "2": [" ██████ ", "███  ███", "     ███", "  █████ ", " ███    ", "███     ", "████████"],
    "3": ["███████ ", "     ███", "     ███", " ██████ ", "     ███", "     ███", "███████ "],
    "4": ["███  ███", "███  ███", "███  ███", "████████", "     ███", "     ███", "     ███"],
    "5": ["████████", "███     ", "███████ ", "     ███", "     ███", "███  ███", " ██████ "],
    "6": [" ██████ ", "███     ", "███████ ", "███  ███", "███  ███", "███  ███", " ██████ "],
    "7": ["████████", "     ███", "    ███ ", "   ███  ", "  ███   ", "  ███   ", "  ███   "],
    "8": [" ██████ ", "███  ███", "███  ███", " ██████ ", "███  ███", "███  ███", " ██████ "],
    "9": [" ██████ ", "███  ███", "███  ███", " ███████", "     ███", "     ███", " ██████ "],
]

/// What the installer prints when it is done: this month's calendar with today marked in red,
/// the month's number in big block letters beside it, and who made Daymark.
func printWelcome(_ o: Options) {
    let env = ProcessInfo.processInfo.environment
    let color = isatty(STDOUT_FILENO) != 0 && env["NO_COLOR"] == nil && env["TERM"] != "dumb"
    let trueColor = ["truecolor", "24bit"].contains(env["COLORTERM"] ?? "")
    func style(_ code: String, _ text: String) -> String { color ? "\u{1B}[\(code)m\(text)\u{1B}[0m" : text }
    func bold(_ t: String) -> String { style("1", t) }
    func dim(_ t: String) -> String { style("2", t) }
    func red(_ t: String) -> String { style(trueColor ? "1;38;2;216;67;47" : "1;38;5;167", t) }
    func link(_ url: String) -> String {  // clickable where the terminal supports it
        color ? "\u{1B}]8;;\(url)\u{1B}\\\(url)\u{1B}]8;;\u{1B}\\" : url
    }

    let day = Day(o.date)
    let firstWeekday = o.weekStartsMonday ? 2 : 1
    let firstColumn = (day.weekdayOfFirst - firstWeekday + 7) % 7

    // Left: the month. Each line is kept with its visible width, for padding.
    var left: [(text: String, width: Int)] = []
    let month = monthNames[day.month - 1]
    left.append((bold(month) + "  " + dim(String(day.year)), month.count + 2 + 4))
    left.append(("", 0))
    let headers = (0..<7).map { c -> String in
        let name = String(weekdayNames[(firstWeekday - 1 + c) % 7].prefix(2))
        return " \(name) "
    }
    left.append((dim(headers.joined()), 28))
    var week = String(repeating: "    ", count: firstColumn)
    var column = firstColumn
    for d in 1...day.daysInMonth {
        let number = d < 10 ? " \(d)" : "\(d)"
        let weekday = (firstWeekday - 1 + column) % 7 + 1
        if d == day.day {
            week += red("(\(number))")
        } else if weekday == 1 || weekday == 7 {
            week += dim(" \(number) ")
        } else {
            week += " \(number) "
        }
        column += 1
        if column == 7 || d == day.daysInMonth {
            left.append((week, column * 4))
            week = ""
            column = 0
        }
    }

    // Right: the month's number, its bottom lined up with the last week.
    let glyphs = String(day.month).map { blockDigits[$0]! }
    let big = (0..<7).map { row in glyphs.map { $0[row] }.joined(separator: "  ") }
    let bigStart = max(0, left.count - big.count)

    print()
    for (i, line) in left.enumerated() {
        let hasBig = i >= bigStart && i - bigStart < big.count
        let padding = hasBig ? String(repeating: " ", count: max(0, 34 - line.width)) : ""
        print("  " + line.text + padding + (hasBig ? bold(big[i - bigStart]) : ""))
    }
    print()

    let theme = ["light": "Light theme", "dark": "Dark theme", "auto": "Follows light and dark mode"][o.theme.rawValue]!
    var settings = [theme, o.weekStartsMonday ? "weeks start on Monday" : "weeks start on Sunday"]
    let iCloud = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs").path
    if o.iphone && FileManager.default.fileExists(atPath: iCloud) {
        settings.append("iPhone lock screens in iCloud Drive › Daymark")
    }
    print("  " + red("●") + " " + bold("Daymark is installed.") + " Your wallpaper now redraws itself every day.")
    print("    " + dim(settings.joined(separator: " · ")))
    print()
    print("  Made by " + bold(author) + "  " + dim("→") + "  " + link(authorURL))
    print()
    print("  " + dim("Uninstall:  bash ~/Library/Application\\ Support/Daymark/uninstall.sh"))
    print()
}

// MARK: - Main

let options = parseOptions()
switch options.command {
case "apply":
    applyToScreens(options)
case "restore":
    restoreScreens()
case "render":
    guard let out = options.out else { fail("render needs --out file.png") }
    let image = renderImage(size: options.size ?? options.device.defaultSize,
                            scale: options.scale ?? options.device.defaultScale, day: Day(options.date),
                            palette: .of(options.theme), weekStartsMonday: options.weekStartsMonday,
                            device: options.device)
    writePNG(image, to: URL(fileURLWithPath: out))
    print(out)
case "welcome":
    printWelcome(options)
case "help":
    print(usage)
default:
    fail("unknown command \(options.command)\n\(usage)")
}

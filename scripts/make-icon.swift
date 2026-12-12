import AppKit
import CoreText

// Draws macRF's app icon: a lowercase "mac" wordmark with an antenna rising
// from the first stem of the "m", in the app's accent colour.
//
// The whole mark (wordmark plus the widest signal arc) is measured first, then
// scaled and centred as one group. That keeps the icon balanced at every size
// instead of leaving the word low and the antenna floating above it.
//
// Usage: swift make-icon.swift <output.png> [size]

let arguments = CommandLine.arguments
let outputPath = arguments.count > 1 ? arguments[1] : "/tmp/icon1024.png"
let size = arguments.count > 2 ? CGFloat(Double(arguments[2]) ?? 1024) : 1024

// Everything below is drawn in a fixed 1024 x 1024 design space, then the
// context is scaled once to the requested pixel size.
let design: CGFloat = 1024

let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
guard let context = NSGraphicsContext.current?.cgContext else { exit(1) }
context.setShouldAntialias(true)
context.scaleBy(x: size / design, y: size / design)

// MARK: - Plate

// macOS app icons keep roughly a 10% transparent margin so they line up in the
// Dock next to system apps.
let plate = NSRect(x: 40, y: 40, width: 944, height: 944)
let platePath = NSBezierPath(roundedRect: plate, xRadius: 210, yRadius: 210)

// Near-black plate with a slight vertical lift, so the icon reads on both a
// light and a dark Dock without a hard edge.
let bottom = NSColor(calibratedRed: 0.043, green: 0.059, blue: 0.071, alpha: 1)
let top = NSColor(calibratedRed: 0.098, green: 0.125, blue: 0.145, alpha: 1)
NSGradient(starting: bottom, ending: top)?.draw(in: platePath, angle: 90)

let accent = NSColor(calibratedRed: 0.310, green: 0.890, blue: 0.760, alpha: 1)
let text = NSColor(calibratedRed: 0.918, green: 0.949, blue: 0.941, alpha: 1)

// MARK: - Type metrics

// The wordmark is drawn on a baseline at y = 0 in local space. The group is
// moved into place at the end, so these numbers stay readable.
let font = NSFont.systemFont(ofSize: 360, weight: .medium)
let attributes: [NSAttributedString.Key: Any] = [
    .font: font,
    .foregroundColor: text,
    .kern: -6
]
let word = NSAttributedString(string: "mac", attributes: attributes)
let wordLine = CTLineCreateWithAttributedString(word)
// Glyph path bounds ignore the font's side bearings, so the antenna can sit
// exactly on the ink of the first stem instead of on an invisible box edge.
let ink = CTLineGetBoundsWithOptions(wordLine, .useGlyphPathBounds)

// MARK: - Antenna geometry (local space)

// Three arcs of increasing radius read as a carrier leaving the mast. The
// widest one is part of the measured group, so it never clips the plate.
let arcRadii: [CGFloat] = [72, 144, 216]
let arcWidths: [CGFloat] = [22, 19, 16]
let arcAlphas: [CGFloat] = [1.0, 0.80, 0.55]
let widestArc = arcRadii.max() ?? 0

let mastX = ink.minX + 24
// Stop at the top of the letter, with a tiny overlap, so the mast grows out of
// the "m" instead of cutting a turquoise slot through the white stem.
let mastBottom = ink.maxY - 6
let mastTop = mastBottom + 252

// The arcs sweep up and to the right of the mast, so the widest point of the
// group is whichever of the wordmark's right edge and the outer arc is larger.
let markMaxX = max(ink.maxX, mastX + widestArc + 14)
let markMinX = min(ink.minX, mastX - 14)
let groupBox = CGRect(
    x: markMinX,
    y: ink.minY - 14,
    width: markMaxX - markMinX,
    height: (mastTop + widestArc + 14) - (ink.minY - 14)
)

// Fit the group inside the plate with a generous margin, then centre it.
let safe = plate.insetBy(dx: 118, dy: 118)
let fit = min(safe.width / groupBox.width, safe.height / groupBox.height)

context.saveGState()
context.translateBy(x: plate.midX, y: plate.midY)
context.scaleBy(x: fit, y: fit)
context.translateBy(x: -groupBox.midX, y: -groupBox.midY)

// MARK: - Mark

context.setStrokeColor(accent.cgColor)
context.setLineCap(.round)

context.setLineWidth(22)
context.move(to: CGPoint(x: mastX, y: mastBottom))
context.addLine(to: CGPoint(x: mastX, y: mastTop))
context.strokePath()

for (index, radius) in arcRadii.enumerated() {
    context.setLineWidth(arcWidths[index])
    context.setAlpha(arcAlphas[index])
    // 0.16 rad to 1.14 rad: a little past vertical on both ends, opening
    // upward and to the right of the mast.
    context.addArc(
        center: CGPoint(x: mastX, y: mastTop),
        radius: radius,
        startAngle: 0.18,
        endAngle: 1.12,
        clockwise: false
    )
    context.strokePath()
}
context.setAlpha(1.0)

context.saveGState()
word.draw(at: NSPoint(x: 0, y: 0))
context.restoreGState()

context.restoreGState()

// MARK: - Rim

// A thin inner rim, drawn after the mark, keeps the plate edge crisp.
NSColor(calibratedRed: 0.16, green: 0.21, blue: 0.24, alpha: 1).setStroke()
platePath.lineWidth = 3
platePath.stroke()

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: outputPath))
print("wrote \(outputPath) at \(Int(size))×\(Int(size))")

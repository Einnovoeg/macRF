import SwiftUI
import Foundation
import SDRKit
import CoreGraphics

struct SpectrumView: View {
    @EnvironmentObject private var model: AppModel
    @State private var dragFrequency: Double?

    var body: some View {
        VStack(spacing: 12) {
            Panel("Spectrum", subtitle: "drag to tune · \(Format.bandwidth(model.spectrumSpan)) span") {
                SpectrumCanvas(bins: model.spectrum,
                               centerFrequency: model.tuning.frequency,
                               span: model.spectrumSpan,
                               passband: model.tuning.bandwidth,
                               dragFrequency: $dragFrequency,
                               onCommit: { hz in model.tune(hz) })
                    .frame(height: 270)
            }

            Panel("Waterfall", subtitle: "last \(model.waterfallRows.count) sweeps") {
                WaterfallView(rows: model.waterfallRows)
                    .frame(height: 220)
            }

            HStack(spacing: 12) {
                Panel("Receiver") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 16) {
                            StatPill(label: "Mode", value: model.tuning.mode.displayName, tint: Palette.accent)
                            StatPill(label: "Bandwidth", value: Format.bandwidth(model.tuning.bandwidth))
                            StatPill(label: "Level", value: String(format: "%.0f dBFS", model.signalDBFS))
                            if model.tuning.mode == .wfm {
                                StatPill(label: "Pilot",
                                         value: model.pilotLocked ? "locked" : "searching",
                                         tint: model.pilotLocked ? Palette.accent : Palette.amber)
                            }
                        }
                        HStack(spacing: 12) {
                            LabeledSlider(title: "Gain",
                                          value: Binding(
                                            get: { model.tuning.gain },
                                            set: { model.setGain($0) }
                                          ),
                                          range: model.capabilities.gainRangeDB,
                                          format: { String(format: "%.0f dB", $0) })
                            LabeledSlider(title: "Squelch",
                                          value: Binding(
                                            get: { Double(model.tuning.squelch) },
                                            set: {
                                                model.tuning.squelch = Float($0)
                                                model.updateEngineConfiguration()
                                            }
                                          ),
                                          range: -120 ... -20,
                                          format: { String(format: "%.0f dBFS", $0) })
                        }
                    }
                }
                Panel("Bands in view") {
                    BandOverlayList(center: model.tuning.frequency, span: model.spectrumSpan)
                }
                .frame(width: 300)
            }
            .frame(maxHeight: 190)
        }
        .padding(16)
    }
}

// MARK: - Spectrum canvas

struct SpectrumCanvas: View {
    var bins: [Float]
    var centerFrequency: Double
    var span: Double
    var passband: Double
    @Binding var dragFrequency: Double?
    var onCommit: (Double) -> Void

    private let minDB: Float = -125
    private let maxDB: Float = -15

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                drawGrid(context: context, size: size)
                guard bins.count > 1 else {
                    drawPlaceholder(context: context, size: size)
                    return
                }
                drawTrace(context: context, size: size)
                drawPassband(context: context, size: size)
                drawLabels(context: context, size: size)
                drawCursor(context: context, size: size)
            }
            .background(Palette.background.opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        // `location.x` is a CGFloat, so convert before mixing it
                        // with the Double frequencies.
                        let fraction = Double(min(max(value.location.x / max(geometry.size.width, 1), 0), 1))
                        dragFrequency = centerFrequency + (fraction - 0.5) * span
                    }
                    .onEnded { value in
                        let fraction = Double(min(max(value.location.x / max(geometry.size.width, 1), 0), 1))
                        let hz = centerFrequency + (fraction - 0.5) * span
                        onCommit(hz)
                        dragFrequency = nil
                    }
            )
        }
    }

    private func x(for index: Int, count: Int, width: CGFloat) -> CGFloat {
        CGFloat(index) / CGFloat(max(count - 1, 1)) * width
    }

    private func y(for db: Float, height: CGFloat) -> CGFloat {
        let clamped = min(max(db, minDB), maxDB)
        let fraction = CGFloat((clamped - minDB) / (maxDB - minDB))
        return height - fraction * height
    }

    private func drawGrid(context: GraphicsContext, size: CGSize) {
        var grid = Path()
        for i in 0...10 {
            let px = size.width * CGFloat(i) / 10
            grid.move(to: CGPoint(x: px, y: 0))
            grid.addLine(to: CGPoint(x: px, y: size.height))
        }
        for i in 0...6 {
            let py = size.height * CGFloat(i) / 6
            grid.move(to: CGPoint(x: 0, y: py))
            grid.addLine(to: CGPoint(x: size.width, y: py))
        }
        context.stroke(grid, with: .color(Palette.stroke.opacity(0.55)), lineWidth: 0.5)
    }

    private func drawPlaceholder(context: GraphicsContext, size: CGSize) {
        let text = Text("Start the receiver to see live spectrum")
            .font(.system(size: 11, design: .monospaced))
            .foregroundColor(Palette.muted)
        context.draw(text, at: CGPoint(x: size.width / 2, y: size.height / 2))
    }

    private func drawTrace(context: GraphicsContext, size: CGSize) {
        var path = Path()
        for (index, db) in bins.enumerated() {
            let px = x(for: index, count: bins.count, width: size.width)
            let py = y(for: db, height: size.height)
            if index == 0 {
                path.move(to: CGPoint(x: px, y: py))
            } else {
                path.addLine(to: CGPoint(x: px, y: py))
            }
        }

        var fill = path
        fill.addLine(to: CGPoint(x: size.width, y: size.height))
        fill.addLine(to: CGPoint(x: 0, y: size.height))
        fill.closeSubpath()
        context.fill(fill, with: .linearGradient(
            Gradient(colors: [Palette.accent.opacity(0.32), Palette.accent.opacity(0.02)]),
            startPoint: CGPoint(x: 0, y: 0),
            endPoint: CGPoint(x: 0, y: size.height)
        ))
        context.stroke(path, with: .color(Palette.accent), lineWidth: 1.2)

        // Peak marker
        if let peak = bins.max(), let index = bins.firstIndex(of: peak) {
            let px = x(for: index, count: bins.count, width: size.width)
            let py = y(for: peak, height: size.height)
            context.fill(Path(ellipseIn: CGRect(x: px - 2.5, y: py - 2.5, width: 5, height: 5)),
                         with: .color(Palette.amber))
        }
    }

    private func drawPassband(context: GraphicsContext, size: CGSize) {
        let fraction = min(passband / max(span, 1), 1)
        let width = size.width * CGFloat(fraction)
        let rect = CGRect(x: (size.width - width) / 2, y: 0, width: width, height: size.height)
        context.stroke(Path(rect), with: .color(Palette.amber.opacity(0.35)),
                       style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
    }

    private func drawLabels(context: GraphicsContext, size: CGSize) {
        let steps = 5
        for i in 0...steps {
            let fraction = Double(i) / Double(steps)
            let hz = centerFrequency + (fraction - 0.5) * span
            let px = size.width * CGFloat(fraction)
            let text = Text(Format.frequencyCompact(hz))
                .font(.system(size: 8, design: .monospaced))
                .foregroundColor(Palette.muted.opacity(0.8))
            context.draw(text, at: CGPoint(x: px, y: size.height - 8), anchor: .center)
        }
        for i in 0...3 {
            let db = maxDB - Float(i) * (maxDB - minDB) / 3
            let py = y(for: db, height: size.height)
            let text = Text("\(Int(db))")
                .font(.system(size: 8, design: .monospaced))
                .foregroundColor(Palette.muted.opacity(0.55))
            context.draw(text, at: CGPoint(x: 14, y: py), anchor: .leading)
        }
    }

    private func drawCursor(context: GraphicsContext, size: CGSize) {
        guard let target = dragFrequency else { return }
        let fraction = (target - centerFrequency) / span + 0.5
        let px = size.width * CGFloat(fraction)
        var line = Path()
        line.move(to: CGPoint(x: px, y: 0))
        line.addLine(to: CGPoint(x: px, y: size.height))
        context.stroke(line, with: .color(Palette.text.opacity(0.6)), lineWidth: 1)
        let labelX = min(max(px, 52), max(size.width - 52, 52))
        let box = CGRect(x: labelX - 50, y: 3, width: 100, height: 14)
        context.fill(Path(roundedRect: box, cornerRadius: 3),
                     with: .color(Palette.text.opacity(0.9)))
        let label = Text(Format.frequency(target))
            .font(.system(size: 9, weight: .medium, design: .monospaced))
            .foregroundColor(Palette.background)
        context.draw(label, at: CGPoint(x: labelX, y: 10), anchor: .center)
    }
}

// MARK: - Waterfall

struct WaterfallView: View {
    var rows: [[Float]]

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                if let image = WaterfallRenderer.image(rows: rows,
                                                        width: 512,
                                                        height: 160) {
                    context.draw(Image(decorative: image, scale: 1),
                                 in: CGRect(origin: .zero, size: size))
                } else {
                    let text = Text("Waterfall appears when the receiver runs")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(Palette.muted)
                    context.draw(text, at: CGPoint(x: size.width / 2, y: size.height / 2))
                }

                // Frequency scale
                for i in 0...5 {
                    let x = size.width * CGFloat(i) / 5
                    var tick = Path()
                    tick.move(to: CGPoint(x: x, y: 0))
                    tick.addLine(to: CGPoint(x: x, y: 6))
                    context.stroke(tick, with: .color(Palette.text.opacity(0.25)), lineWidth: 1)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .background(Palette.background.opacity(0.7))
        }
    }
}

enum WaterfallRenderer {
    private static let stops: [(Float, Float, Float, Float)] = [
        (0.00, 4, 6, 14),
        (0.20, 22, 10, 52),
        (0.40, 78, 18, 92),
        (0.60, 170, 42, 86),
        (0.78, 236, 108, 58),
        (0.90, 252, 176, 62),
        (1.00, 255, 244, 214)
    ]

    static func color(_ value: Float) -> (UInt8, UInt8, UInt8) {
        let v = min(max(value, 0), 1)
        var lower = stops[0]
        var upper = stops[stops.count - 1]
        for index in 0..<(stops.count - 1) where v >= stops[index].0 && v <= stops[index + 1].0 {
            lower = stops[index]
            upper = stops[index + 1]
            break
        }
        let span = max(upper.0 - lower.0, 0.0001)
        let t = (v - lower.0) / span
        let r = lower.1 + (upper.1 - lower.1) * t
        let g = lower.2 + (upper.2 - lower.2) * t
        let b = lower.3 + (upper.3 - lower.3) * t
        return (UInt8(r), UInt8(g), UInt8(b))
    }

    static func image(rows: [[Float]], width: Int, height: Int) -> CGImage? {
        guard !rows.isEmpty else { return nil }
        let w = width
        let h = height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        for (rowIndex, row) in rows.enumerated() where rowIndex < h {
            let y = h - 1 - rowIndex
            guard !row.isEmpty else { continue }
            for x in 0..<w {
                let value = row[min(x, row.count - 1)]
                let (r, g, b) = color(value)
                let offset = (y * w + x) * 4
                pixels[offset] = r
                pixels[offset + 1] = g
                pixels[offset + 2] = b
                pixels[offset + 3] = 255
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: w,
                       height: h,
                       bitsPerComponent: 8,
                       bitsPerPixel: 32,
                       bytesPerRow: w * 4,
                       space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider,
                       decode: nil,
                       shouldInterpolate: false,
                       intent: .defaultIntent)
    }
}

// MARK: - Small controls

struct LabeledSlider: View {
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title.uppercased())
                    .font(.system(size: 8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                Spacer()
                Text(format(value))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.text)
            }
            Slider(value: $value, in: range)
                .controlSize(.mini)
        }
    }
}

struct BandOverlayList: View {
    var center: Double
    var span: Double

    private var visible: [BandAllocation] {
        ChannelLibrary.allocations(overlapping: FrequencyRange(center - span / 2, center + span / 2))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if visible.isEmpty {
                Text("No catalogued band in this span.")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            } else {
                ForEach(visible) { band in
                    HStack(spacing: 8) {
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(Palette.blue.opacity(0.6))
                                .frame(width: 3, height: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(band.name)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Palette.text)
                                Text(band.service)
                                    .font(.system(size: 8, design: .monospaced))
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                        Spacer()
                        Text(band.range.display)
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                    }
                }
            }
        }
    }
}

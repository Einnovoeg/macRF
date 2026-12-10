import SwiftUI

enum Palette {
    static let background = Color(red: 0.035, green: 0.047, blue: 0.060)
    static let panel = Color(red: 0.062, green: 0.082, blue: 0.102)
    static let panelRaised = Color(red: 0.086, green: 0.110, blue: 0.135)
    static let stroke = Color(red: 0.129, green: 0.165, blue: 0.196)
    static let text = Color(red: 0.905, green: 0.933, blue: 0.960)
    static let muted = Color(red: 0.545, green: 0.612, blue: 0.671)
    static let accent = Color(red: 0.310, green: 0.890, blue: 0.760)
    static let accentDim = Color(red: 0.180, green: 0.520, blue: 0.455)
    static let amber = Color(red: 1.000, green: 0.706, blue: 0.330)
    static let magenta = Color(red: 1.000, green: 0.420, blue: 0.600)
    static let blue = Color(red: 0.380, green: 0.680, blue: 1.000)
    static let danger = Color(red: 1.000, green: 0.360, blue: 0.360)
}

enum Format {
    static func frequency(_ hz: Double) -> String {
        if hz >= 1e9 { return String(format: "%.5f GHz", hz / 1e9) }
        if hz >= 1e6 { return String(format: "%.4f MHz", hz / 1e6) }
        if hz >= 1e3 { return String(format: "%.2f kHz", hz / 1e3) }
        return String(format: "%.0f Hz", hz)
    }

    static func frequencyCompact(_ hz: Double) -> String {
        if hz >= 1e9 { return String(format: "%.6g GHz", hz / 1e9) }
        if hz >= 1e6 { return String(format: "%.6g MHz", hz / 1e6) }
        if hz >= 1e3 { return String(format: "%.4g kHz", hz / 1e3) }
        return String(format: "%.0f Hz", hz)
    }

    static func bandwidth(_ hz: Double) -> String {
        if hz >= 1e6 { return String(format: "%.3g MHz", hz / 1e6) }
        return String(format: "%.0f kHz", hz / 1e3)
    }

    static func db(_ value: Float) -> String {
        String(format: "%.0f dB", value)
    }

    static func relativeTime(_ date: Date) -> String {
        let delta = Date().timeIntervalSince(date)
        if delta < 1 { return "now" }
        if delta < 60 { return String(format: "%.0fs", delta) }
        if delta < 3600 { return String(format: "%.0fm", delta / 60) }
        return String(format: "%.1fh", delta / 3600)
    }
}

struct Panel<Content: View>: View {
    var title: String?
    var subtitle: String?
    var accessory: AnyView?
    var content: Content

    init(_ title: String? = nil,
         subtitle: String? = nil,
         accessory: AnyView? = nil,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.accessory = accessory
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(alignment: .firstTextBaseline) {
                    Text(title.uppercased())
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(Palette.muted)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Palette.muted.opacity(0.7))
                    }
                    Spacer()
                    if let accessory { accessory }
                }
            }
            content
        }
        .padding(14)
        .background(Palette.panel)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Palette.stroke, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

struct StatPill: View {
    var label: String
    var value: String
    var tint: Color = Palette.text
    var mono: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(Palette.muted)
            Text(value)
                .font(mono ? .system(size: 14, weight: .medium, design: .monospaced)
                           : .system(size: 13))
                .foregroundStyle(tint)
                .lineLimit(1)
        }
    }
}

struct SignalBars: View {
    var dBFS: Float
    var segments: Int = 14

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<segments, id: \.self) { index in
                let threshold = -100 + Float(index) * (100.0 / Float(segments))
                RoundedRectangle(cornerRadius: 1)
                    .fill(dBFS > threshold ? barColor(index) : Palette.stroke)
                    .frame(width: 4, height: 12)
            }
        }
    }

    private func barColor(_ index: Int) -> Color {
        let fraction = Double(index) / Double(segments)
        if fraction > 0.85 { return Palette.danger }
        if fraction > 0.65 { return Palette.amber }
        return Palette.accent
    }
}

struct CapabilityChip: View {
    var title: String
    var available: Bool
    var reason: String?

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(available ? Palette.accent : Palette.muted.opacity(0.35))
                .frame(width: 5, height: 5)
            Text(title)
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(available ? Palette.text.opacity(0.85) : Palette.muted.opacity(0.6))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Palette.panelRaised)
        .clipShape(Capsule())
        .help(reason ?? (available ? "Supported by this radio" : "Not supported by this radio"))
    }
}

import SwiftUI

/// A searchable list of every section and the handful of actions that are
/// otherwise buried in a menu. No index to build and no network: the entries
/// are generated from the app's own model.
struct FindView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var focused: Bool

    private struct Item: Identifiable {
        let id: String
        let title: String
        let detail: String
        let symbol: String
        let run: () -> Void
    }

    private var items: [Item] {
        var list: [Item] = AppSection.allCases.map { section in
            Item(id: "section.\(section.rawValue)",
                 title: section.title,
                 detail: section.findDetail,
                 symbol: section.symbol) {
                model.select(section)
            }
        }
        // One entry per attached radio, so the active receiver can be chosen
        // from the same palette as everything else.
        list += model.devices.map { device in
            Item(id: "radio.\(device.id)",
                 title: "Use \(device.displayName)",
                 detail: "\(device.driver) · \(device.serial.map { "SN \($0)" } ?? device.product) · \(device.capabilities.summary)",
                 symbol: "antenna.radiowaves.left.and.right") {
                model.selectDevice(device.id)
            }
        }
        list += [
            Item(id: "action.adsb", title: "Tune ADS-B (1090 MHz)",
                 detail: "Aircraft transponders, 2.4 MHz sample rate", symbol: "airplane") {
                model.select(.aircraft)
            },
            Item(id: "action.wifi", title: "Survey Wi-Fi (2.4/5/6 GHz)",
                 detail: "Passive CoreWLAN access-point scan with channel occupancy and SDR coverage", symbol: "wifi") {
                model.select(.wifi)
                model.wifi.scan()
            },
            Item(id: "action.ism", title: "Decode ISM devices (rtl_433)",
                 detail: "433.92 MHz weather stations, remotes and TPMS through rtl_433", symbol: "sensor.tag.radiowaves.forward") {
                model.select(.ism)
                model.runISM(band: .m433)
            },
            Item(id: "action.fm", title: "Tune FM broadcast (98 MHz)",
                 detail: "Wideband FM stereo with RDS", symbol: "radio") {
                model.select(.spectrum)
                model.tuneBand(frequency: 98_000_000, mode: .wfm,
                               bandwidth: 200_000, decoders: [.rds])
            },
            Item(id: "action.rds", title: "Decode RDS station data",
                 detail: "Station name, RadioText, programme type, alternative frequencies and clock", symbol: "text.bubble") {
                model.select(.spectrum)
                model.tuneBand(frequency: 98_000_000, mode: .wfm,
                               bandwidth: 200_000, decoders: [.rds])
            },
            Item(id: "action.eas", title: "Decode EAS / SAME alerts",
                 detail: "NOAA Weather Radio headers with event, county and callsign codes", symbol: "exclamationmark.triangle") {
                model.select(.spectrum)
                model.tuneBand(frequency: 162_550_000, mode: .nfm,
                               bandwidth: 12_500, decoders: [.eas])
            },
            Item(id: "action.bursts", title: "Analyse RF remote bursts",
                 detail: "Sub-GHz OOK/FSK capture with EV1527 and PT2262 fixed-code decoding", symbol: "dot.radiowaves.left.and.right") {
                model.select(.studio)
            },
            Item(id: "action.scan", title: "Scan the FM broadcast band",
                 detail: "Step 88.1–107.9 MHz and log every signal heard", symbol: "dot.radiowaves.left.and.right") {
                model.select(.scanner)
                model.loadScanList(.fmBroadcast())
                if model.isRunning, !model.scanning { model.toggleScan() }
            },
            Item(id: "action.squelch", title: "Auto squelch",
                 detail: "Measure the noise floor and set the scanner threshold", symbol: "slider.horizontal.3") {
                model.select(.scanner)
                model.calibrateSquelch()
            },
            Item(id: "action.start", title: "Start receiver",
                 detail: "Open the selected radio if it is stopped", symbol: "play.fill") {
                if !model.isRunning { model.start() }
            },
            Item(id: "action.stop", title: "Stop receiver",
                 detail: "Close the radio stream", symbol: "stop.fill") {
                model.stop()
            },
            Item(id: "action.clear", title: "Clear signal log",
                 detail: "Remove every logged listening-post hit", symbol: "trash") {
                model.clearSignalLog()
            }
        ]
        return list
    }

    private var results: [Item] {
        let needle = Self.normalized(query)
        guard !needle.isEmpty else { return items }
        return items.filter {
            Self.normalized($0.title).contains(needle) || Self.normalized($0.detail).contains(needle)
        }
    }

    /// "adsb" must find "ADS-B" and "rtl433" must find "rtl_433": match on
    /// letters and digits only, not on punctuation.
    private static func normalized(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Palette.muted)
                TextField("Find a feature, band or setting", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($focused)
                    .onSubmit { if let first = results.first { run(first) } }
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider().overlay(Palette.stroke)

            if results.isEmpty {
                ContentUnavailableView("Nothing matches",
                                       systemImage: "magnifyingglass",
                                       description: Text("Try aircraft, scan, rtl_433 or waterfall."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(results) { item in
                            Button { run(item) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: item.symbol)
                                        .font(.system(size: 12))
                                        .frame(width: 22)
                                        .foregroundStyle(Palette.accent)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(Palette.text)
                                        Text(item.detail)
                                            .font(.system(size: 10))
                                            .foregroundStyle(Palette.muted)
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.turn.down.left")
                                        .font(.system(size: 9))
                                        .foregroundStyle(Palette.muted.opacity(0.6))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider().overlay(Palette.stroke.opacity(0.4))
                        }
                    }
                }
                .frame(maxHeight: 360)
            }

            Text("\(results.count) of \(items.count) features · ⌘K opens this list anywhere")
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Palette.muted)
                .padding(10)
        }
        .frame(width: 540)
        .background(Palette.panel)
        .onAppear { focused = true }
    }

    private func run(_ item: Item) {
        item.run()
        dismiss()
    }
}
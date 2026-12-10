import SwiftUI
import SDRKit

/// RFID and NFC are observation targets, not a card reader. The screen shows
/// which families a selected radio can actually reach and makes the near-field
/// limitation explicit instead of offering a tune button that cannot work.
struct RFIDView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header

                Panel("How this view works") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("macRF tunes and records the RF around an RFID/NFC band. It does not energize a reader field, emulate a card, or decode tag memory.")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Palette.text.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("LF and HF tags use the magnetic near field: use a loop or probe and a radio that covers the frequency. UHF and microwave tags radiate, so a normal antenna can observe reader/tag bursts. A dedicated reader or Proxmark is still required for protocol decoding.")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                ForEach(RFIDCatalog.all) { family in
                    familyPanel(family)
                }

                Text("No RFID/NFC tag decoder is bundled. Tuning is receive-only and never transmits a reader field. Check local rules before observing or recording third-party tags.")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("RFID / NFC OBSERVATION")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(Palette.muted)
                Text("LF, HF/NFC, UHF and microwave RFID families, with the coupling each one needs.")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            }
            Spacer()
            if let device = model.selectedDevice {
                Text(device.displayName)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            } else {
                Text("No radio selected")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.amber)
            }
        }
    }

    private func familyPanel(_ family: RFIDFamily) -> some View {
        Panel(family.name, subtitle: "\(family.frequencyLabel) · \(family.region.displayName)") {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        couplingBadge(family.coupling)
                        Text("\(Format.bandwidth(family.bandwidth)) observation span")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                    }
                    Text(family.examples)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Palette.text.opacity(0.85))
                    Text(family.notes)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                if model.canTuneRFID(family) {
                    Button("Tune SDR") { model.tuneRFID(family) }
                        .controlSize(.small)
                        .help("Tune the selected radio to this RFID/NFC observation band")
                } else {
                    Image(systemName: "antenna.radiowaves.left.and.right.slash")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.muted.opacity(0.5))
                        .help(model.selectedDevice == nil
                              ? "Select an SDR first"
                              : "The selected radio cannot tune this band")
                }
            }
        }
    }

    private func couplingBadge(_ coupling: RFIDCoupling) -> some View {
        Text(coupling.title)
            .font(.system(size: 8, weight: .medium, design: .monospaced))
            .foregroundStyle(coupling == .nearField ? Palette.amber : Palette.accent)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Palette.panelRaised)
            .clipShape(Capsule())
            .help(coupling.explanation)
    }
}

import SwiftUI
import SDRKit

/// RFID and NFC are two things on one screen: a reader you attach, which does
/// the card work, and the SDR, which observes the field. The card panel uses the
/// shared transport layer, so a USB reader, a Proxmark3, a Chameleon Ultra and a
/// Flipper Zero all behave the same way and say what each one can do.
struct RFIDView: View {
    @EnvironmentObject private var model: AppModel
    @State private var rawCommand = "FF CA 00 00 00"
    @State private var saveLabel = ""

    var body: some View {
        ScrollView {
            panelContent.padding(16)
        }
        .onAppear { model.refreshNearFieldReaders() }
    }

    /// The panel itself. Kept off the scroll view so a snapshot can render it
    /// without a window, which is how the layout is checked.
    var panelContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            readerPanel
            tagPanel
            libraryPanel
            observationNote

            ForEach(RFIDCatalog.all) { family in
                familyPanel(family)
            }

            Text("Tuning is receive-only and never transmits a reader field. Readers are used only on tags you own or are allowed to read. Check local rules before recording third-party tags.")
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("RFID / NFC")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(Palette.muted)
                Text("Read a tag with an attached reader; observe the field with the SDR.")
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
                    .help("The reader panel works without a radio; tuning a band needs one")
            }
        }
    }

    // MARK: Readers

    private var readerPanel: some View {
        Panel("Near-field readers", subtitle: "One transport layer: PC/SC, Proxmark3, Chameleon Ultra, Flipper Zero") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button("Find readers") { model.refreshNearFieldReaders() }
                        .controlSize(.small)
                        .help("Look again for a USB smart-card reader, a Proxmark3 client, a Chameleon Ultra or a Flipper Zero")
                    if model.nearFieldBusy {
                        ProgressView().controlSize(.small)
                    }
                    Text(model.nearFieldStatus)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if model.nearFieldReaders.isEmpty {
                    Text("No reader found. Plug one in and press Find readers.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                }

                ForEach(model.nearFieldReaders) { reader in
                    readerRow(reader)
                    if reader.id != model.nearFieldReaders.last?.id {
                        Divider().overlay(Palette.stroke)
                    }
                }

                if let reader = model.nearFieldReaders.first {
                    rawMonitor(reader)
                }
            }
        }
    }

    private func readerRow(_ reader: NearFieldReader) -> some View {
        let capability = model.nearFieldCapability(for: reader)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(reader.name)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(Palette.text)
                        // The chip only says something when the name does not
                        // already carry the family ("ACS ACR122U …").
                        if reader.name.range(of: reader.kind.title, options: .caseInsensitive) == nil {
                            Text(reader.kind.title)
                                .font(.system(size: 8, weight: .medium, design: .monospaced))
                                .foregroundStyle(Palette.accent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Palette.panelRaised)
                                .clipShape(Capsule())
                                .help(reader.kind.capability)
                        }
                    }
                    Text(capability.note)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if let path = reader.path {
                        Text(path)
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(Palette.muted.opacity(0.8))
                            .textSelection(.enabled)
                    }
                }
                Spacer(minLength: 8)
                actionButton(.identify, reader, enabled: capability.identify, help: "Ask this reader for the card and its UID")
            }

            HStack(spacing: 6) {
                actionButton(.dump, reader, enabled: capability.memoryDump, help: "Read tag memory block by block, where this reader supports it")
                actionButton(.keys, reader, enabled: capability.keyCheck, help: "Try the published MIFARE Classic default keys on block 0")
                actionButton(.magic, reader, enabled: capability.magicCheck, help: "Ask the reader whether this card is a magic (rewritable UID) card")
                capabilityChip("Raw", on: capability.raw)
                Spacer()
            }
        }
        .padding(.vertical, 2)
    }

    private func actionButton(_ action: NearFieldAction, _ reader: NearFieldReader,
                              enabled: Bool, help: String) -> some View {
        Button(action.title) { model.perform(action, on: reader) }
            .controlSize(.small)
            .disabled(!enabled || model.nearFieldBusy)
            .help(enabled ? help : "\(reader.kind.title) cannot do this over this connection")
    }

    private func capabilityChip(_ title: String, on: Bool) -> some View {
        Text(title)
            .font(.system(size: 8, weight: .medium, design: .monospaced))
            .foregroundStyle(on ? Palette.accent : Palette.muted.opacity(0.5))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Palette.panelRaised)
            .clipShape(Capsule())
            .help(on ? "Supported over this connection" : "Not supported over this connection")
    }

    private func rawMonitor(_ reader: NearFieldReader) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Raw monitor")
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(Palette.text)
                TextField("Hex bytes", text: $rawCommand)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 9, design: .monospaced))
                    .frame(maxWidth: 240)
                    .help("Bytes to send to \(reader.name). Spaces, colons and dashes are ignored")
                Button("Send") { model.sendRaw(rawCommand, to: reader) }
                    .controlSize(.small)
                    .disabled(model.nearFieldBusy || !model.nearFieldCapability(for: reader).raw)
                    .help("Send these bytes and show the answer")
                Button("Clear") { model.clearRawExchanges() }
                    .controlSize(.small)
                    .help("Erase the exchange log")
                Spacer()
            }
            if model.rawExchanges.isEmpty {
                Text("Nothing sent yet.")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(model.rawExchanges) { exchange in
                            Text("\(exchange.direction.rawValue) \(exchange.hex)\(exchange.note.map { "  (\($0))" } ?? "")")
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundStyle(exchange.direction == .sent ? Palette.accent : Palette.text.opacity(0.85))
                                .textSelection(.enabled)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 90)
                .background(Palette.panelRaised)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            }
        }
    }

    // MARK: Current tag

    @ViewBuilder
    private var tagPanel: some View {
        if let tag = model.nearFieldTag {
            Panel("Tag", subtitle: "\(tag.chip.displayName) · \(tag.chip.standard)") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tag.spacedUID)
                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Palette.text)
                        .textSelection(.enabled)
                    HStack(spacing: 10) {
                        detail("Reader", tag.reader)
                        if let atr = tag.atr { detail("ATR / ATS", atr) }
                        if let atqa = tag.atqa { detail("ATQA", atqa) }
                        if let sak = tag.sak { detail("SAK", String(format: "0x%02X", sak)) }
                        if let memory = tag.memory { detail("Memory", "\(memory.count) bytes") }
                    }
                    if let memory = tag.memory, !memory.isEmpty {
                        memoryView(memory)
                    }

                    HStack(spacing: 6) {
                        TextField("Label", text: $saveLabel)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 9, design: .monospaced))
                            .frame(maxWidth: 160)
                            .help("Name to save this card under")
                        Button("Save to database") { model.saveCurrentTag(label: saveLabel) }
                            .controlSize(.small)
                            .help("Keep this UID (and its memory, when read) for comparisons")
                        Spacer()
                    }

                    if let comparison = model.cardComparison {
                        Text(comparison.summary)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(comparison.uidMatches ? Palette.accent : Palette.amber)
                    }

                    if !model.keyChecks.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Default keys on block 0")
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                            ForEach(model.keyChecks) { outcome in
                                Text("\(outcome.worked ? "works" : "no")  \(outcome.key)")
                                    .font(.system(size: 8, design: .monospaced))
                                    .foregroundStyle(outcome.worked ? Palette.accent : Palette.muted)
                            }
                        }
                    }

                    if let magic = model.magicCheck {
                        Text(magic.summary)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(magic.isMagic ? Palette.amber : Palette.muted)
                    }
                }
            }
        }
    }

    private func detail(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title.uppercased())
                .font(.system(size: 7, weight: .semibold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(Palette.muted)
            Text(value)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(Palette.text.opacity(0.9))
                .textSelection(.enabled)
        }
    }

    /// Memory image as 16-byte rows with the block number, the layout every
    /// MIFARE tool prints.
    private func memoryView(_ memory: Data) -> some View {
        let bytes: [UInt8] = [UInt8](memory)
        let total = bytes.count
        let blocks = (total + 15) / 16
        return ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(0..<blocks, id: \.self) { block in
                    let start = block * 16
                    let end = min(start + 16, total)
                    let number = String(format: "%03d  ", block)
                    let hex = Array(bytes[start..<end]).hexString
                    Text(number + hex)
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(Palette.text.opacity(0.85))
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 120)
        .background(Palette.panelRaised)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    // MARK: History and database

    private var libraryPanel: some View {
        Panel("Tag history and card database",
              subtitle: "\(model.tagHistory.records.count) seen · \(model.cardDatabase.cards.count) saved") {
            VStack(alignment: .leading, spacing: 8) {
                if model.tagHistory.records.isEmpty {
                    Text("Nothing read yet. Use Identify tag on a reader above.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                } else {
                    HStack {
                        Text("History (newest first)")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                        Spacer()
                        Button("Clear history") { model.clearTagHistory() }
                            .controlSize(.small)
                            .help("Erase the UID history; saved cards stay")
                    }
                    ForEach(model.tagHistory.records.prefix(8)) { record in
                        HStack(spacing: 8) {
                            Text(record.spacedUID)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Palette.text)
                                .textSelection(.enabled)
                            Text(record.chip.displayName)
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                            Spacer()
                            Text("×\(record.count)")
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                                .help("Times this UID was read")
                            Text(record.seenAt, style: .time)
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                }

                Divider().overlay(Palette.stroke)

                if model.cardDatabase.cards.isEmpty {
                    Text("No saved cards. Save a tag to compare later reads with it.")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                } else {
                    ForEach(model.cardDatabase.cards) { card in
                        HStack(spacing: 8) {
                            Text(card.label)
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(Palette.text)
                            Text(card.uid)
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                            Text(card.chip.displayName)
                                .font(.system(size: 8, design: .monospaced))
                                .foregroundStyle(Palette.muted)
                            Spacer()
                            Button("Compare") { model.compareCurrentTag(with: card) }
                                .controlSize(.small)
                                .disabled(model.nearFieldTag == nil)
                                .help("Compare the card on the reader with this saved one")
                            Button("Delete") { model.deleteCard(card) }
                                .controlSize(.small)
                                .help("Remove this saved card")
                        }
                    }
                }
            }
        }
    }

    private var observationNote: some View {
        Panel("How the SDR view works") {
            VStack(alignment: .leading, spacing: 6) {
                Text("macRF tunes and records the RF around an RFID/NFC band. The reader above does the card protocol; the radio shows the field around it.")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Palette.text.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                Text("LF and HF tags use the magnetic near field: use a loop or probe and a radio that covers the frequency. UHF and microwave tags radiate, so a normal antenna can observe reader/tag bursts.")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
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

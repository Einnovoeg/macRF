import AppKit
import SDRKit
import SwiftUI

struct SettingsView: View {
  @EnvironmentObject private var model: AppModel

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
          // About comes first on purpose. It holds the version, the runtime
          // state and the two external links, and the panels below it are tall
          // enough to push it off the bottom of a 680 × 660 window. Putting it
          // at the top means a reader reaches the links without scrolling and
          // without guessing that the page continues.
          Panel("About") {
            VStack(alignment: .leading, spacing: 5) {
              Text("macRF 1.0")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
              Text(
                "A wideband receiver for macOS. Audio and waterfall are included, but the point is everything else the spectrum carries."
              )
              .font(.system(size: 10))
              .foregroundStyle(Palette.muted)
              .fixedSize(horizontal: false, vertical: true)
              Text(
                model.soapyAvailable
                  ? "SoapySDR runtime detected \(model.devices.isEmpty ? "— no device attached" : "— \(model.devices.count) device(s) attached")."
                  : "SoapySDR runtime not found. Install it to open a radio: brew install soapysdr soapyhackrf"
              )
              .font(.system(size: 9, design: .monospaced))
              .foregroundStyle(model.soapyAvailable ? Palette.accent : Palette.amber)
              .textSelection(.enabled)

              // The project's public home. This is the only place in the app
              // that names the author's GitHub account; the support link in the
              // fixed footer is the only other personal link.
              HStack(spacing: 6) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                  .font(.system(size: 9))
                  .foregroundStyle(Palette.muted)
                Link(
                  "GitHub profile",
                  destination: URL(string: "https://github.com/einnovoeg")!
                )
                .font(.system(size: 10, weight: .medium))
                .help("Open the project profile on GitHub to report issues or read release notes")
                Spacer()
                Text("macOS 14+ · MIT")
                  .font(.system(size: 9, design: .monospaced))
                  .foregroundStyle(Palette.muted)
              }
              .padding(.top, 2)
            }
          }

          Panel("Licensing & region", subtitle: "one notice, nothing repeated") {
            VStack(alignment: .leading, spacing: 10) {
              HStack(spacing: 12) {
                Text("REGION")
                  .font(.system(size: 8, weight: .semibold, design: .monospaced))
                  .foregroundStyle(Palette.muted)
                Picker("", selection: $model.region) {
                  ForEach(Region.allCases) { region in
                    Text(region.displayName).tag(region)
                  }
                }
                .labelsHidden()
                .frame(width: 220)
              }

              Text(model.region.licensingNote)
                .font(.system(size: 10))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)

              Toggle(
                isOn: Binding(
                  get: { model.acknowledgment },
                  set: { model.setAcknowledgment($0) })
              ) {
                VStack(alignment: .leading, spacing: 2) {
                  Text("Transmit notice acknowledged")
                    .font(.system(size: 11, weight: .medium))
                  Text(
                    "Reception is not restricted by this app. Transmitting is enabled only after this acknowledgement, and only on radios that physically transmit."
                  )
                  .font(.system(size: 9, design: .monospaced))
                  .foregroundStyle(Palette.muted)
                }
              }
              .toggleStyle(.switch)
              .controlSize(.small)
            }
          }

          Panel("External decoders", subtitle: "exclusive radio access while running") {
            VStack(alignment: .leading, spacing: 8) {
              ToolField(
                title: "rtl_433", path: $model.externalTools.rtl433Path,
                hint: "ISM sensors, weather stations, remotes. brew install rtl_433")
              ToolField(
                title: "AIS-catcher", path: $model.externalTools.aisCatcherPath,
                hint: "AIS PHY, feeding macRF's AIVDM decoder. brew install aiscatcher")
              Text(
                "These are separate programs: macRF releases the radio, runs the tool, and shows only what it prints. A missing tool is reported with its install command, never simulated."
              )
              .font(.system(size: 9, design: .monospaced))
              .foregroundStyle(Palette.muted)
              .fixedSize(horizontal: false, vertical: true)
            }
          }

          Panel("Receiver location", subtitle: model.receiverLocation == nil ? "not set" : "set") {
            VStack(alignment: .leading, spacing: 8) {
              HStack(spacing: 10) {
                ReceiverLocationField(
                  title: "Latitude",
                  value: model.receiverLocation?.latitude,
                  placeholder: "decimal degrees"
                ) { value in
                  model.setReceiverLocation(
                    latitude: value,
                    longitude: model.receiverLocation?.longitude)
                }
                ReceiverLocationField(
                  title: "Longitude",
                  value: model.receiverLocation?.longitude,
                  placeholder: "decimal degrees"
                ) { value in
                  model.setReceiverLocation(
                    latitude: model.receiverLocation?.latitude,
                    longitude: value)
                }
                Button("Clear") { model.clearReceiverLocation() }
                  .controlSize(.small)
                  .disabled(model.receiverLocation == nil)
              }
              Text(
                "Optional. Used only for aircraft range/bearing and map centring. Leave it unset and macRF shows no range rather than assuming one."
              )
              .font(.system(size: 9, design: .monospaced))
              .foregroundStyle(Palette.muted)
              .fixedSize(horizontal: false, vertical: true)
            }
          }

          Panel("Audio") {
            VStack(alignment: .leading, spacing: 8) {
              Toggle(
                "FM de-emphasis (75 µs, North America)",
                isOn: Binding(
                  get: { model.tuning.deemphasisUS },
                  set: {
                    model.tuning.deemphasisUS = $0
                    model.updateEngineConfiguration()
                  }
                )
              )
              .toggleStyle(.switch)
              .controlSize(.small)
              Text(
                "Europe and much of the world use 50 µs. Wrong de-emphasis makes audio sound dull or thin."
              )
              .font(.system(size: 9, design: .monospaced))
              .foregroundStyle(Palette.muted)
            }
          }

      }
      .padding(16)
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      supportFooter
    }
  }

  /// The support link is a single quiet acknowledgement. Keeping it in a safe
  /// area inset means the scroll content always stops above it and the link is
  /// clickable at every normal Settings window size.
  private var supportFooter: some View {
    VStack(spacing: 0) {
      Divider().overlay(Palette.stroke)
      HStack(spacing: 8) {
        Image(systemName: "cup.and.saucer")
          .font(.system(size: 10))
          .foregroundStyle(Palette.muted)
        Link("Buy me a coffee", destination: URL(string: "https://buymeacoffee.com/einnovoeg")!)
          .font(.system(size: 10, weight: .medium))
          .help("Support macRF development")
        Spacer()
        Text("macRF 1.0")
          .font(.system(size: 9, design: .monospaced))
          .foregroundStyle(Palette.muted)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 10)
      .background(.regularMaterial)
    }
  }
}

struct ReceiverLocationField: View {
  var title: String
  var value: Double?
  var placeholder: String
  var onCommit: (Double?) -> Void

  @State private var text: String = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title.uppercased())
        .font(.system(size: 8, weight: .semibold, design: .monospaced))
        .foregroundStyle(Palette.muted)
      TextField(placeholder, text: $text)
        .textFieldStyle(.plain)
        .font(.system(size: 11, design: .monospaced))
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .frame(width: 130)
        .background(Palette.panelRaised)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .onSubmit { onCommit(Double(text)) }
        .onAppear { text = value.map { String(format: "%.5f", $0) } ?? "" }
        .onChange(of: value) { _, newValue in
          text = newValue.map { String(format: "%.5f", $0) } ?? ""
        }
    }
  }
}

struct ToolField: View {
  var title: String
  @Binding var path: String
  var hint: String
  @State private var checkResult: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 8) {
        Text(title.uppercased())
          .font(.system(size: 8, weight: .semibold, design: .monospaced))
          .foregroundStyle(Palette.muted)
          .frame(width: 80, alignment: .leading)
        TextField(hint, text: $path)
          .textFieldStyle(.plain)
          .font(.system(size: 10, design: .monospaced))
          .padding(.horizontal, 7)
          .padding(.vertical, 4)
          .background(Palette.panelRaised)
          .clipShape(RoundedRectangle(cornerRadius: 5))
        Button("Check") {
          if FileManager.default.isExecutableFile(atPath: path) {
            checkResult = "executable"
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
          } else {
            checkResult = "not found"
          }
        }
        .controlSize(.mini)
        if let checkResult {
          Text(checkResult)
            .font(.system(size: 8, design: .monospaced))
            .foregroundStyle(checkResult == "executable" ? Palette.accent : Palette.danger)
            .frame(width: 62, alignment: .leading)
        }
      }
      Text(hint)
        .font(.system(size: 8, design: .monospaced))
        .foregroundStyle(Palette.muted.opacity(0.7))
        .padding(.leading, 88)
    }
  }
}

import SwiftUI
import SDRKit

/// Rules and the alert log.
///
/// The screen is a plain list on purpose: a rule is one line, and an alert is
/// one line with the text that was on the air. Nothing here claims a signal that
/// a decoder did not produce, and the log works whether or not macOS allows
/// notifications.
struct AlertsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                rulesPanel
                notificationsPanel
                alertsPanel
            }
            .padding(16)
        }
    }

    // MARK: - Rules

    private var rulesPanel: some View {
        Panel("Rules", subtitle: "\(model.alertRules.count) rule(s)") {
            VStack(alignment: .leading, spacing: 10) {
                Text("A rule watches one decoder and writes an alert when something matches. Rules use the decoded output, so the matching decoder must be running for a rule to fire.")
                    .font(.system(size: 10))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if model.alertRules.isEmpty {
                    Text("No rules yet. Add an aircraft, an EAS / SAME alert for your area, a pager keyword, or a new ISM device.")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Palette.muted.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }

                ForEach($model.alertRules) { $rule in
                    AlertRuleRow(rule: $rule,
                                 isUsable: rule.isUsable,
                                 remove: { model.removeAlertRule(rule.id) })
                }

                HStack(spacing: 8) {
                    Menu("Add rule") {
                        ForEach(AlertRuleKind.allCases) { kind in
                            Button {
                                model.addAlertRule(kind)
                            } label: {
                                Label(kind.title, systemImage: kind.symbolName)
                            }
                        }
                    }
                    .frame(width: 120)
                    .controlSize(.small)
                    .help("Choose what the new rule should watch")
                    Spacer()
                }
            }
        }
    }

    // MARK: - Notifications

    private var notificationsPanel: some View {
        Panel("Notifications") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: model.notificationStatus.contains("allowed") ? "bell.badge" : "bell.slash")
                        .font(.system(size: 12))
                        .foregroundStyle(model.notificationStatus.contains("allowed") ? Palette.accent : Palette.muted)
                    Text(model.notificationStatus)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Palette.text.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(model.notificationsRequested ? "Check permission" : "Allow notifications") {
                        model.requestNotificationPermission()
                    }
                    .controlSize(.small)
                    .help("Ask macOS for notification permission. Without it, alerts still appear on this screen.")
                }
                Text("macOS notifications are optional. Every alert is written to the log below whether or not a notification is allowed. macRF must be running to see a signal; it does not listen while it is closed.")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Palette.muted.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Log

    private var alertsPanel: some View {
        Panel("Alerts", subtitle: model.alerts.isEmpty ? "none yet" : "\(model.alerts.count)") {
            VStack(alignment: .leading, spacing: 8) {
                if model.alerts.isEmpty {
                    Text("An alert appears here when a rule matches. The log keeps the most recent 100 and survives a relaunch.")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Palette.muted.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack {
                        Text("Newest first. The rule name and the radio that heard it are on every row.")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                        Spacer()
                        Button("Clear log") { model.clearAlerts() }
                            .controlSize(.small)
                            .help("Remove every alert from the log")
                    }
                    ForEach(model.alerts) { event in
                        AlertEventRow(event: event)
                    }
                }
            }
        }
    }
}

/// One editable rule: the kind is fixed, the match text and the two switches are
/// not. The hint under the row changes when a rule cannot fire yet.
private struct AlertRuleRow: View {
    @Binding var rule: AlertRule
    var isUsable: Bool
    var remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: rule.kind.symbolName)
                    .font(.system(size: 12))
                    .foregroundStyle(rule.isEnabled ? Palette.accent : Palette.muted)
                    .frame(width: 18)
                Text(rule.kind.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(rule.isEnabled ? Palette.text : Palette.muted)
                    .frame(width: 110, alignment: .leading)
                TextField(rule.kind.matchLabel, text: $rule.match)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .disabled(!rule.isEnabled)
                    .help(rule.kind.matchHint)
                Toggle("Run", isOn: $rule.isEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .help("Run this rule")
                Toggle("Notify", isOn: $rule.notify)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .help("Also show a macOS notification. The alert is logged either way.")
                Button(action: remove) {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.muted)
                .help("Delete this rule")
                .accessibilityLabel("Delete rule")
            }
            Text(isUsable ? rule.kind.matchHint : "This rule does nothing yet: \(rule.kind.matchHint)")
                .font(.system(size: 8, design: .monospaced))
                .foregroundStyle(isUsable ? Palette.muted.opacity(0.7) : Palette.amber)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .background(Palette.panelRaised)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// One fired alert, with the text the decoder produced.
private struct AlertEventRow: View {
    var event: AlertEvent

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: event.kind.symbolName)
                .font(.system(size: 12))
                .foregroundStyle(Palette.accent)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(event.title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Palette.text)
                    Text(event.ruleName)
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
                if !event.detail.isEmpty {
                    Text(event.detail)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Palette.text.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    Text(Format.relativeTime(event.timestamp))
                    if let frequency = event.frequency {
                        Text(Format.frequency(frequency))
                    }
                    if let source = event.source {
                        Text(source)
                    }
                }
                .font(.system(size: 8, design: .monospaced))
                .foregroundStyle(Palette.muted)
            }
            Spacer()
        }
        .padding(.vertical, 3)
    }
}

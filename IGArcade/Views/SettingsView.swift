import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var controller: ControllerManager

    @AppStorage("layoutMode") private var layoutRaw = LayoutMode.carousel.rawValue
    @AppStorage("showControllerHints") private var showHints = true

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Interface") {
                    Picker("Interface", selection: $layoutRaw) {
                        ForEach(LayoutMode.allCases) { mode in
                            HStack(spacing: 14) {
                                Image(systemName: mode.icon)
                                    .font(.title3)
                                    .foregroundStyle(Theme.accentGradient)
                                    .frame(width: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mode.title).font(.body.weight(.semibold))
                                    Text(mode.subtitle).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .tag(mode.rawValue)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("Home screen") {
                    Toggle("Show controller hints", isOn: $showHints)
                }

                Section {
                    LabeledContent("Status") {
                        Text(controller.isConnected ? (controller.controllerName ?? "Connected") : "Not connected")
                            .foregroundStyle(controller.isConnected ? Theme.accentAlt : .secondary)
                    }
                } header: {
                    Text("Controller")
                } footer: {
                    Text("D-pad or left stick to move, A to play, B to close, Y to edit, X to add, L/R to switch tabs, Menu for settings.")
                }

                Section("Adding a game") {
                    ShortcutHowTo()
                        .padding(.vertical, 4)
                }

                Section("About") {
                    LabeledContent("Version", value: appVersion)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

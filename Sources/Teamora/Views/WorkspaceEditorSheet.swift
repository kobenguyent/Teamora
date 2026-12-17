import SwiftUI
import TeamoraCore

struct WorkspaceEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let existing: WorkspaceAccount?
    let onSave: (WorkspaceAccount) -> Void

    @State private var name: String
    @State private var endpoint: TeamsEndpoint
    @State private var customURL: String
    @State private var accent: WorkspaceAccent
    @State private var notificationsEnabled: Bool
    @State private var keepOnlineEnabled: Bool

    init(existing: WorkspaceAccount? = nil, onSave: @escaping (WorkspaceAccount) -> Void) {
        self.existing = existing
        self.onSave = onSave
        _name = State(initialValue: existing?.name ?? "")
        _endpoint = State(initialValue: existing?.endpoint ?? .workV2)
        _customURL = State(initialValue: existing?.customURLString ?? "https://teams.cloud.microsoft")
        _accent = State(initialValue: existing?.accent ?? .indigo)
        _notificationsEnabled = State(initialValue: existing?.notificationsEnabled ?? true)
        _keepOnlineEnabled = State(initialValue: existing?.keepOnlineEnabled ?? false)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(accent.gradient)
                    .frame(width: 44, height: 44)
                    .overlay(
                        Text(previewMonogram)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(existing == nil ? "Add Teams Workspace" : "Edit Workspace")
                        .font(.title3.weight(.semibold))
                    Text("Each workspace uses a completely isolated WebKit data store and SSO session.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Form {
                TextField("Workspace Name", text: $name, prompt: Text("e.g. Acme Corp, Client Tenant, Personal"))

                Picker("Teams Environment", selection: $endpoint) {
                    ForEach(TeamsEndpoint.allCases) { ep in
                        Text(ep.displayName).tag(ep)
                    }
                }

                if endpoint == .custom {
                    TextField("Custom Teams URL", text: $customURL, prompt: Text("https://teams.cloud.microsoft"))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Accent Color")
                        .font(.subheadline)
                    HStack(spacing: 10) {
                        ForEach(WorkspaceAccent.allCases) { colorOption in
                            Button {
                                accent = colorOption
                            } label: {
                                Circle()
                                    .fill(colorOption.color)
                                    .frame(width: 24, height: 24)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(.white, lineWidth: accent == colorOption ? 2.5 : 0)
                                    )
                                    .shadow(color: accent == colorOption ? colorOption.color.opacity(0.5) : .clear, radius: 4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Toggle("Enable native macOS notifications", isOn: $notificationsEnabled)
                Toggle("Keep status active (prevent auto-away)", isOn: $keepOnlineEnabled)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(existing == nil ? "Add Workspace" : "Save Changes") {
                    let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? endpoint.shortLabel
                        : name.trimmingCharacters(in: .whitespacesAndNewlines)

                    var result = existing ?? WorkspaceAccount(name: finalName)
                    result.name = finalName
                    result.endpoint = endpoint
                    result.customURLString = endpoint == .custom ? customURL : nil
                    result.accent = accent
                    result.notificationsEnabled = notificationsEnabled
                    result.keepOnlineEnabled = keepOnlineEnabled
                    onSave(result)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 470)
    }

    private var previewMonogram: String {
        let preview = WorkspaceAccount(name: name.isEmpty ? "TM" : name)
        return preview.monogram
    }
}

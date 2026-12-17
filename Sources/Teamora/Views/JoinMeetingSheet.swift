import SwiftUI
import TeamoraCore

struct JoinMeetingSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var rawLink: String = ""
    @State private var targetWorkspaceID: UUID = UUID()
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(TeamoraTheme.brandGradient)
                        .frame(width: 42, height: 42)
                    Image(systemName: "video.badge.plus")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Join Microsoft Teams Meeting")
                        .font(.title3.weight(.semibold))
                    Text("Paste any Teams meeting URL, chat deep link, or msteams:// link.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Meeting or Deep Link")
                    .font(.subheadline.weight(.medium))
                TextField("https://teams.microsoft.com/l/meetup-join/… or msteams://…", text: $rawLink)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { submit() }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            if appState.workspaces.count > 1 {
                Picker("Open in Workspace", selection: $targetWorkspaceID) {
                    ForEach(appState.workspaces) { ws in
                        Text("\(ws.name) (\(ws.endpoint.shortLabel))").tag(ws.id)
                    }
                }
                .pickerStyle(.menu)
            }

            HStack {
                Button("Paste from Clipboard") {
                    if let clip = NSPasteboard.general.string(forType: .string) {
                        rawLink = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                        errorMessage = nil
                    }
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button("Join Now") { submit() }
                    .buttonStyle(.borderedProminent)
                    .disabled(rawLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
        .onAppear {
            targetWorkspaceID = appState.activeWorkspaceID
            if let clip = NSPasteboard.general.string(forType: .string),
               clip.lowercased().contains("teams.") || clip.lowercased().hasPrefix("msteams:") {
                rawLink = clip.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }

    private func submit() {
        if appState.openDeepLink(rawLink, inWorkspaceID: targetWorkspaceID) {
            dismiss()
        } else {
            errorMessage = "Please enter a valid Microsoft Teams URL or msteams:// deep link."
        }
    }
}

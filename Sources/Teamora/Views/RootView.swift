import SwiftUI
import TeamoraCore

struct RootView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        let activeSession = appState.activeSession

        ZStack {
            HStack(spacing: 0) {
                if appState.settings.sidebarVisible {
                    WorkspaceSidebarView()
                    Divider()
                }

                VStack(spacing: 0) {
                    TopCommandBarView(session: activeSession)

                    WorkspaceWebHostView(
                        workspace: appState.activeWorkspace,
                        session: activeSession
                    )
                }
            }

            // Command Palette Overlay (⌘K)
            if appState.showingCommandPalette {
                Color.black.opacity(0.28)
                    .ignoresSafeArea()
                    .onTapGesture {
                        appState.showingCommandPalette = false
                    }

                VStack {
                    CommandPaletteView()
                        .padding(.top, 72)
                    Spacer()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .frame(minWidth: 960, minHeight: 640)
        .sheet(isPresented: $appState.showingAddWorkspaceSheet) {
            WorkspaceEditorSheet(existing: nil) { created in
                appState.addWorkspace(created)
            }
        }
        .sheet(item: $appState.editingWorkspace) { workspace in
            WorkspaceEditorSheet(existing: workspace) { updated in
                appState.updateWorkspace(updated)
            }
        }
        .sheet(isPresented: $appState.showingJoinMeetingSheet) {
            JoinMeetingSheet()
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.showingDiagnosticsSheet) {
            DiagnosticsSheetView()
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.showingUpdateSheet) {
            UpdateSheetView()
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.showingVideoBackgroundSheet) {
            VideoBackgroundSheetView(engine: appState.videoBackgroundEngine)
                .environmentObject(appState)
        }
        .sheet(isPresented: $appState.showingAboutSheet) {
            AboutSheetView()
                .environmentObject(appState)
        }
    }
}

private struct WorkspaceWebHostView: View {
    @EnvironmentObject private var appState: AppState
    let workspace: WorkspaceAccount
    @ObservedObject var session: TeamsWebSession

    var body: some View {
        ZStack {
            TeamsWebViewContainer(
                loadedWebViews: appState.loadedWorkspaceWebViews,
                activeWorkspaceID: workspace.id,
                isActiveWorkspaceSleeping: session.isSleeping
            )

            if session.isSleeping {
                VStack(spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(workspace.accent.gradient)
                            .frame(width: 68, height: 68)
                        Image(systemName: "moon.zzz.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.white)
                    }
                    Text("\(workspace.name) is sleeping to save memory")
                        .font(.title3.weight(.semibold))
                    Text("Your isolated login session and cookies remain safely preserved.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button("Wake Up Workspace") {
                        appState.wakeWorkspace(id: workspace.id)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
            } else if session.webView == nil {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Starting \(workspace.name)…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
                .onAppear {
                    _ = session.ensureLoaded()
                }
            }

            if let errorMessage = session.lastError {
                VStack {
                    HStack(spacing: 10) {
                        Image(systemName: "wifi.exclamationmark")
                            .foregroundStyle(.orange)
                        Text(errorMessage)
                            .font(.caption)
                            .lineLimit(2)
                        Spacer()
                        Button("Retry") {
                            session.reload(hard: false)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                    .padding(14)
                    Spacer()
                }
            }
        }
    }
}

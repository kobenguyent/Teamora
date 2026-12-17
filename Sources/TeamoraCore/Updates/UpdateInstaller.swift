import Foundation

public enum UpdateInstallMode: Equatable, Sendable {
    /// Atomically replaces the installed `.app` bundle after the current app exits, then relaunches it.
    case replaceAndRelaunch(targetAppURL: URL)
    /// Used when running from a bare SwiftPM debug binary outside an `.app` bundle: opens the downloaded archive after quitting.
    case openArtifactAndQuit
}

public struct UpdateInstallPlan: Equatable, Sendable {
    public let downloadedAssetURL: URL
    public let currentPID: Int32
    public let mode: UpdateInstallMode
    public let appBundleName: String

    public init(
        downloadedAssetURL: URL,
        currentPID: Int32 = ProcessInfo.processInfo.processIdentifier,
        mode: UpdateInstallMode,
        appBundleName: String = "Teamora.app"
    ) {
        self.downloadedAssetURL = downloadedAssetURL
        self.currentPID = currentPID
        self.mode = mode
        self.appBundleName = appBundleName
    }
}

public enum UpdateInstallerError: LocalizedError, Sendable {
    case assetNotFound(String)
    case unsupportedArchive(String)
    case failedToLaunchHelper(String)

    public var errorDescription: String? {
        switch self {
        case .assetNotFound(let path):
            return "Downloaded update artifact not found at \(path)."
        case .unsupportedArchive(let name):
            return "Unsupported update package format '\(name)'. Expected .zip or .dmg."
        case .failedToLaunchHelper(let reason):
            return "Could not launch detached updater helper: \(reason)"
        }
    }
}

/// Coordinates seamless self-updates:
/// 1. Writes & launches a detached macOS shell helper that survives app termination.
/// 2. Caller immediately terminates the current Teamora instance (`NSApp.terminate(nil)`).
/// 3. Detached helper waits for PID exit, extracts `.zip` / mounts `.dmg`, backs up the old `.app`,
///    atomically installs the new `.app` (with rollback on error), clears quarantine, and relaunches Teamora!
public enum UpdateInstaller {

    public static func currentAppBundleURL(bundle: Bundle = .main) -> URL? {
        let url = bundle.bundleURL
        guard url.pathExtension.lowercased() == "app" else { return nil }
        return url
    }

    public static func makeDefaultPlan(downloadedAssetURL: URL, bundle: Bundle = .main) -> UpdateInstallPlan {
        if let appURL = currentAppBundleURL(bundle: bundle) {
            return UpdateInstallPlan(
                downloadedAssetURL: downloadedAssetURL,
                mode: .replaceAndRelaunch(targetAppURL: appURL)
            )
        }
        return UpdateInstallPlan(
            downloadedAssetURL: downloadedAssetURL,
            mode: .openArtifactAndQuit
        )
    }

    public static func buildInstallScript(
        plan: UpdateInstallPlan,
        selfScriptPath: String
    ) throws -> String {
        let ext = plan.downloadedAssetURL.pathExtension.lowercased()
        guard ext == "zip" || ext == "dmg" else {
            throw UpdateInstallerError.unsupportedArchive(plan.downloadedAssetURL.lastPathComponent)
        }

        let escapedAsset = shellQuote(plan.downloadedAssetURL.path)
        let escapedSelf = shellQuote(selfScriptPath)
        let escapedBundleName = shellQuote(plan.appBundleName)

        let header = """
        #!/usr/bin/env bash
        set -euo pipefail

        PID=\(plan.currentPID)
        ASSET=\(escapedAsset)
        SELF_SCRIPT=\(escapedSelf)
        BUNDLE_NAME=\(escapedBundleName)

        # Wait up to 30 seconds for the current Teamora app process to quit cleanly
        for _ in $(seq 1 150); do
          if ! kill -0 "$PID" 2>/dev/null; then
            break
          fi
          sleep 0.2
        done
        sleep 0.4
        """

        switch plan.mode {
        case .openArtifactAndQuit:
            return """
            \(header)

            open "$ASSET"
            rm -f "$SELF_SCRIPT"
            """

        case .replaceAndRelaunch(let targetAppURL):
            let escapedTarget = shellQuote(targetAppURL.path)
            let extractBlock: String
            let unmountBlock: String

            if ext == "dmg" {
                extractBlock = """
                MOUNT_DIR="$WORK_DIR/mnt"
                mkdir -p "$MOUNT_DIR"
                hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT_DIR" "$ASSET" >/dev/null
                SRC_APP="$(find "$MOUNT_DIR" -maxdepth 2 -name "$BUNDLE_NAME" -type d | head -n 1 || true)"
                if [[ -z "$SRC_APP" ]]; then
                  SRC_APP="$(find "$MOUNT_DIR" -maxdepth 2 -name "*.app" -type d | head -n 1 || true)"
                fi
                """
                unmountBlock = """
                if [[ -n "${MOUNT_DIR:-}" && -d "$MOUNT_DIR" ]]; then
                  hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet || true
                fi
                """
            } else {
                extractBlock = """
                EXTRACT_DIR="$WORK_DIR/extracted"
                mkdir -p "$EXTRACT_DIR"
                ditto -xk "$ASSET" "$EXTRACT_DIR"
                SRC_APP="$(find "$EXTRACT_DIR" -maxdepth 3 -name "$BUNDLE_NAME" -type d | head -n 1 || true)"
                if [[ -z "$SRC_APP" ]]; then
                  SRC_APP="$(find "$EXTRACT_DIR" -maxdepth 3 -name "*.app" -type d | head -n 1 || true)"
                fi
                """
                unmountBlock = ""
            }

            return """
            \(header)

            TARGET_APP=\(escapedTarget)
            TARGET_DIR="$(dirname "$TARGET_APP")"
            WORK_DIR="$(mktemp -d /tmp/teamora-update.XXXXXX)"
            BACKUP_APP="$WORK_DIR/Backup.app"

            cleanup() {
              \(unmountBlock)
              rm -rf "$WORK_DIR"
              rm -f "$SELF_SCRIPT"
            }
            trap cleanup EXIT

            \(extractBlock)

            if [[ -z "${SRC_APP:-}" || ! -d "$SRC_APP" ]]; then
              echo "Error: Could not find $BUNDLE_NAME inside update package." >&2
              open "$ASSET"
              exit 1
            fi

            STAGE_APP="$WORK_DIR/$BUNDLE_NAME"
            ditto "$SRC_APP" "$STAGE_APP"
            xattr -cr "$STAGE_APP" 2>/dev/null || true

            install_direct() {
              if [[ -d "$TARGET_APP" ]]; then
                mv "$TARGET_APP" "$BACKUP_APP"
              fi
              if ditto "$STAGE_APP" "$TARGET_APP"; then
                xattr -cr "$TARGET_APP" 2>/dev/null || true
                rm -rf "$BACKUP_APP"
                return 0
              else
                # Roll back previous installation if copy failed
                rm -rf "$TARGET_APP"
                if [[ -d "$BACKUP_APP" ]]; then
                  mv "$BACKUP_APP" "$TARGET_APP"
                fi
                return 1
              fi
            }

            if [[ -w "$TARGET_DIR" && ( ! -e "$TARGET_APP" || -w "$TARGET_APP" ) ]]; then
              install_direct
            else
              # Prompt with native macOS administrator authorization dialog
              /usr/bin/osascript -e "do shell script \\"rm -rf '$TARGET_APP' && ditto '$STAGE_APP' '$TARGET_APP' && xattr -cr '$TARGET_APP'\\" with administrator privileges"
            fi

            /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$TARGET_APP" 2>/dev/null || true
            open -n "$TARGET_APP"
            """
        }
    }

    /// Writes the update script to a temporary path and launches it detached so it safely
    /// completes the swap after the caller exits Teamora.
    @discardableResult
    public static func launchDetachedInstaller(plan: UpdateInstallPlan) throws -> URL {
        guard FileManager.default.fileExists(atPath: plan.downloadedAssetURL.path) else {
            throw UpdateInstallerError.assetNotFound(plan.downloadedAssetURL.path)
        }

        let scriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("teamora-updater-\(UUID().uuidString).sh")
        let script = try buildInstallScript(plan: plan, selfScriptPath: scriptURL.path)
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let logURL = FileManager.default.temporaryDirectory.appendingPathComponent("teamora-updater.log")
        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/bin/bash")
        launcher.arguments = [
            "-c",
            "nohup /bin/bash \(shellQuote(scriptURL.path)) </dev/null >\(shellQuote(logURL.path)) 2>&1 &"
        ]

        do {
            try launcher.run()
            launcher.waitUntilExit()
        } catch {
            throw UpdateInstallerError.failedToLaunchHelper(error.localizedDescription)
        }

        return scriptURL
    }

    public static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

import AppKit
import AVFoundation
import SwiftUI
import TeamoraCore
import UniformTypeIdentifiers

struct VideoBackgroundSheetView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @StateObject private var previewController: VideoBackgroundPreviewController
    @State private var previewEnabled: Bool = true
    @State private var importError: String? = nil
    @State private var selectedCategory: VideoBackgroundCategory? = nil
    @State private var presetThumbnails: [VideoBackgroundPreset: NSImage] = [:]

    init(engine: VideoBackgroundEngine) {
        _previewController = StateObject(wrappedValue: VideoBackgroundPreviewController(engine: engine))
    }

    private var config: VideoBackgroundConfig {
        appState.settings.videoBackground
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    livePreviewCard
                    quickEffectsSection
                    studioPresetsSection
                    customImagesSection
                    fineTuningSection
                }
                .padding(20)
            }

            Divider()

            footerBar
        }
        .frame(width: 740, height: 720)
        .onAppear {
            if previewEnabled {
                previewController.start()
            }
            loadPresetThumbnailsIfNeeded()
        }
        .onDisappear {
            previewController.stop()
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(TeamoraTheme.brandGradient)
                    .frame(width: 40, height: 40)
                Image(systemName: "person.and.background.dotted")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("Video Call Backgrounds")
                        .font(.title3.weight(.semibold))
                    Text(config.summaryLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(config.isActive ? TeamoraTheme.brandPrimary : .secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(
                            Capsule().fill(config.isActive ? TeamoraTheme.brandPrimary.opacity(0.14) : Color.secondary.opacity(0.12))
                        )
                }
                Text("Powered by Apple Vision Neural Engine — switches live in Microsoft Teams calls with zero restart.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: - Live Camera Preview

    private var livePreviewCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black)

                if previewEnabled, let frame = previewController.previewFrame {
                    Image(decorative: frame, scale: 1.0)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                } else if previewController.cameraPermissionDenied {
                    VStack(spacing: 10) {
                        Image(systemName: "video.slash.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.orange)
                        Text("Camera Access Required for Live Preview")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Text("Your selected background still applies automatically once camera permission is granted.")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.75))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                        Button("Open Camera Privacy Settings") {
                            appState.permissionService.openSystemSettings(.camera)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding()
                } else if let errorMessage = previewController.errorMessage {
                    VStack(spacing: 8) {
                        Image(systemName: "camera.metering.unknown")
                            .font(.system(size: 26))
                            .foregroundStyle(.secondary)
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                } else if !previewEnabled {
                    VStack(spacing: 8) {
                        Image(systemName: "eye.slash")
                            .font(.system(size: 24))
                            .foregroundStyle(.white.opacity(0.7))
                        Text("Live camera preview paused")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white.opacity(0.85))
                        Button("Resume Preview") {
                            previewEnabled = true
                            previewController.start()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                } else {
                    VStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                        Text("Starting live camera preview…")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }

                // Top-left live indicator pill & top-right preview controls
                VStack {
                    HStack {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(previewController.isRunning ? Color.green : Color.secondary)
                                .frame(width: 7, height: 7)
                            Text(previewController.isRunning ? "Live Preview • \(config.summaryLabel)" : "Preview Idle")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial.opacity(0.9), in: Capsule())

                        Spacer()

                        HStack(spacing: 6) {
                            if previewController.availableCameras.count > 1 {
                                Picker("", selection: Binding(
                                    get: { previewController.selectedCameraID ?? "" },
                                    set: { previewController.switchCamera(to: $0) }
                                )) {
                                    ForEach(previewController.availableCameras, id: \.uniqueID) { cam in
                                        Text(cam.localizedName).tag(cam.uniqueID)
                                    }
                                }
                                .labelsHidden()
                                .controlSize(.small)
                                .frame(maxWidth: 180)
                                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6))
                            }

                            Button {
                                previewEnabled.toggle()
                                if previewEnabled {
                                    previewController.start()
                                } else {
                                    previewController.stop()
                                }
                            } label: {
                                Image(systemName: previewEnabled ? "pause.fill" : "play.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 26, height: 24)
                                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                            .help(previewEnabled ? "Pause camera preview" : "Resume camera preview")
                        }
                    }
                    Spacer()
                }
                .padding(12)
            }
            .frame(height: 248)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.16), radius: 12, y: 6)
        }
    }

    // MARK: - Quick Effects (None, Soft Blur, Strong Blur)

    private var quickEffectsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick Effects")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            HStack(spacing: 10) {
                EffectTileButton(
                    title: "None",
                    subtitle: "Original camera",
                    symbol: "video.slash",
                    isSelected: config.mode == .none
                ) {
                    appState.setVideoBackgroundNone()
                }

                EffectTileButton(
                    title: "Soft Blur",
                    subtitle: "Natural bokeh depth",
                    symbol: "drop.halffull",
                    isSelected: config.mode == .blur && config.blurIntensity < 0.72
                ) {
                    appState.setVideoBackgroundBlur(intensity: 0.48)
                }

                EffectTileButton(
                    title: "Strong Blur",
                    subtitle: "Maximum privacy",
                    symbol: "aqi.medium",
                    isSelected: config.mode == .blur && config.blurIntensity >= 0.72
                ) {
                    appState.setVideoBackgroundBlur(intensity: 0.88)
                }
            }
        }
    }

    // MARK: - Built-In Studio Presets

    private var filteredPresets: [VideoBackgroundPreset] {
        VideoBackgroundPreset.presets(in: selectedCategory)
    }

    private var studioPresetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Designer Scenes")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Text("\(filteredPresets.count)")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.secondary.opacity(0.14)))
                Spacer()
            }

            // Category filter pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    CategoryFilterPill(
                        title: "All",
                        symbol: "square.grid.2x2.fill",
                        count: VideoBackgroundPreset.allCases.count,
                        isSelected: selectedCategory == nil
                    ) {
                        selectedCategory = nil
                    }

                    ForEach(VideoBackgroundCategory.allCases) { category in
                        CategoryFilterPill(
                            title: category.displayName,
                            symbol: category.symbolName,
                            count: VideoBackgroundPreset.presets(in: category).count,
                            isSelected: selectedCategory == category
                        ) {
                            selectedCategory = category
                        }
                    }
                }
                .padding(.vertical, 1)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 195, maximum: 245), spacing: 12)], spacing: 12) {
                ForEach(filteredPresets) { preset in
                    let isSelected = (config.mode == .preset && config.preset == preset)
                    PresetThumbnailCard(
                        title: preset.displayName,
                        subtitle: preset.subtitle,
                        image: presetThumbnails[preset] ?? appState.videoBackgroundEngine.assetStore.cachedPresetThumbnailNSImage(for: preset),
                        isSelected: isSelected
                    ) {
                        appState.setVideoBackgroundPreset(preset)
                    }
                }
            }
        }
    }

    private func loadPresetThumbnailsIfNeeded() {
        let store = appState.videoBackgroundEngine.assetStore
        var initial: [VideoBackgroundPreset: NSImage] = [:]
        var missing: [VideoBackgroundPreset] = []
        for preset in VideoBackgroundPreset.allCases {
            if let cached = store.cachedPresetThumbnailNSImage(for: preset) {
                initial[preset] = cached
            } else {
                missing.append(preset)
            }
        }
        if !initial.isEmpty {
            presetThumbnails.merge(initial) { _, new in new }
        }
        guard !missing.isEmpty else { return }

        Task.detached(priority: .userInitiated) {
            for preset in missing {
                guard let cg = store.presetCGImage(for: preset, size: CGSize(width: 320, height: 180)) else { continue }
                await MainActor.run {
                    presetThumbnails[preset] = NSImage(cgImage: cg, size: NSSize(width: 320, height: 180))
                }
            }
        }
    }

    // MARK: - Custom Images

    private var customImagesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your Custom Backgrounds")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Spacer()
                Button {
                    pickCustomImage()
                } label: {
                    Label("Add Photo…", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let importError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(importError)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Dismiss") { self.importError = nil }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.1)))
            }

            if config.customBackgrounds.isEmpty {
                Button {
                    pickCustomImage()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 20))
                            .foregroundStyle(TeamoraTheme.brandPrimary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Import your own office photo, company brand backdrop, or wallpaper")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Text("Supports PNG, JPEG, HEIC, and WebP • Stored locally on your Mac")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                            .foregroundStyle(Color.secondary.opacity(0.35))
                    )
                }
                .buttonStyle(.plain)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 10)], spacing: 10) {
                    ForEach(config.customBackgrounds) { item in
                        let isSelected = (config.mode == .customImage && config.selectedCustomBackgroundID == item.id)
                        PresetThumbnailCard(
                            title: item.name,
                            subtitle: "Custom photo",
                            image: appState.videoBackgroundEngine.assetStore.customThumbnailNSImage(for: item),
                            isSelected: isSelected,
                            onDelete: {
                                appState.deleteCustomVideoBackground(item)
                            },
                            action: {
                                appState.selectCustomVideoBackground(item)
                            }
                        )
                    }
                }
            }
        }
    }

    // MARK: - Fine-Tuning Controls

    private var fineTuningSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Quality & Fine-Tuning")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            VStack(spacing: 12) {
                if config.mode == .blur {
                    HStack {
                        Text("Blur Strength")
                            .font(.subheadline)
                            .frame(width: 145, alignment: .leading)
                        Slider(value: $appState.settings.videoBackground.blurIntensity, in: 0.25...1.0)
                        Text("\(Int(config.blurIntensity * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 38, alignment: .trailing)
                    }
                }

                HStack {
                    Text("Edge Softness")
                        .font(.subheadline)
                        .frame(width: 145, alignment: .leading)
                    Slider(value: $appState.settings.videoBackground.edgeSoftness, in: 0.0...1.0)
                    Text("\(Int(config.edgeSoftness * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .trailing)
                }

                HStack {
                    Text("Segmentation Engine")
                        .font(.subheadline)
                        .frame(width: 145, alignment: .leading)
                    Picker("", selection: $appState.settings.videoBackground.segmentationQuality) {
                        ForEach(SegmentationQuality.allCases) { quality in
                            Text(quality.displayName).tag(quality)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                if config.mode == .preset || config.mode == .customImage {
                    Toggle("Flip background image horizontally (for remote attendees)", isOn: $appState.settings.videoBackground.mirrorBackgroundImage)
                        .font(.subheadline)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.secondary.opacity(0.08)))
        }
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(TeamoraTheme.brandPrimary)
            Text("Tip: On macOS 14+, Apple's Control Center Video Effects (Portrait, Studio Light & Reactions) also work alongside Teamora.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - File Picker

    private func pickCustomImage() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Virtual Background Image"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image, .png, .jpeg, .heic, .webP, .tiff]

        if panel.runModal() == .OK, let url = panel.url {
            do {
                importError = nil
                try appState.importCustomVideoBackground(from: url)
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}

private struct EffectTileButton: View {
    let title: String
    let subtitle: String
    let symbol: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(isSelected ? TeamoraTheme.brandPrimary : Color.secondary.opacity(0.14))
                        .frame(width: 34, height: 34)
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isSelected ? .white : .primary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? TeamoraTheme.brandPrimary.opacity(0.12) : Color.secondary.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(isSelected ? TeamoraTheme.brandPrimary : Color.secondary.opacity(0.18), lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct PresetThumbnailCard: View {
    let title: String
    let subtitle: String
    let image: NSImage?
    let isSelected: Bool
    var onDelete: (() -> Void)? = nil
    let action: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    Group {
                        if let image {
                            Image(nsImage: image)
                                .resizable()
                                .aspectRatio(16 / 9, contentMode: .fill)
                        } else {
                            Rectangle()
                                .fill(Color.secondary.opacity(0.18))
                                .aspectRatio(16 / 9, contentMode: .fill)
                        }
                    }
                    .frame(height: 102)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                    HStack(spacing: 4) {
                        if let onDelete, isHovered {
                            Button(role: .destructive) {
                                onDelete()
                            } label: {
                                Image(systemName: "trash.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(5)
                                    .background(Circle().fill(Color.black.opacity(0.65)))
                            }
                            .buttonStyle(.plain)
                            .help("Remove custom background")
                        }

                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(.white, TeamoraTheme.brandPrimary)
                                .shadow(radius: 3)
                        }
                    }
                    .padding(6)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 2)
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? TeamoraTheme.brandPrimary.opacity(0.11) : Color.secondary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? TeamoraTheme.brandPrimary : Color.secondary.opacity(0.15), lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

private struct CategoryFilterPill: View {
    let title: String
    let symbol: String
    let count: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                Text("\(count)")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .opacity(isSelected ? 0.85 : 0.65)
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isSelected ? TeamoraTheme.brandPrimary : Color.secondary.opacity(0.11))
            )
        }
        .buttonStyle(.plain)
    }
}

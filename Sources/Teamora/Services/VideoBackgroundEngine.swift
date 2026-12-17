import AppKit
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import TeamoraCore
import UniformTypeIdentifiers
@preconcurrency import Vision

/// Renders built-in designer studio backgrounds and manages user-imported custom photos.
public final class VideoBackgroundAssetStore: @unchecked Sendable {
    public let backgroundsDirectory: URL
    private let ciContext: CIContext
    private let lock = NSLock()
    private var presetImageCache: [String: CGImage] = [:]
    private var customImageCache: [String: CGImage] = [:]

    public init(backgroundsDirectory: URL) {
        self.backgroundsDirectory = backgroundsDirectory
        self.ciContext = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: true])
    }

    // MARK: - Custom Image Import / Delete

    /// Copies, EXIF-normalizes, and resizes a user-selected image into Teamora's Backgrounds directory.
    public func importCustomImage(from sourceURL: URL) throws -> CustomBackgroundItem {
        let fm = FileManager.default
        try fm.createDirectory(at: backgroundsDirectory, withIntermediateDirectories: true)

        guard let ciLoaded = CIImage(contentsOf: sourceURL, options: [.applyOrientationProperty: true]) else {
            throw NSError(
                domain: "Teamora.VideoBackground",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Unable to read image file \"\(sourceURL.lastPathComponent)\"."]
            )
        }

        let targetSize = CGSize(width: 1280, height: 720)
        let cropped = aspectFill(ciLoaded, to: targetSize)
        guard let cgImage = ciContext.createCGImage(cropped, from: CGRect(origin: .zero, size: targetSize)) else {
            throw NSError(
                domain: "Teamora.VideoBackground",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Unable to render imported background image."]
            )
        }

        let id = UUID()
        let filename = "\(id.uuidString).jpg"
        let destination = backgroundsDirectory.appendingPathComponent(filename, isDirectory: false)
        guard let jpegData = encodeJPEG(cgImage: cgImage, quality: 0.86) else {
            throw NSError(
                domain: "Teamora.VideoBackground",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "Unable to encode background image as JPEG."]
            )
        }
        try jpegData.write(to: destination, options: [.atomic])

        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let cleanName = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = CustomBackgroundItem(
            id: id,
            name: cleanName.isEmpty ? "Custom Photo" : cleanName,
            filename: filename
        )

        lock.lock()
        customImageCache["\(filename)-1280x720"] = cgImage
        lock.unlock()
        return item
    }

    public func deleteCustomImage(_ item: CustomBackgroundItem) {
        let fileURL = backgroundsDirectory.appendingPathComponent(item.filename, isDirectory: false)
        try? FileManager.default.removeItem(at: fileURL)
        lock.lock()
        customImageCache = customImageCache.filter { !$0.key.hasPrefix(item.filename) }
        lock.unlock()
    }

    // MARK: - Rendering & Lookup

    public func backgroundCGImage(for config: VideoBackgroundConfig, size: CGSize = CGSize(width: 1280, height: 720)) -> CGImage? {
        switch config.mode {
        case .none, .blur:
            return nil
        case .preset:
            return presetCGImage(for: config.preset, size: size)
        case .customImage:
            if let item = config.selectedCustomBackground,
               let custom = customCGImage(for: item, size: size) {
                return custom
            }
            return presetCGImage(for: config.preset, size: size)
        }
    }

    public func presetThumbnailNSImage(for preset: VideoBackgroundPreset) -> NSImage? {
        guard let cg = presetCGImage(for: preset, size: CGSize(width: 320, height: 180)) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: 320, height: 180))
    }

    public func customThumbnailNSImage(for item: CustomBackgroundItem) -> NSImage? {
        guard let cg = customCGImage(for: item, size: CGSize(width: 320, height: 180)) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: 320, height: 180))
    }

    public func presetCGImage(for preset: VideoBackgroundPreset, size: CGSize = CGSize(width: 1280, height: 720)) -> CGImage? {
        let w = max(64, Int(size.width.rounded()))
        let h = max(36, Int(size.height.rounded()))
        let key = "\(preset.rawValue)-\(w)x\(h)"

        lock.lock()
        if let cached = presetImageCache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let rendered = renderPreset(preset, width: w, height: h) else { return nil }

        lock.lock()
        presetImageCache[key] = rendered
        lock.unlock()
        return rendered
    }

    public func customCGImage(for item: CustomBackgroundItem, size: CGSize = CGSize(width: 1280, height: 720)) -> CGImage? {
        let w = max(64, Int(size.width.rounded()))
        let h = max(36, Int(size.height.rounded()))
        let key = "\(item.filename)-\(w)x\(h)"

        lock.lock()
        if let cached = customImageCache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let url = backgroundsDirectory.appendingPathComponent(item.filename, isDirectory: false)
        guard FileManager.default.fileExists(atPath: url.path),
              let ci = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
            return nil
        }

        let target = CGSize(width: w, height: h)
        let filled = aspectFill(ci, to: target)
        guard let cg = ciContext.createCGImage(filled, from: CGRect(origin: .zero, size: target)) else {
            return nil
        }

        lock.lock()
        customImageCache[key] = cg
        lock.unlock()
        return cg
    }

    public func encodeJPEG(cgImage: CGImage, quality: CGFloat = 0.82) -> Data? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: quality])
    }

    /// Exports compact top-down 24-bit RGB bytes (used as a 100% CSP-immune WebKit canvas fallback).
    public func encodeRawRGB(cgImage: CGImage, width: Int, height: Int) -> Data? {
        let cs = CGColorSpaceCreateDeviceRGB()
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let ok = rgba.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { return nil }

        var rgb = Data(count: width * height * 3)
        rgb.withUnsafeMutableBytes { dstPtr in
            guard let dst = dstPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            let count = width * height
            for i in 0..<count {
                dst[i * 3] = rgba[i * 4]
                dst[i * 3 + 1] = rgba[i * 4 + 1]
                dst[i * 3 + 2] = rgba[i * 4 + 2]
            }
        }
        return rgb
    }

    // MARK: - Procedural Designer Studio Scenes

    private func renderPreset(_ preset: VideoBackgroundPreset, width: Int, height: Int) -> CGImage? {
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let w = CGFloat(width)
        let h = CGFloat(height)
        let rect = CGRect(x: 0, y: 0, width: w, height: h)

        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
            CGColor(colorSpace: cs, components: [r, g, b, a])!
        }

        func drawLinearGradient(_ colors: [CGColor], start: CGPoint, end: CGPoint) {
            guard let grad = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: nil) else { return }
            ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }

        func drawRadialGlow(center: CGPoint, radius: CGFloat, inner: CGColor, outer: CGColor) {
            guard let grad = CGGradient(colorsSpace: cs, colors: [inner, outer] as CFArray, locations: [0, 1]) else { return }
            ctx.drawRadialGradient(
                grad,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: radius,
                options: [.drawsAfterEndLocation]
            )
        }

        func drawSoftBokeh(cx: CGFloat, cy: CGFloat, r: CGFloat, tint: CGColor) {
            drawRadialGlow(center: CGPoint(x: w * cx, y: h * cy), radius: min(w, h) * r, inner: tint, outer: color(0, 0, 0, 0))
        }

        switch preset {
        case .warmStudio:
            // Sunlit architectural sand wall with warm golden daylight shafts
            drawLinearGradient(
                [color(0.93, 0.88, 0.81), color(0.84, 0.76, 0.67), color(0.69, 0.60, 0.52)],
                start: CGPoint(x: 0, y: h),
                end: CGPoint(x: w, y: 0)
            )
            // Subtle architectural panel lines (out-of-focus depth)
            ctx.setFillColor(color(0.98, 0.95, 0.90, 0.22))
            ctx.fill(CGRect(x: w * 0.06, y: h * 0.14, width: w * 0.26, height: h * 0.76))
            ctx.setFillColor(color(0.45, 0.36, 0.28, 0.10))
            ctx.fill(CGRect(x: w * 0.68, y: 0, width: w * 0.32, height: h))

            // Diagonal sunlit window beams
            ctx.saveGState()
            ctx.translateBy(x: w * 0.18, y: h * 0.95)
            ctx.rotate(by: -0.42)
            for idx in 0..<4 {
                ctx.setFillColor(color(1.0, 0.95, 0.82, 0.13))
                ctx.fill(CGRect(x: CGFloat(idx) * w * 0.14, y: -h * 1.2, width: w * 0.075, height: h * 1.4))
            }
            ctx.restoreGState()

            drawSoftBokeh(cx: 0.22, cy: 0.78, r: 0.55, tint: color(1.0, 0.91, 0.74, 0.42))
            drawSoftBokeh(cx: 0.82, cy: 0.32, r: 0.45, tint: color(0.96, 0.78, 0.56, 0.24))

        case .modernOffice:
            // Sleek out-of-focus studio office with cool architectural glass & warm lamp accents
            drawLinearGradient(
                [color(0.16, 0.20, 0.27), color(0.24, 0.29, 0.37), color(0.15, 0.18, 0.24)],
                start: CGPoint(x: 0, y: h),
                end: CGPoint(x: w, y: 0)
            )
            // Soft glass partition panels
            ctx.setFillColor(color(0.75, 0.84, 0.96, 0.11))
            ctx.fill(CGRect(x: w * 0.05, y: h * 0.18, width: w * 0.24, height: h * 0.78))
            ctx.fill(CGRect(x: w * 0.31, y: h * 0.18, width: w * 0.30, height: h * 0.78))
            ctx.fill(CGRect(x: w * 0.63, y: h * 0.18, width: w * 0.32, height: h * 0.78))

            // Blurred architectural desk/horizon band
            drawLinearGradient(
                [color(0.12, 0.14, 0.18, 0.65), color(0.12, 0.14, 0.18, 0.0)],
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: 0, y: h * 0.28)
            )

            // Warm pendant light bokeh orbs
            drawSoftBokeh(cx: 0.20, cy: 0.82, r: 0.34, tint: color(1.0, 0.84, 0.60, 0.36))
            drawSoftBokeh(cx: 0.76, cy: 0.76, r: 0.38, tint: color(0.98, 0.79, 0.52, 0.30))
            drawSoftBokeh(cx: 0.50, cy: 0.52, r: 0.50, tint: color(0.55, 0.72, 0.98, 0.18))

        case .nordicLoft:
            // Bright airy Scandinavian studio minimalism
            drawLinearGradient(
                [color(0.92, 0.95, 0.98), color(0.84, 0.89, 0.94), color(0.76, 0.82, 0.89)],
                start: CGPoint(x: 0, y: h),
                end: CGPoint(x: w, y: 0)
            )
            // Soft matte architectural arch/wall planes
            ctx.setFillColor(color(1.0, 1.0, 1.0, 0.34))
            ctx.fillEllipse(in: CGRect(x: w * 0.08, y: h * 0.12, width: w * 0.36, height: h * 0.95))
            ctx.setFillColor(color(0.54, 0.64, 0.76, 0.12))
            ctx.fill(CGRect(x: w * 0.62, y: 0, width: w * 0.38, height: h))

            drawSoftBokeh(cx: 0.24, cy: 0.84, r: 0.60, tint: color(1.0, 1.0, 1.0, 0.55))
            drawSoftBokeh(cx: 0.82, cy: 0.25, r: 0.42, tint: color(0.68, 0.82, 0.96, 0.28))

        case .midnightAurora:
            // Teamora brand signature dark obsidian + luminous indigo/violet/cyan aurora
            drawLinearGradient(
                [color(0.06, 0.07, 0.14), color(0.10, 0.11, 0.22), color(0.05, 0.06, 0.11)],
                start: CGPoint(x: 0, y: h),
                end: CGPoint(x: w, y: 0)
            )
            drawSoftBokeh(cx: 0.20, cy: 0.78, r: 0.58, tint: color(0.36, 0.36, 0.95, 0.52))
            drawSoftBokeh(cx: 0.78, cy: 0.72, r: 0.55, tint: color(0.55, 0.32, 0.92, 0.44))
            drawSoftBokeh(cx: 0.52, cy: 0.24, r: 0.46, tint: color(0.12, 0.70, 0.86, 0.30))
            drawSoftBokeh(cx: 0.86, cy: 0.20, r: 0.35, tint: color(0.28, 0.45, 0.96, 0.25))

        case .emeraldCanopy:
            // Serene botanical sage & sunlit forest bokeh
            drawLinearGradient(
                [color(0.09, 0.19, 0.16), color(0.16, 0.31, 0.25), color(0.08, 0.15, 0.13)],
                start: CGPoint(x: 0, y: h),
                end: CGPoint(x: w, y: 0)
            )
            drawSoftBokeh(cx: 0.22, cy: 0.80, r: 0.50, tint: color(0.56, 0.84, 0.64, 0.34))
            drawSoftBokeh(cx: 0.76, cy: 0.74, r: 0.48, tint: color(0.84, 0.94, 0.72, 0.26))
            drawSoftBokeh(cx: 0.50, cy: 0.38, r: 0.52, tint: color(0.24, 0.62, 0.48, 0.28))
            drawSoftBokeh(cx: 0.14, cy: 0.30, r: 0.30, tint: color(0.75, 0.92, 0.78, 0.18))
            drawSoftBokeh(cx: 0.88, cy: 0.36, r: 0.32, tint: color(0.45, 0.78, 0.62, 0.20))

        case .cleanCharcoal:
            // Executive neutral dark studio key-light backdrop
            drawLinearGradient(
                [color(0.15, 0.16, 0.19), color(0.11, 0.12, 0.14)],
                start: CGPoint(x: 0, y: h),
                end: CGPoint(x: 0, y: 0)
            )
            drawSoftBokeh(cx: 0.50, cy: 0.56, r: 0.68, tint: color(0.32, 0.34, 0.40, 0.42))
        }

        // Subtle soft depth blur via CoreImage so architectural elements look genuinely optical (out of focus)
        guard let rawCG = ctx.makeImage() else { return nil }
        let ci = CIImage(cgImage: rawCG)
        let blurRadius: Double = (preset == .cleanCharcoal) ? 6.0 : 18.0
        let blurred = ci
            .clampedToExtent()
            .applyingGaussianBlur(sigma: blurRadius)
            .cropped(to: rect)
        return ciContext.createCGImage(blurred, from: rect) ?? rawCG
    }

    private func aspectFill(_ image: CIImage, to target: CGSize) -> CIImage {
        let src = image.extent
        guard src.width > 0, src.height > 0 else { return image }
        let scale = max(target.width / src.width, target.height / src.height)
        let scaled = image.transformed(by: CGAffineTransform(translationX: -src.minX, y: -src.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let newW = src.width * scale
        let newH = src.height * scale
        let dx = (target.width - newW) * 0.5
        let dy = (target.height - newH) * 0.5
        return scaled
            .transformed(by: CGAffineTransform(translationX: dx, y: dy))
            .cropped(to: CGRect(origin: .zero, size: target))
    }
}

/// Thread-safe Apple Vision + Metal CoreImage virtual background engine powering both
/// live WebKit Teams video calls and Teamora's native live camera preview sheet.
public final class VideoBackgroundEngine: @unchecked Sendable {
    public let assetStore: VideoBackgroundAssetStore

    private let stateLock = NSLock()
    private var config: VideoBackgroundConfig
    private var configVersion: Int = 1

    // Serial Neural Engine queue so VNGeneratePersonSegmentationRequest stays warm across frames
    private let visionQueue = DispatchQueue(label: "com.kobenguyent.teamora.vision-segmentation", qos: .userInteractive)
    private let ciContext: CIContext
    private let grayColorSpace = CGColorSpaceCreateDeviceGray()
    private lazy var segmentationRequest: VNGeneratePersonSegmentationRequest = {
        let req = VNGeneratePersonSegmentationRequest()
        req.outputPixelFormat = kCVPixelFormatType_OneComponent8
        return req
    }()

    // Cached encoded background payloads keyed by configVersion
    private var cachedJPEGVersion: Int = -1
    private var cachedJPEGBase64: String?
    private var cachedRGBVersion: Int = -1
    private var cachedRGBPayload: (width: Int, height: Int, base64: String)?

    public init(initialConfig: VideoBackgroundConfig, backgroundsDirectory: URL) {
        self.config = initialConfig
        self.assetStore = VideoBackgroundAssetStore(backgroundsDirectory: backgroundsDirectory)
        self.ciContext = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: false])
    }

    // MARK: - Config Synchronization

    public func currentSnapshot() -> (config: VideoBackgroundConfig, version: Int) {
        stateLock.lock()
        let snap = (config, configVersion)
        stateLock.unlock()
        return snap
    }

    public func currentPayload() -> VideoBackgroundBridgePayload {
        let snap = currentSnapshot()
        return VideoBackgroundBridgePayload(config: snap.config, version: snap.version)
    }

    @discardableResult
    public func updateConfig(_ newConfig: VideoBackgroundConfig) -> Int {
        stateLock.lock()
        let changed = (self.config != newConfig)
        if changed {
            self.config = newConfig
            self.configVersion += 1
            self.cachedJPEGVersion = -1
            self.cachedJPEGBase64 = nil
            self.cachedRGBVersion = -1
            self.cachedRGBPayload = nil
        }
        let ver = self.configVersion
        stateLock.unlock()
        return ver
    }

    // MARK: - WebKit Bridge Request Handling

    /// Handles asynchronous requests from `window.webkit.messageHandlers.teamoraVideo`.
    public func handleBridgeRequest(body: Any, completion: @escaping @Sendable ([String: Any]) -> Void) {
        guard let dict = body as? [String: Any],
              let action = dict["action"] as? String else {
            completion([:])
            return
        }

        switch action {
        case "syncConfig":
            let payload = currentPayload()
            completion(["config": payload.toDictionary()])

        case "getBackgroundImage":
            visionQueue.async { [weak self] in
                guard let self else {
                    completion([:])
                    return
                }
                let snap = self.currentSnapshot()
                if let b64 = self.encodedBackgroundJPEG(config: snap.config, version: snap.version) {
                    completion([
                        "version": snap.version,
                        "jpeg": b64
                    ])
                } else {
                    completion(["version": snap.version])
                }
            }

        case "getBackgroundPixels":
            visionQueue.async { [weak self] in
                guard let self else {
                    completion([:])
                    return
                }
                let snap = self.currentSnapshot()
                if let raw = self.encodedBackgroundRawRGB(config: snap.config, version: snap.version) {
                    completion([
                        "version": snap.version,
                        "width": raw.width,
                        "height": raw.height,
                        "rgb": raw.base64
                    ])
                } else {
                    completion(["version": snap.version])
                }
            }

        case "segment":
            guard let jpegBase64 = dict["jpeg"] as? String, !jpegBase64.isEmpty else {
                completion(["config": currentPayload().toDictionary()])
                return
            }
            visionQueue.async { [weak self] in
                guard let self else {
                    completion([:])
                    return
                }
                let snap = self.currentSnapshot()
                let payloadDict = VideoBackgroundBridgePayload(config: snap.config, version: snap.version).toDictionary()
                guard snap.config.mode != .none,
                      let jpegData = Data(base64Encoded: jpegBase64),
                      let maskResult = self.generateMaskBytes(fromJPEG: jpegData, config: snap.config) else {
                    completion(["config": payloadDict])
                    return
                }
                completion([
                    "w": maskResult.width,
                    "h": maskResult.height,
                    "mask": maskResult.bytes.base64EncodedString(),
                    "config": payloadDict
                ])
            }

        default:
            completion([:])
        }
    }

    // MARK: - Apple Vision Person Segmentation

    /// Generates a top-down 1-channel 8-bit grayscale person segmentation mask from JPEG image bytes.
    public func generateMaskBytes(fromJPEG jpegData: Data, config: VideoBackgroundConfig) -> (width: Int, height: Int, bytes: Data)? {
        guard let ciInput = CIImage(data: jpegData) else { return nil }
        return generateMaskBytes(fromCIImage: ciInput, config: config)
    }

    private func generateMaskBytes(fromCIImage inputImage: CIImage, config: VideoBackgroundConfig) -> (width: Int, height: Int, bytes: Data)? {
        segmentationRequest.qualityLevel = (config.segmentationQuality == .fast) ? .fast : .balanced

        let handler = VNImageRequestHandler(ciImage: inputImage, orientation: .up, options: [:])
        do {
            try handler.perform([segmentationRequest])
        } catch {
            return nil
        }

        guard let maskPixelBuffer = segmentationRequest.results?.first?.pixelBuffer else {
            return nil
        }

        let targetDims = config.segmentationQuality.maskDimensions
        let outW = targetDims.width
        let outH = targetDims.height
        let targetBounds = CGRect(x: 0, y: 0, width: outW, height: outH)

        var maskCI = CIImage(cvPixelBuffer: maskPixelBuffer)
        let srcW = maskCI.extent.width
        let srcH = maskCI.extent.height
        if srcW > 0, srcH > 0 {
            maskCI = maskCI.transformed(by: CGAffineTransform(
                scaleX: CGFloat(outW) / srcW,
                y: CGFloat(outH) / srcH
            ))
        }

        // Feather edges softly according to user's Edge Softness setting
        let featherRadius = config.edgeSoftness * 1.65
        if featherRadius > 0.1 {
            maskCI = maskCI
                .clampedToExtent()
                .applyingGaussianBlur(sigma: featherRadius)
                .cropped(to: targetBounds)
        } else {
            maskCI = maskCI.cropped(to: targetBounds)
        }

        var output = Data(count: outW * outH)
        output.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            ciContext.render(
                maskCI,
                toBitmap: base,
                rowBytes: outW,
                bounds: targetBounds,
                format: .L8,
                colorSpace: grayColorSpace
            )
        }
        return (outW, outH, output)
    }

    // MARK: - Native Live Camera Preview Compositing (Metal CoreImage)

    /// Composites a live `CVPixelBuffer` from `AVCaptureSession` with the active virtual background for native preview.
    public func compositePreviewFrame(_ pixelBuffer: CVPixelBuffer, mirrorSelfView: Bool = true) -> CGImage? {
        let snap = currentSnapshot()
        let cfg = snap.config

        var inputCI = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = inputCI.extent
        guard extent.width > 0, extent.height > 0 else { return nil }

        // Cap preview resolution cleanly to 960px wide for silky 30fps SwiftUI updates
        let maxW: CGFloat = 960
        if extent.width > maxW {
            let scale = maxW / extent.width
            inputCI = inputCI.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        let frameBounds = CGRect(origin: .zero, size: inputCI.extent.size)
        inputCI = inputCI.transformed(by: CGAffineTransform(translationX: -inputCI.extent.minX, y: -inputCI.extent.minY))

        let composited: CIImage
        if cfg.mode == .none {
            composited = inputCI
        } else {
            // Run Apple Vision person segmentation on this frame
            let req = VNGeneratePersonSegmentationRequest()
            req.qualityLevel = (cfg.segmentationQuality == .fast) ? .fast : .balanced
            req.outputPixelFormat = kCVPixelFormatType_OneComponent8

            let handler = VNImageRequestHandler(ciImage: inputCI, orientation: .up, options: [:])
            do {
                try handler.perform([req])
            } catch {
                return renderPreviewOutput(inputCI, bounds: frameBounds, mirror: mirrorSelfView)
            }

            guard let maskPB = req.results?.first?.pixelBuffer else {
                return renderPreviewOutput(inputCI, bounds: frameBounds, mirror: mirrorSelfView)
            }

            var maskCI = CIImage(cvPixelBuffer: maskPB)
            let sx = frameBounds.width / max(1, maskCI.extent.width)
            let sy = frameBounds.height / max(1, maskCI.extent.height)
            maskCI = maskCI.transformed(by: CGAffineTransform(scaleX: sx, y: sy))

            let feather = cfg.edgeSoftness * 4.5
            if feather > 0.2 {
                maskCI = maskCI
                    .clampedToExtent()
                    .applyingGaussianBlur(sigma: feather)
                    .cropped(to: frameBounds)
            }

            let backgroundCI: CIImage
            if cfg.mode == .blur {
                let sigma = 6.0 + cfg.blurIntensity * 22.0
                backgroundCI = inputCI
                    .clampedToExtent()
                    .applyingGaussianBlur(sigma: sigma)
                    .cropped(to: frameBounds)
            } else if let bgCG = assetStore.backgroundCGImage(for: cfg, size: frameBounds.size) {
                var bg = CIImage(cgImage: bgCG)
                let scale = max(frameBounds.width / max(1, bg.extent.width), frameBounds.height / max(1, bg.extent.height))
                bg = bg.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                let dx = (frameBounds.width - bg.extent.width) * 0.5
                let dy = (frameBounds.height - bg.extent.height) * 0.5
                bg = bg.transformed(by: CGAffineTransform(translationX: dx, y: dy)).cropped(to: frameBounds)
                if cfg.mirrorBackgroundImage {
                    bg = bg.transformed(by: CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -frameBounds.width, y: 0))
                }
                backgroundCI = bg
            } else {
                backgroundCI = inputCI
                    .clampedToExtent()
                    .applyingGaussianBlur(sigma: 14.0)
                    .cropped(to: frameBounds)
            }

            let blend = CIFilter.blendWithMask()
            blend.inputImage = inputCI
            blend.backgroundImage = backgroundCI
            blend.maskImage = maskCI
            composited = (blend.outputImage ?? inputCI).cropped(to: frameBounds)
        }

        return renderPreviewOutput(composited, bounds: frameBounds, mirror: mirrorSelfView)
    }

    private func renderPreviewOutput(_ image: CIImage, bounds: CGRect, mirror: Bool) -> CGImage? {
        let finalImage: CIImage
        if mirror {
            finalImage = image.transformed(by: CGAffineTransform(scaleX: -1, y: 1).translatedBy(x: -bounds.width, y: 0))
        } else {
            finalImage = image
        }
        return ciContext.createCGImage(finalImage, from: bounds)
    }

    // MARK: - Encoded Background Caching

    private func encodedBackgroundJPEG(config: VideoBackgroundConfig, version: Int) -> String? {
        stateLock.lock()
        if cachedJPEGVersion == version, let existing = cachedJPEGBase64 {
            stateLock.unlock()
            return existing
        }
        stateLock.unlock()

        guard let cg = assetStore.backgroundCGImage(for: config, size: CGSize(width: 1280, height: 720)),
              let data = assetStore.encodeJPEG(cgImage: cg, quality: 0.80) else {
            return nil
        }
        let b64 = data.base64EncodedString()

        stateLock.lock()
        if configVersion == version {
            cachedJPEGVersion = version
            cachedJPEGBase64 = b64
        }
        stateLock.unlock()
        return b64
    }

    private func encodedBackgroundRawRGB(config: VideoBackgroundConfig, version: Int) -> (width: Int, height: Int, base64: String)? {
        stateLock.lock()
        if cachedRGBVersion == version, let existing = cachedRGBPayload {
            stateLock.unlock()
            return existing
        }
        stateLock.unlock()

        let w = 480
        let h = 270
        guard let cg = assetStore.backgroundCGImage(for: config, size: CGSize(width: w, height: h)),
              let rgb = assetStore.encodeRawRGB(cgImage: cg, width: w, height: h) else {
            return nil
        }
        let payload = (width: w, height: h, base64: rgb.base64EncodedString())

        stateLock.lock()
        if configVersion == version {
            cachedRGBVersion = version
            cachedRGBPayload = payload
        }
        stateLock.unlock()
        return payload
    }
}

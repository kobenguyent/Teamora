@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import TeamoraCore

/// Manages a lightweight native `AVCaptureSession` strictly while the Video Call Backgrounds sheet is open,
/// letting the user preview blur, studio scenes, and custom photos in real time before or during meetings.
@MainActor
public final class VideoBackgroundPreviewController: NSObject, ObservableObject {
    @Published public private(set) var previewFrame: CGImage?
    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var cameraPermissionDenied: Bool = false
    @Published public private(set) var availableCameras: [AVCaptureDevice] = []
    @Published public var selectedCameraID: String?

    private let engine: VideoBackgroundEngine
    private let sessionQueue = DispatchQueue(label: "com.kobenguyent.teamora.camera-preview", qos: .userInteractive)
    private let captureSession = AVCaptureSession()
    private var videoOutput: AVCaptureVideoDataOutput?
    private var frameRelay: PreviewFrameRelay?

    public init(engine: VideoBackgroundEngine) {
        self.engine = engine
        super.init()
        refreshCameras()
    }

    public func refreshCameras() {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video,
            position: .unspecified
        )
        availableCameras = discovery.devices
        if selectedCameraID == nil || !availableCameras.contains(where: { $0.uniqueID == selectedCameraID }) {
            selectedCameraID = AVCaptureDevice.default(for: .video)?.uniqueID ?? availableCameras.first?.uniqueID
        }
    }

    public func start() {
        errorMessage = nil
        cameraPermissionDenied = false
        let status = AVCaptureDevice.authorizationStatus(for: .video)

        switch status {
        case .authorized:
            configureAndStartCapture()
        case .notDetermined:
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                if granted {
                    self.configureAndStartCapture()
                } else {
                    self.cameraPermissionDenied = true
                    self.errorMessage = "Camera access is required for live background preview."
                }
            }
        case .denied, .restricted:
            cameraPermissionDenied = true
            errorMessage = "Camera access is currently denied in macOS Privacy & Security."
        @unknown default:
            errorMessage = "Camera unavailable."
        }
    }

    public func switchCamera(to uniqueID: String) {
        selectedCameraID = uniqueID
        if isRunning {
            stop()
            start()
        }
    }

    public func stop() {
        isRunning = false
        let session = captureSession
        sessionQueue.async {
            if session.isRunning {
                session.stopRunning()
            }
            session.beginConfiguration()
            for input in session.inputs {
                session.removeInput(input)
            }
            for output in session.outputs {
                session.removeOutput(output)
            }
            session.commitConfiguration()
        }
    }

    private func configureAndStartCapture() {
        refreshCameras()
        let desiredID = selectedCameraID
        let session = captureSession
        let engine = self.engine

        let relay = PreviewFrameRelay(engine: engine) { [weak self] cgImage in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                self.previewFrame = cgImage
            }
        }
        self.frameRelay = relay

        sessionQueue.async { [weak self] in
            session.beginConfiguration()
            session.sessionPreset = .hd1280x720

            for input in session.inputs {
                session.removeInput(input)
            }
            for output in session.outputs {
                session.removeOutput(output)
            }

            let device: AVCaptureDevice?
            if let desiredID, let found = AVCaptureDevice(uniqueID: desiredID) {
                device = found
            } else {
                device = AVCaptureDevice.default(for: .video)
            }

            guard let camera = device else {
                session.commitConfiguration()
                Task { @MainActor [weak self] in
                    self?.errorMessage = "No camera detected on this Mac."
                    self?.isRunning = false
                }
                return
            }

            do {
                let input = try AVCaptureDeviceInput(device: camera)
                if session.canAddInput(input) {
                    session.addInput(input)
                }

                let output = AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames = true
                output.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
                ]
                let outputQueue = DispatchQueue(label: "com.kobenguyent.teamora.preview-frames", qos: .userInteractive)
                output.setSampleBufferDelegate(relay, queue: outputQueue)

                if session.canAddOutput(output) {
                    session.addOutput(output)
                }

                session.commitConfiguration()
                session.startRunning()

                Task { @MainActor [weak self] in
                    self?.videoOutput = output
                    self?.isRunning = true
                    self?.errorMessage = nil
                }
            } catch {
                session.commitConfiguration()
                Task { @MainActor [weak self] in
                    self?.errorMessage = "Could not start camera preview: \(error.localizedDescription)"
                    self?.isRunning = false
                }
            }
        }
    }
}

private final class PreviewFrameRelay: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let engine: VideoBackgroundEngine
    private let onFrame: @Sendable (CGImage) -> Void
    private var lastFrameTimestamp: CFAbsoluteTime = 0

    init(engine: VideoBackgroundEngine, onFrame: @escaping @Sendable (CGImage) -> Void) {
        self.engine = engine
        self.onFrame = onFrame
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        // Throttle preview cleanly to ~24fps to stay whisper-quiet while rendering
        let now = CFAbsoluteTimeGetCurrent()
        if now - lastFrameTimestamp < 0.040 { return }
        lastFrameTimestamp = now

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        if let rendered = engine.compositePreviewFrame(pixelBuffer, mirrorSelfView: true) {
            onFrame(rendered)
        }
    }
}

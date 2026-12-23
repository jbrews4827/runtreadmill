import SwiftUI
import AVFoundation

#if os(iOS)
import UIKit

enum IOSCameraWarmup {
    static func prepare() {
        IOSCameraSession.shared.prepare()
    }

    static func stop() {
        IOSCameraSession.shared.stop()
    }
}

private final class IOSCameraSession {
    static let shared = IOSCameraSession()

    let session = AVCaptureSession()
    let photoOutput = AVCapturePhotoOutput()
    let sessionQueue = DispatchQueue(label: "runfun.camera.session")

    private var captureDevice: AVCaptureDevice?
    private var isConfigured = false

    func prepare() {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }

        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard self.configureIfNeeded() else { return }
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    func configureIfNeeded() -> Bool {
        if isConfigured {
            return true
        }

        session.beginConfiguration()
        session.sessionPreset = session.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .high

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input),
              session.canAddOutput(photoOutput) else {
            session.commitConfiguration()
            return false
        }

        session.addInput(input)
        session.addOutput(photoOutput)
        captureDevice = device
        session.commitConfiguration()
        applyDefaultZoom(on: device)
        isConfigured = true
        return true
    }

    private func applyDefaultZoom(on device: AVCaptureDevice) {
        do {
            try device.lockForConfiguration()
            let targetZoom: CGFloat = 2.0
            let minZoom = device.minAvailableVideoZoomFactor
            let maxZoom = device.activeFormat.videoMaxZoomFactor
            device.videoZoomFactor = min(max(targetZoom, minZoom), maxZoom)
            device.unlockForConfiguration()
        } catch {
            // Keep the default zoom if the device cannot apply 2x.
        }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    var onCancel: () -> Void

    func makeUIViewController(context: Context) -> IOSCameraViewController {
        let controller = IOSCameraViewController()
        controller.onImage = onImage
        controller.onCancel = onCancel
        return controller
    }

    func updateUIViewController(_ uiViewController: IOSCameraViewController, context: Context) {}
}

final class IOSCameraViewController: UIViewController, AVCapturePhotoCaptureDelegate {
    var onImage: ((UIImage) -> Void)?
    var onCancel: (() -> Void)?

    private let cameraSession = IOSCameraSession.shared
    private var session: AVCaptureSession { cameraSession.session }
    private var photoOutput: AVCapturePhotoOutput { cameraSession.photoOutput }
    private var sessionQueue: DispatchQueue { cameraSession.sessionQueue }
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var isCameraVisible = false
    private let captureButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)
    private let guideOverlay = UIView()
    private let dimLayer = CAShapeLayer()
    private let borderLayer = CAShapeLayer()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureGuideOverlay()
        configureControls()
        observeSessionNotifications()
        attachPreviewIfNeeded()
        IOSCameraWarmup.prepare()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
        updatePreviewOrientation()
        layoutGuideOverlay()
        view.bringSubviewToFront(guideOverlay)
        view.bringSubviewToFront(cancelButton)
        view.bringSubviewToFront(captureButton)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        isCameraVisible = true
        attachPreviewIfNeeded()
        requestCameraAccessAndStart()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isCameraVisible = true
        requestCameraAccessAndStart()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        isCameraVisible = false
        IOSCameraWarmup.stop()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func observeSessionNotifications() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(sessionInterruptionEnded),
            name: AVCaptureSession.interruptionEndedNotification,
            object: session
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(sessionRuntimeError),
            name: AVCaptureSession.runtimeErrorNotification,
            object: session
        )
    }

    @objc private func sessionInterruptionEnded() {
        startSessionIfVisible()
    }

    @objc private func sessionRuntimeError() {
        startSessionIfVisible()
    }

    private func requestCameraAccessAndStart() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startSessionIfVisible()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.startSessionIfVisible()
                    } else {
                        self?.onCancel?()
                    }
                }
            }
        default:
            onCancel?()
        }
    }

    private func startSessionIfVisible() {
        guard isCameraVisible else { return }

        sessionQueue.async { [weak self] in
            guard let self else { return }

            guard self.cameraSession.configureIfNeeded() else {
                DispatchQueue.main.async {
                    self.onCancel?()
                }
                return
            }

            DispatchQueue.main.async {
                self.attachPreviewIfNeeded()
            }

            if !self.session.isRunning {
                self.session.startRunning()
            }

            DispatchQueue.main.async {
                guard self.isCameraVisible else {
                    IOSCameraWarmup.stop()
                    return
                }
                self.attachPreviewIfNeeded()
            }
        }
    }

    private func attachPreviewIfNeeded() {
        if previewLayer == nil {
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.videoGravity = .resizeAspectFill
            view.layer.insertSublayer(preview, at: 0)
            previewLayer = preview
        }

        previewLayer?.frame = view.bounds
        updatePreviewOrientation()
        view.setNeedsLayout()
    }

    private func configureGuideOverlay() {
        guideOverlay.isUserInteractionEnabled = false
        guideOverlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(guideOverlay)

        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = UIColor.black.withAlphaComponent(0.45).cgColor
        guideOverlay.layer.addSublayer(dimLayer)

        borderLayer.fillColor = UIColor.clear.cgColor
        borderLayer.strokeColor = UIColor.white.cgColor
        borderLayer.lineWidth = 3
        guideOverlay.layer.addSublayer(borderLayer)

        NSLayoutConstraint.activate([
            guideOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            guideOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            guideOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            guideOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func layoutGuideOverlay() {
        let guideRect = DistancePhotoGuide.guideRect(in: view.bounds)
        let cornerRadius = DistancePhotoGuide.cornerRadius(for: guideRect.width)
        let guidePath = UIBezierPath(roundedRect: guideRect, cornerRadius: cornerRadius)

        let dimPath = UIBezierPath(rect: view.bounds)
        dimPath.append(guidePath)
        dimLayer.frame = view.bounds
        dimLayer.path = dimPath.cgPath

        borderLayer.frame = view.bounds
        borderLayer.path = guidePath.cgPath
    }

    private func configureControls() {
        cancelButton.setTitle("취소", for: .normal)
        cancelButton.setTitleColor(.white, for: .normal)
        cancelButton.titleLabel?.font = .systemFont(ofSize: 18, weight: .semibold)
        cancelButton.addTarget(self, action: #selector(cancelCapture), for: .touchUpInside)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false

        captureButton.setTitle("사진 찍기", for: .normal)
        captureButton.setTitleColor(.black, for: .normal)
        captureButton.backgroundColor = .white
        captureButton.titleLabel?.font = .systemFont(ofSize: 36, weight: .semibold)
        captureButton.layer.cornerRadius = 48
        captureButton.addTarget(self, action: #selector(capturePhoto), for: .touchUpInside)
        captureButton.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(cancelButton)
        view.addSubview(captureButton)

        NSLayoutConstraint.activate([
            cancelButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 20),
            cancelButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
            captureButton.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            captureButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            captureButton.widthAnchor.constraint(equalToConstant: 280),
            captureButton.heightAnchor.constraint(equalToConstant: 96)
        ])
    }

    private func updatePreviewOrientation() {
        guard let connection = previewLayer?.connection, connection.isVideoOrientationSupported else { return }
        switch view.window?.windowScene?.interfaceOrientation {
        case .landscapeLeft:
            connection.videoOrientation = .landscapeLeft
        case .landscapeRight:
            connection.videoOrientation = .landscapeRight
        case .portraitUpsideDown:
            connection.videoOrientation = .portraitUpsideDown
        default:
            connection.videoOrientation = .portrait
        }
    }

    @objc private func capturePhoto() {
        let settings = AVCapturePhotoSettings()
        if let connection = photoOutput.connection(with: .video), connection.isVideoOrientationSupported {
            connection.videoOrientation = previewLayer?.connection?.videoOrientation ?? .portrait
        }
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    @objc private func cancelCapture() {
        onCancel?()
    }

    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let image = photo.fileDataRepresentation().flatMap(UIImage.init(data:))
        Task { @MainActor in
            if error == nil, let image {
                self.onImage?(image)
            } else {
                self.onCancel?()
            }
        }
    }
}
#elseif os(macOS)
import AppKit

struct CameraPicker: View {
    var onImage: (NSImage) -> Void
    var onCancel: () -> Void

    var body: some View {
        MacCameraCaptureView(onImage: onImage, onCancel: onCancel)
            .frame(minWidth: 480, minHeight: 360)
    }
}

private struct MacCameraCaptureView: NSViewControllerRepresentable {
    var onImage: (NSImage) -> Void
    var onCancel: () -> Void

    func makeNSViewController(context: Context) -> MacCameraViewController {
        let controller = MacCameraViewController()
        controller.onImage = onImage
        controller.onCancel = onCancel
        return controller
    }

    func updateNSViewController(_ nsViewController: MacCameraViewController, context: Context) {}
}

final class MacCameraViewController: NSViewController, AVCapturePhotoCaptureDelegate {
    var onImage: ((NSImage) -> Void)?
    var onCancel: (() -> Void)?

    private let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private let dimLayer = CAShapeLayer()
    private let borderLayer = CAShapeLayer()

    override func loadView() {
        view = NSView()
        view.wantsLayer = true
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        configureGuideOverlay()
        configureControls()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        previewLayer?.frame = view.bounds.insetBy(dx: 0, dy: 72)
        layoutGuideOverlay()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if previewLayer == nil {
            configureSession()
        } else if !session.isRunning {
            session.startRunning()
        }
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        if session.isRunning {
            session.stopRunning()
        }
    }

    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .low

        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input),
              session.canAddOutput(photoOutput) else {
            session.commitConfiguration()
            return
        }

        session.addInput(input)
        session.addOutput(photoOutput)
        session.commitConfiguration()

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        view.layer?.addSublayer(preview)
        previewLayer = preview

        DispatchQueue.global(qos: .userInitiated).async { [session] in
            session.startRunning()
        }
    }

    private func configureGuideOverlay() {
        dimLayer.fillRule = .evenOdd
        dimLayer.fillColor = NSColor.black.withAlphaComponent(0.45).cgColor
        view.layer?.addSublayer(dimLayer)

        borderLayer.fillColor = NSColor.clear.cgColor
        borderLayer.strokeColor = NSColor.white.cgColor
        borderLayer.lineWidth = 3
        view.layer?.addSublayer(borderLayer)
    }

    private func layoutGuideOverlay() {
        let previewBounds = view.bounds.insetBy(dx: 0, dy: 72)
        let guideRect = DistancePhotoGuide.guideRect(in: previewBounds)
        let cornerRadius = DistancePhotoGuide.cornerRadius(for: guideRect.width)
        let guidePath = CGPath(
            roundedRect: guideRect,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )

        let dimPath = CGMutablePath()
        dimPath.addRect(view.bounds)
        dimPath.addPath(guidePath)

        dimLayer.frame = view.bounds
        dimLayer.path = dimPath
        borderLayer.frame = view.bounds
        borderLayer.path = guidePath
    }

    private func configureControls() {
        let captureButton = NSButton(title: "사진 찍기", target: self, action: #selector(capturePhoto))
        captureButton.bezelStyle = .rounded
        captureButton.font = .systemFont(ofSize: 26, weight: .semibold)
        captureButton.translatesAutoresizingMaskIntoConstraints = false

        let cancelButton = NSButton(title: "취소", target: self, action: #selector(cancelCapture))
        cancelButton.bezelStyle = .rounded
        cancelButton.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(captureButton)
        view.addSubview(cancelButton)

        NSLayoutConstraint.activate([
            cancelButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            cancelButton.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12),
            captureButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            captureButton.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12),
            captureButton.widthAnchor.constraint(equalToConstant: 180),
            captureButton.heightAnchor.constraint(equalToConstant: 52)
        ])
    }

    @objc private func capturePhoto() {
        let settings = AVCapturePhotoSettings()
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    @objc private func cancelCapture() {
        onCancel?()
    }

    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let image = photo.fileDataRepresentation().flatMap(NSImage.init(data:))
        Task { @MainActor in
            if error == nil, let image {
                self.onImage?(image)
            } else {
                self.onCancel?()
            }
        }
    }
}
#endif

import AVFoundation
import SwiftUI
import UIKit

/// Optics of the back camera, used to match the overlay to the preview.
struct LensInfo: Equatable {
    /// Field of view across the stream's long side, degrees.
    var longSideFovDeg: Double
    /// Long side ÷ short side of the stream.
    var streamAspect: Double
}

/// Live camera preview only. No photo, movie or video-data output is added to the session, so frames
/// are never saved, analysed or sent anywhere.
final class CameraController: ObservableObject {
    let session = AVCaptureSession()
    @Published private(set) var lens: LensInfo?
    private let queue = DispatchQueue(label: "skytag.camera")
    private var device: AVCaptureDevice?
    private var configured = false

    static var authorized: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .authorized }
    static var undetermined: Bool { AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined }

    static func requestAccess(_ done: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async { done(ok) } }
    }

    func start() {
        queue.async { [weak self] in
            guard let self else { return }
            if !self.configured { self.configure() }
            if self.configured && !self.session.isRunning { self.session.startRunning() }
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    /// Darker preview while sighting the sun or moon, so the disc isn't a washed-out blob.
    func setLowExposure(_ low: Bool) {
        queue.async { [weak self] in
            guard let d = self?.device, (try? d.lockForConfiguration()) != nil else { return }
            d.setExposureTargetBias(low ? d.minExposureTargetBias : 0, completionHandler: nil)
            d.unlockForConfiguration()
        }
    }

    private func configure() {
        guard CameraController.authorized,
              let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: d) else {
            DispatchQueue.main.async { self.lens = nil }
            return
        }
        session.beginConfiguration()
        session.sessionPreset = session.canSetSessionPreset(.photo) ? .photo : .high
        if session.canAddInput(input) { session.addInput(input) }
        session.commitConfiguration()
        device = d
        configured = true

        let fmt = d.activeFormat
        let dims = CMVideoFormatDescriptionGetDimensions(fmt.formatDescription)
        let long = Double(max(dims.width, dims.height)), short = Double(min(dims.width, dims.height))
        var fov = Double(fmt.videoFieldOfView)
        if d.isGeometricDistortionCorrectionEnabled {
            fov = Double(fmt.geometricDistortionCorrectedVideoFieldOfView)
        }
        let info = (fov > 1 && short > 0) ? LensInfo(longSideFovDeg: fov, streamAspect: long / short) : nil
        DispatchQueue.main.async { self.lens = info }
    }
}

/// Shows the session full screen, cropped to fill (like the Android preview's FILL_CENTER).
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.backgroundColor = .black
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

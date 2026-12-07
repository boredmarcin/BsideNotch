@preconcurrency import AVFoundation
import os
import SwiftUI

private let mirrorLog = Logger(subsystem: "com.boredmarcin.BsideNotch", category: "mirror")

/// When the mirror last had the camera, so the camera-in-use colour skips the app's own use.
@MainActor enum MirrorUse {
    static var open = false
    static var closedAt = Date.distantPast

    /// The camera may still report "running" for a moment after the mirror closes.
    static var recent: Bool { open || Date().timeIntervalSince(closedAt) < 3 }
}

/// Round camera preview for the left strip's mirror drawer. The camera runs only while the view is on screen.
struct MirrorView: View {
    let diameter: CGFloat
    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.12))
            if access == .authorized {
                CameraPreview().scaleEffect(x: -1, y: 1)   // mirrored, like a real mirror
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "video.slash.fill").font(.system(size: 22))
                    Text(access == .notDetermined ? "Allow the camera" : "Camera access is off\nin Privacy & Security")
                        .font(.caption2).multilineTextAlignment(.center)
                }
                .foregroundStyle(.white.opacity(0.7))
                .padding(18)
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .onAppear { MirrorUse.open = true; mirrorLog.notice("mirror open, camera access \(access.rawValue)") }
        .onDisappear { MirrorUse.open = false; MirrorUse.closedAt = Date(); mirrorLog.notice("mirror closed") }
        .task {
            guard access == .notDetermined else { return }
            NSApp.activate()
            _ = await AVCaptureDevice.requestAccess(for: .video)
            access = AVCaptureDevice.authorizationStatus(for: .video)
        }
    }
}

/// Live mirrored image from the default camera.
private struct CameraPreview: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let layer = AVCaptureVideoPreviewLayer(session: context.coordinator.session)
        layer.videoGravity = .resizeAspectFill
        view.layer = layer
        context.coordinator.start()
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) { coordinator.stop() }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: @unchecked Sendable {
        let session = AVCaptureSession()
        private let queue = DispatchQueue(label: "BsideNotch.mirror")

        func start() {
            queue.async { [session] in
                guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device) else { return }
                session.beginConfiguration()
                session.sessionPreset = .medium
                if session.canAddInput(input) { session.addInput(input) }
                session.commitConfiguration()
                session.startRunning()   // blocks until the camera is up, so it stays off the main thread
            }
        }

        func stop() {
            queue.async { [session] in session.stopRunning() }
        }
    }
}

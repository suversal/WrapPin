#if os(iOS) && !targetEnvironment(simulator)
import AVKit
import SwiftUI

/// Only shown for a user-initiated refresh. No coordinates are rendered.
struct LocationRefreshGuide: View {
    let session: AccessoryGPSLocationSession
    let stop: () -> Void
    @AppStorage("simulation.refreshSeconds") private var seconds = 15
    @AppStorage("simulation.refreshGuide") private var floating = true
    @State private var video = RefreshVideo()
    @State private var opening = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if session.refreshingServices {
                Text(session.friendlyDiagnosis ?? String(localized: "Target saved for up to 90 seconds. Switch Location Services back on, then return to WrapPin."))
                    .font(.subheadline)
                if floating {
                    GuideSurface(video: video).frame(width: 200, height: 80)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            } else {
                Text(session.friendlyDiagnosis ?? String(localized: "iOS has not switched to the new location yet. Turn Location Services off and back on to clear the system GPS cache."))
                    .font(.subheadline)
            }
            Text(String(format: NSLocalizedString("Settings → Privacy & Security → Location Services. Turn off the main switch for about %lld seconds, then turn it back on.", comment: ""), seconds))
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                if !session.refreshingServices {
                    Button {
                        session.beginServicesRefresh()
                        opening = session.refreshingServices
                    } label: {
                        Label("Refresh Location Services", systemImage: "location.slash.circle.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)

                    Button("Retry") {
                        session.retryVerificationNow()
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button("Verify again") { session.becameActive() }
                        .buttonStyle(.borderedProminent)
                }
                Button("Cancel", action: stop).buttonStyle(.bordered)
            }
        }
        .task(id: session.refreshingServices) {
            guard session.refreshingServices else {
                opening = false
                video.stop()
                return
            }
            opening = true
            if floating { await video.start(session: session, interval: seconds) }
            guard !Task.isCancelled, session.refreshingServices, UIApplication.shared.applicationState == .active else { return }
            await LocationSettingsLink.open()
        }
        .onDisappear { video.stop() }
    }
}

private struct GuideSurface: UIViewRepresentable {
    let video: RefreshVideo
    func makeUIView(context: Context) -> UIView { video.surface }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

@MainActor private final class RefreshVideo: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate,
                                             AVPictureInPictureControllerDelegate {
    final class Surface: UIView {
        override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
        var screen: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
    }

    let surface = Surface()
    private var controller: AVPictureInPictureController?
    private var worker: Task<Void, Never>?
    private var audioActive = false

    func start(session: AccessoryGPSLocationSession, interval: Int) async {
        let pipAvailable = AVPictureInPictureController.isPictureInPictureSupported()
        if pipAvailable {
            let audio = AVAudioSession.sharedInstance()
            do {
                try audio.setCategory(.playback, mode: .default, options: .mixWithOthers)
                try audio.setActive(true)
                audioActive = true
                let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: surface.screen,
                                                                        playbackDelegate: self)
                let pip = AVPictureInPictureController(contentSource: source)
                pip.requiresLinearPlayback = true
                pip.delegate = self
                controller = pip
            } catch { releaseAudio() }
        }
        worker = Task { [weak self, weak session] in
            while !Task.isCancelled, let session, session.refreshingServices {
                if let off = session.servicesOffAt {
                    let left = max(0, interval - Int(off.duration(to: .now).components.seconds))
                    if left > 0 {
                        self?.render(String(localized: "Keep Location Services off"), detail: "\(left) s")
                    } else {
                        self?.render(String(localized: "Turn Location Services on"), detail: String(localized: "Return to WrapPin"))
                    }
                } else {
                    self?.render(String(localized: "Turn Location Services off"), detail: String(localized: "Privacy & Security"))
                }
                do { try await Task.sleep(for: .milliseconds(250)) } catch { break }
            }
            self?.stop()
        }
        guard let controller else { return }
        for _ in 0..<10 {
            if Task.isCancelled || !session.refreshingServices { return }
            if controller.isPictureInPicturePossible {
                controller.startPictureInPicture()
                try? await Task.sleep(for: .milliseconds(420))
                return
            }
            try? await Task.sleep(for: .milliseconds(80))
        }
        releaseAudio()
    }

    func stop() {
        worker?.cancel()
        worker = nil
        controller?.delegate = nil
        controller?.stopPictureInPicture()
        controller = nil
        surface.screen.sampleBufferRenderer.flush()
        releaseAudio()
    }

    private func releaseAudio() {
        guard audioActive else { return }
        audioActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pip: AVPictureInPictureController) {
        Task { @MainActor [weak self] in if self?.controller === pip { self?.releaseAudio() } }
    }

    nonisolated func pictureInPictureController(_ pip: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        Task { @MainActor [weak self] in if self?.controller === pip { self?.releaseAudio() } }
    }

    private func render(_ title: String, detail: String) {
        let renderer = surface.screen.sampleBufferRenderer
        guard renderer.isReadyForMoreMediaData else { return }
        var pixel: CVPixelBuffer?
        let options = [kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary] as CFDictionary
        guard CVPixelBufferCreate(nil, 640, 256, kCVPixelFormatType_32BGRA, options, &pixel) == kCVReturnSuccess,
              let pixel else { return }
        CVPixelBufferLockBaseAddress(pixel, [])
        defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pixel), width: 640, height: 256,
                                  bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixel),
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { return }
        ctx.translateBy(x: 0, y: 256)
        ctx.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(ctx)
        UIColor(red: 0.05, green: 0.12, blue: 0.2, alpha: 1).setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 256))
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        for (index, line) in [title, detail].enumerated() {
            let size: CGFloat = line.count < 8 ? 58 : (line.count > 23 ? 37 : 43)
            (line as NSString).draw(in: CGRect(x: 8, y: 48 + index * 89, width: 624, height: 82),
                withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .semibold),
                                 .foregroundColor: index == 0 ? UIColor.white : UIColor.systemTeal,
                                 .paragraphStyle: style])
        }
        UIGraphicsPopContext()
        var format: CMVideoFormatDescription?
        var sample: CMSampleBuffer?
        var time = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 4),
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixel,
              formatDescriptionOut: &format) == noErr, let format,
              CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixel, formatDescription: format,
              sampleTiming: &time, sampleBufferOut: &sample) == noErr, let sample else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary] {
            attachments.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        renderer.enqueue(sample)
    }

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ pip: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: .positiveInfinity)
    }
    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ pip: AVPictureInPictureController) -> Bool { false }
    nonisolated func pictureInPictureController(_ pip: AVPictureInPictureController, setPlaying playing: Bool) {}
    nonisolated func pictureInPictureController(_ pip: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    nonisolated func pictureInPictureController(_ pip: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) { completionHandler() }
}
#endif

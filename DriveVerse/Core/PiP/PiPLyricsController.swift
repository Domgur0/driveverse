#if os(iOS)
import Foundation
import AVFoundation
import AVKit
import CoreMedia
import UIKit

/// What the Picture-in-Picture window shows for the current playback state.
struct PiPLyricsContent: Equatable {
    let title: String
    let artist: String
    let currentLine: String
    let nextLine: String?
    let translation: String?
    let isPlaying: Bool
    /// Single-line mode: show only the current lyric line.
    let singleLine: Bool

    /// Secondary line: translation when enabled and present, otherwise the
    /// next lyric line. Nil in single-line mode.
    var secondaryLine: String? {
        if singleLine { return nil }
        if let translation, !translation.isEmpty { return translation }
        if let nextLine, !nextLine.isEmpty { return nextLine }
        return nil
    }

    static func make(
        state: NowPlayingState?,
        position: LyricsPosition?,
        showTranslation: Bool,
        singleLine: Bool = false
    ) -> PiPLyricsContent {
        guard let state else {
            return PiPLyricsContent(
                title: "", artist: "",
                currentLine: String(localized: "♪ Waiting for music…", locale: AppLanguage.currentLocale),
                nextLine: nil, translation: nil, isPlaying: false, singleLine: singleLine
            )
        }
        let translation = showTranslation ? position?.currentTranslation : nil
        return PiPLyricsContent(
            title: state.title,
            artist: state.artist,
            currentLine: position?.currentLine ?? "♪ \(state.title)",
            nextLine: position?.nextLine,
            translation: translation,
            isPlaying: state.isPlaying,
            singleLine: singleLine
        )
    }
}

/// Renders `PiPLyricsContent` into a dark, wide 960×192 video frame (5:1, so
/// the PiP window becomes a lyric bar) and wraps it as a `CMSampleBuffer` for
/// `AVSampleBufferDisplayLayer`.
enum PiPLyricsRenderer {
    static let size = CGSize(width: 960, height: 192)

    static func render(_ content: PiPLyricsContent) -> CVPixelBuffer? {
        let width = Int(size.width)
        let height = Int(size.height)
        var pixelBuffer: CVPixelBuffer?
        let attributes: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
            attributes as CFDictionary, &pixelBuffer
        )
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue
            | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(
            data: base, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: colorSpace, bitmapInfo: bitmapInfo
        ) else { return nil }

        // Dark background (matches the Night Drive palette).
        context.setFillColor(UIColor(red: 0x14 / 255, green: 0x14 / 255, blue: 0x16 / 255, alpha: 1).cgColor)
        context.fill(CGRect(origin: .zero, size: size))

        // UIKit's text drawing expects a flipped coordinate space.
        context.saveGState()
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        defer {
            UIGraphicsPopContext()
            context.restoreGState()
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail

        let inset: CGFloat = 48
        let maxWidth = size.width - inset * 2
        let secondaryText = content.secondaryLine ?? ""

        // Bar-style layout: one line per row, font shrinks to fit the width.
        let primarySizes: [CGFloat] = content.singleLine
            ? [72, 64, 56, 48, 40]
            : [60, 54, 48, 42, 36]
        let primaryFont = Self.fittedFont(
            content.currentLine, sizes: primarySizes, weight: .bold, maxWidth: maxWidth
        )
        let secondaryFont = Self.fittedFont(
            secondaryText, sizes: [36, 32, 28, 24], weight: .regular, maxWidth: maxWidth
        )
        let primary = NSAttributedString(string: content.currentLine, attributes: [
            .font: primaryFont,
            .foregroundColor: UIColor.white,
            .paragraphStyle: paragraph,
        ])
        let secondary = NSAttributedString(string: secondaryText, attributes: [
            .font: secondaryFont,
            .foregroundColor: UIColor(white: 1, alpha: 0.72),
            .paragraphStyle: paragraph,
        ])

        let primaryHeight = ceil(primaryFont.lineHeight)
        let secondaryHeight = secondaryText.isEmpty ? 0 : ceil(secondaryFont.lineHeight)
        let spacing: CGFloat = secondaryText.isEmpty ? 0 : 8
        let totalHeight = primaryHeight + spacing + secondaryHeight
        var y = max(0, (size.height - totalHeight) / 2)

        primary.draw(
            with: CGRect(x: inset, y: y, width: maxWidth, height: primaryHeight),
            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
        )
        y += primaryHeight + spacing
        if !secondaryText.isEmpty {
            secondary.draw(
                with: CGRect(x: inset, y: y, width: maxWidth, height: secondaryHeight),
                options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
            )
        }
        return buffer
    }

    /// Largest font in `sizes` whose single-line width fits `maxWidth`.
    private static func fittedFont(
        _ text: String, sizes: [CGFloat], weight: UIFont.Weight, maxWidth: CGFloat
    ) -> UIFont {
        guard !text.isEmpty else {
            return UIFont.systemFont(ofSize: sizes.first ?? 16, weight: weight)
        }
        for size in sizes {
            let font = UIFont.systemFont(ofSize: size, weight: weight)
            let width = (text as NSString).size(withAttributes: [.font: font]).width
            if width <= maxWidth { return font }
        }
        return UIFont.systemFont(ofSize: sizes.last ?? 16, weight: weight)
    }

    static func sampleBuffer(
        from pixelBuffer: CVPixelBuffer,
        presentationTime: CMTime = .zero
    ) -> CMSampleBuffer? {
        var format: CMVideoFormatDescription?
        let formatStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescriptionOut: &format
        )
        guard formatStatus == noErr, let format else { return nil }

        // PiP requires a valid, strictly increasing presentation timestamp;
        // invalid timing makes the layer/PiP show nothing or stay loading.
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: presentationTime,
            decodeTimeStamp: .invalid
        )
        var sample: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer,
            formatDescription: format, sampleTiming: &timing, sampleBufferOut: &sample
        )
        guard status == noErr, let sample else { return nil }

        // Mark the frame to display immediately. (The C dictionary setter is
        // used because CMSampleBufferSetAttachments isn't exposed to Swift.)
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dictionary = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dictionary,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        return sample
    }
}

/// Keeps the audio session active with silent audio so Picture-in-Picture can
/// keep updating while the app is in the background. Mixed with other audio,
/// so it never interrupts the user's music.
final class SilentAudioKeeper {
    private var player: AVAudioPlayer?

    func start() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        guard player == nil else { return }
        guard let data = Self.silentWAV(seconds: 1) else { return }
        let player = try? AVAudioPlayer(data: data)
        player?.numberOfLoops = -1
        player?.volume = 0
        player?.prepareToPlay()
        player?.play()
        self.player = player
    }

    func stop() {
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// 8 kHz mono 16-bit PCM WAV of silence.
    private static func silentWAV(seconds: Int) -> Data? {
        let sampleRate = 8000
        let channels = 1
        let bitsPerSample = 16
        let byteRate = sampleRate * channels * bitsPerSample / 8
        let dataSize = sampleRate * seconds * channels * bitsPerSample / 8
        var data = Data()
        func appendASCII(_ string: String) {
            data.append(contentsOf: Array(string.utf8))
        }
        func appendLE32(_ value: UInt32) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        func appendLE16(_ value: UInt16) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        appendASCII("RIFF")
        appendLE32(UInt32(36 + dataSize))
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendLE32(16)
        appendLE16(1)
        appendLE16(UInt16(channels))
        appendLE32(UInt32(sampleRate))
        appendLE32(UInt32(byteRate))
        appendLE16(UInt16(channels * bitsPerSample / 8))
        appendLE16(UInt16(bitsPerSample))
        appendASCII("data")
        appendLE32(UInt32(dataSize))
        data.append(Data(count: dataSize))
        return data
    }
}

/// Hosts the `AVSampleBufferDisplayLayer` that PiP mirrors. The view sits at
/// the back of the key window (covered by the app's opaque UI) but must be in
/// the hierarchy with a non-zero size for PiP to work.
private final class PiPHostView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var sampleBufferLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}

/// Manages the Picture-in-Picture floating lyrics window.
@MainActor
final class PiPLyricsController: NSObject, AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    private(set) var isActive = false
    var onActiveChanged: ((Bool) -> Void)?
    var onError: ((String) -> Void)?

    private var hostView: PiPHostView?
    private var pipController: AVPictureInPictureController?
    private let audioKeeper = SilentAudioKeeper()
    private var lastContent: PiPLyricsContent?
    private var retryTask: Task<Void, Never>?
    private var frameIndex: Int64 = 0

    /// Returns false only when PiP can't even be attempted (unsupported
    /// device or no window); actual start success arrives via the delegate.
    func start() -> Bool {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            onError?(String(localized: "Picture in Picture isn't supported on this device.", locale: AppLanguage.currentLocale))
            return false
        }
        if pipController != nil { return true }
        guard let window = Self.keyWindow() else {
            onError?(String(localized: "No active window to host Picture in Picture.", locale: AppLanguage.currentLocale))
            return false
        }

        let view = PiPHostView(frame: CGRect(origin: .zero, size: PiPLyricsRenderer.size))
        view.isUserInteractionEnabled = false
        view.sampleBufferLayer.videoGravity = .resizeAspect
        view.sampleBufferLayer.backgroundColor = UIColor.black.cgColor
        view.sampleBufferLayer.isOpaque = true
        window.insertSubview(view, at: 0)
        hostView = view

        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: view.sampleBufferLayer,
            playbackDelegate: self
        )
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        pipController = controller

        // A frame must be on the layer before the system will start PiP.
        enqueue(lastContent ?? PiPLyricsContent.make(state: nil, position: nil, showTranslation: false))
        audioKeeper.start()
        attemptStart(retries: 12)
        return true
    }

    func stop() {
        retryTask?.cancel()
        retryTask = nil
        guard let pipController else {
            finish()
            return
        }
        if pipController.isPictureInPictureActive {
            pipController.stopPictureInPicture() // delegate didStop calls finish()
        } else {
            finish()
        }
    }

    /// Called on every position/lyrics change; only re-renders when the
    /// visible content actually changed.
    func update(_ content: PiPLyricsContent) {
        guard content != lastContent else { return }
        lastContent = content
        enqueue(content)
    }

    // MARK: - Internals

    private func attemptStart(retries: Int) {
        guard let pipController, retries > 0 else { return }
        if pipController.isPictureInPictureActive { return }
        if pipController.isPictureInPicturePossible {
            pipController.startPictureInPicture()
        } else {
            retryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard !Task.isCancelled else { return }
                self?.attemptStart(retries: retries - 1)
            }
        }
    }

    private func enqueue(_ content: PiPLyricsContent) {
        guard let layer = hostView?.sampleBufferLayer else { return }
        guard let buffer = PiPLyricsRenderer.render(content),
              let sample = PiPLyricsRenderer.sampleBuffer(
                  from: buffer,
                  presentationTime: CMTime(value: frameIndex, timescale: 600)
              ) else { return }
        frameIndex += 1
        if layer.sampleBufferRenderer.status == .failed {
            layer.sampleBufferRenderer.flush()
        }
        layer.sampleBufferRenderer.enqueue(sample)
    }

    private func finish() {
        retryTask?.cancel()
        retryTask = nil
        audioKeeper.stop()
        pipController?.delegate = nil
        pipController = nil
        hostView?.removeFromSuperview()
        hostView = nil
        lastContent = nil
        if isActive {
            isActive = false
            onActiveChanged?(false)
        }
    }

    private static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }

    // MARK: - AVPictureInPictureControllerDelegate

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isActive = true
            self.onActiveChanged?(true)
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.finish()
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor in
            self.finish()
            self.onError?(error.localizedDescription)
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        Task { @MainActor in
            completionHandler(true)
        }
    }

    // MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        setPlaying playing: Bool
    ) {
        // Display-only: PiP playback controls never touch the user's music.
    }

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> CMTimeRange {
        // Live content: start at zero with an infinite duration.
        CMTimeRange(start: .zero, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        didTransitionToRenderSize newRenderSize: CMVideoDimensions
    ) {}

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        skipByInterval skipInterval: CMTime,
        completion completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }

    nonisolated func pictureInPictureControllerShouldProhibitBackgroundAudioPlayback(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        false
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(
        _ pictureInPictureController: AVPictureInPictureController
    ) -> Bool {
        false
    }
}

#endif

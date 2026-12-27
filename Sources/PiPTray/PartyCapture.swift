import CoreImage
import os
import ScreenCaptureKit

final class PartyCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    private struct Output {
        var frame: CGImage?
        var stopped = false
    }

    private static let queue = DispatchQueue(label: "FirefoxPiPTray.party.capture", qos: .userInitiated)
    private static let imageContext = CIContext(options: [.cacheIntermediates: false])

    private let output = OSAllocatedUnfairLock(initialState: Output())
    private var stream: SCStream?

    @MainActor
    func start(window: SCWindow) async throws {
        let scale = 640 / max(window.frame.width, window.frame.height, 1)
        let configuration = SCStreamConfiguration()
        configuration.width = max(2, Int((window.frame.width * scale / 2).rounded()) * 2)
        configuration.height = max(2, Int((window.frame.height * scale / 2).rounded()) * 2)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 24)
        configuration.queueDepth = 3
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.scalesToFit = true
        configuration.showsCursor = false
        configuration.capturesAudio = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.ignoreGlobalClipSingleWindow = true

        let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window),
                              configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: Self.queue)
        try await stream.startCapture()
        self.stream = stream
    }

    @MainActor
    func stop() async {
        guard let stream else { return }
        self.stream = nil
        try? await stream.stopCapture()
        try? stream.removeStreamOutput(self, type: .screen)
    }

    func takeFrame() -> CGImage? {
        output.withLock { state in
            defer { state.frame = nil }
            return state.frame
        }
    }

    var hasStopped: Bool { output.withLock { $0.stopped } }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        output.withLock { $0.stopped = true }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer,
                of type: SCStreamOutputType) {
        guard type == .screen, let buffer = sample.imageBuffer,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let value = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: value),
              status == .complete || status == .started else { return }

        let image = CIImage(cvPixelBuffer: buffer)
        guard let frame = Self.imageContext.createCGImage(image, from: image.extent) else { return }
        output.withLock { $0.frame = frame }
    }
}

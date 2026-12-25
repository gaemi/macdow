import Cocoa

/// Captures window images for the switcher and keeps the latest one per window.
///
/// The cached image is shown the moment the switcher opens and replaced when a fresh capture
/// arrives, so opening never waits on a capture. Images are scaled down to tile size before they
/// are kept: a full-size capture of a large window is tens of megabytes.
final class Thumbnails {
    private var cache = [CGWindowID: CGImage]()
    private var inFlight = Set<CGWindowID>()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "macdow.thumbnails"
        queue.maxConcurrentOperationCount = 3
        queue.qualityOfService = .userInitiated
        return queue
    }()

    /// Whether macdow may capture other apps' windows. The answer is fixed for the life of the
    /// process on some macOS versions, so a grant can need a relaunch to show here.
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    func image(for wid: CGWindowID) -> CGImage? { cache[wid] }

    struct Request {
        let wid: CGWindowID
        /// The window's height in points, to decide how dense a capture the thumbnail needs.
        let height: CGFloat
    }

    /// Captures each window off the main thread, in the order given, and calls `update` on the main
    /// thread for every window whose image changed.
    func refresh(_ requests: [Request], fitting pixelSize: CGSize, update: @escaping (CGWindowID) -> Void) {
        for request in requests where inFlight.insert(request.wid).inserted {
            let wid = request.wid
            let fullResolution = request.height < pixelSize.height
            queue.addOperation { [weak self] in
                // The capture is far larger than the thumbnail kept from it; the pool returns that
                // memory as soon as the thumbnail exists instead of when the thread next idles.
                let image = autoreleasepool {
                    Private.captureWindow(wid, fullResolution: fullResolution).map { Self.scaled($0, toFit: pixelSize) }
                }
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.inFlight.remove(wid)
                    guard let image else { return }
                    self.cache[wid] = image
                    update(wid)
                }
            }
        }
    }

    /// Drops the captures that have not started. One that is already running still delivers.
    func cancelPending() {
        queue.cancelAllOperations()
        inFlight.removeAll()
    }

    func prune(keeping alive: Set<CGWindowID>) {
        for wid in cache.keys where !alive.contains(wid) { cache[wid] = nil }
    }

    static func scaled(_ image: CGImage, toFit size: CGSize) -> CGImage {
        let scale = min(size.width / CGFloat(image.width), size.height / CGFloat(image.height))
        guard scale < 1, scale > 0 else { return image }
        let width = max(Int(CGFloat(image.width) * scale), 1)
        let height = max(Int(CGFloat(image.height) * scale), 1)
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: info)
            ?? CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }
}

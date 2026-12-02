import Foundation

/// How a 16:9 exercise clip is framed. Source clips are 1280×720.
/// One layout for every clip: bundled CC0 and Grok use this same fit.
public enum ClipFraming {
    /// 1280×720.
    public static let clipAspect: Double = 16.0 / 9.0

    /// The exercise-detail hero stays a full-bleed 4:3. That box runs under
    /// the status bar, and the 48 pt play control is centred in it. A 16:9
    /// outer box on a 393 pt phone is about 221 pt tall, so that control
    /// would sit under the navigation bar. The 16:9 still is aspect-fit
    /// inside the 4:3 box instead; the sunken bands are the leftover.
    public static let heroOuterAspect: Double = 4.0 / 3.0

    /// `AVPlayerLayer` gravity. Aspect-fit keeps the whole frame.
    /// Aspect-fill is the crop that cut off plates, bar ends and feet.
    public enum VideoGravity: String, Equatable, Sendable {
        case aspectFit = "resizeAspect"
        case aspectFill = "resizeAspectFill"
    }

    public static let videoGravity: VideoGravity = .aspectFit

    /// Uncropped hero still. `frames43/<stem>-hero.jpg` is a 960×720 centre crop.
    public static func heroPoster(stem: String) -> String { "posters/\(stem)-end.jpg" }

    /// Aspect-fit `aspect` inside `width`×`height`, centred.
    /// When the area is taller than the clip (the viewer above the controls),
    /// the frame is exactly as wide as the area and no wider: it is not scaled
    /// past fitting the width, and nothing is cropped off the sides.
    /// A shorter area scales down further so the frame still fits.
    public static func fittedFrame(width: Double, height: Double, aspect: Double = clipAspect) -> ClipFrameLayout {
        let safeW = max(width, 0)
        let safeH = max(height, 0)
        guard aspect > 0 else { return ClipFrameLayout(x: 0, y: 0, width: safeW, height: safeH) }
        let widthFitHeight = safeW / aspect
        if widthFitHeight <= safeH {
            return ClipFrameLayout(x: 0, y: (safeH - widthFitHeight) / 2, width: safeW, height: widthFitHeight)
        }
        let heightFitWidth = safeH * aspect
        return ClipFrameLayout(x: (safeW - heightFitWidth) / 2, y: 0, width: heightFitWidth, height: safeH)
    }
}

/// A fitted video or still rectangle, in the same units as the container.
public struct ClipFrameLayout: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
}

/// Playback speed for one presentation of the clip viewer.
/// A new value is 1×. 0.5× lasts only while that button is selected.
/// `reset()` is what closing the viewer does, and what the next open starts from.
public struct ClipPlayback: Equatable, Sendable {
    public static let normalRate: Float = 1
    public static let halfRate: Float = 0.5

    public private(set) var halfSpeed: Bool

    public init() { halfSpeed = false }

    public var rate: Float { halfSpeed ? Self.halfRate : Self.normalRate }

    public mutating func toggleHalfSpeed() { halfSpeed.toggle() }

    public mutating func reset() { halfSpeed = false }
}

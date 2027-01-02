import Foundation

/// The three things the daily check scores. All of them are things you can change.
/// There is deliberately no overall looks score.
public enum ScoreCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case skin, grooming, posture
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .skin: return "Skin"
        case .grooming: return "Grooming"
        case .posture: return "Posture"
        }
    }

    public var symbol: String {
        switch self {
        case .skin: return "drop"
        case .grooming: return "scissors"
        case .posture: return "figure.stand"
        }
    }
}

/// How a metric is judged.
public enum Reference: Sendable, Equatable {
    /// Compared with your own well-kept baseline. `minSpread` stops tiny day-to-day
    /// noise from looking like a big change when your history is very steady.
    case personal(minSpread: Double)
    /// Compared with a fixed target, for posture angles where "level" is level for everyone.
    case absolute(tolerance: Double, scale: Double)
}

/// Every number the analyzer measures from one photo.
/// Values are only meaningful relative to your own history, except the posture angles.
public enum Metric: String, CaseIterable, Codable, Sendable {
    // Skin
    case redness          // mean CIELAB a* on the cheeks
    case texture          // fine detail (high-pass) on cheeks and forehead: breakouts, flaking
    case spotFraction     // share of small red spots on cheeks and forehead
    case underEyeShadow   // how much darker under the eyes is than the cheeks
    // Grooming
    case beardDensity     // how dark and textured the lower face is versus the cheeks
    case cheekStubble     // detail along the beard line on the outer cheeks
    case browGap          // darkness between the brows versus the forehead
    case hairHeight       // hair above the face, relative to face height
    case hairRoughness    // how uneven the top outline of the hair is
    // Posture
    case shoulderTilt     // degrees from level
    case neckRatio        // visible neck length / shoulder width (shrinks when the head juts forward)
    case faceToShoulder   // face width / shoulder width (grows when the head comes toward the camera)
    case headRoll         // head tilt in degrees

    public var category: ScoreCategory {
        switch self {
        case .redness, .texture, .spotFraction, .underEyeShadow: return .skin
        case .beardDensity, .cheekStubble, .browGap, .hairHeight, .hairRoughness: return .grooming
        case .shoulderTilt, .neckRatio, .faceToShoulder, .headRoll: return .posture
        }
    }

    /// True when a higher number means things have slipped.
    public var higherIsWorse: Bool {
        switch self {
        case .neckRatio: return false
        default: return true
        }
    }

    public var reference: Reference {
        switch self {
        case .redness: return .personal(minSpread: 1.0)
        case .texture: return .personal(minSpread: 0.25)
        case .spotFraction: return .personal(minSpread: 0.004)
        case .underEyeShadow: return .personal(minSpread: 0.02)
        case .beardDensity: return .personal(minSpread: 0.03)
        case .cheekStubble: return .personal(minSpread: 0.08)
        case .browGap: return .personal(minSpread: 0.02)
        case .hairHeight: return .personal(minSpread: 0.03)
        case .hairRoughness: return .personal(minSpread: 0.004)
        case .neckRatio: return .personal(minSpread: 0.03)
        case .faceToShoulder: return .personal(minSpread: 0.02)
        case .shoulderTilt: return .absolute(tolerance: 2.5, scale: 2.0)
        case .headRoll: return .absolute(tolerance: 4.0, scale: 3.0)
        }
    }

    /// How much this metric counts inside its category.
    public var weight: Double {
        switch self {
        case .redness: return 1.0
        case .texture: return 1.0
        case .spotFraction: return 1.0
        case .underEyeShadow: return 0.8
        case .beardDensity: return 1.0
        case .cheekStubble: return 0.7
        case .browGap: return 0.5
        case .hairHeight: return 1.0
        case .hairRoughness: return 0.7
        case .shoulderTilt: return 1.0
        case .neckRatio: return 1.0
        case .faceToShoulder: return 0.8
        case .headRoll: return 0.5
        }
    }

    /// Skin readings move with lighting, so they count for less on a dim photo.
    public var lightingSensitive: Bool { category == .skin || self == .beardDensity || self == .browGap }
}

/// A 2D point in normalized image coordinates, origin at the top-left.
public struct Point2: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

/// A rectangle in normalized image coordinates, origin at the top-left.
public struct Box: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

/// Where on the photo each reading was taken, so the report can mark it up.
/// Photos from before this was added have none.
public struct FaceMarks: Codable, Equatable, Sendable {
    public var faceBox: Box
    /// The patches each reading measured, keyed by `Metric.rawValue`.
    public var regions: [String: [Box]]
    /// Tops of the left and right shoulder, when the shoulders were found.
    public var shoulders: [Point2]?
    public init(faceBox: Box, regions: [String: [Box]] = [:], shoulders: [Point2]? = nil) {
        self.faceBox = faceBox
        self.regions = regions
        self.shoulders = shoulders
    }
    public func boxes(_ metric: Metric) -> [Box] { regions[metric.rawValue] ?? [] }
}

/// Everything measured from one photo.
public struct FaceReading: Codable, Equatable, Sendable {
    /// Apple Vision's face capture quality, 0...1 (sharpness, lighting, pose).
    public var quality: Double
    /// Mean lightness of the cheeks, 0...1.
    public var brightness: Double
    /// Metric values keyed by `Metric.rawValue`. A missing key means it couldn't be measured
    /// (for example shoulders out of frame).
    public var values: [String: Double]
    /// Eye centers, used to line photos up for the timelapse.
    public var leftEye: Point2?
    public var rightEye: Point2?
    /// Where each reading was taken on the photo. Nil on photos from before marks were saved.
    public var marks: FaceMarks?
    /// Face proportions for the face shape reference, keyed by `FaceProportion.rawValue`.
    /// Never scored. Nil on photos from before they were measured.
    public var proportions: [String: Double]?

    public init(quality: Double, brightness: Double, values: [String: Double] = [:],
                leftEye: Point2? = nil, rightEye: Point2? = nil, marks: FaceMarks? = nil,
                proportions: [String: Double]? = nil) {
        self.quality = quality
        self.brightness = brightness
        self.values = values
        self.leftEye = leftEye
        self.rightEye = rightEye
        self.marks = marks
        self.proportions = proportions
    }

    public subscript(_ metric: Metric) -> Double? {
        get { values[metric.rawValue] }
        set { values[metric.rawValue] = newValue }
    }

    /// Dim or blurry photos still get a report, but skin readings count for less
    /// and they don't feed the baseline.
    public var isLowLight: Bool { brightness < 0.28 || quality < 0.3 }
}

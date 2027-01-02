import Foundation

/// Proportions measured from face landmarks, for the face shape reference page.
/// These describe the face; they are never scored and never feed the daily scores or slip notes.
public enum FaceProportion: String, CaseIterable, Codable, Sendable {
    /// Estimated face length (brows to chin, plus an allowance for the forehead) over cheek width.
    case lengthToWidth
    /// Jaw width at mouth level over the widest width at the cheeks.
    case jawToCheek
    /// Brows-to-nose over nose-to-chin.
    case middleToLower
    /// Gap between the eyes over the average eye width.
    case eyeSpacing
    /// How much the left and right sides of the outline differ, as a share of face width.
    case asymmetry

    public var title: String {
        switch self {
        case .lengthToWidth: return "Length to width"
        case .jawToCheek: return "Jaw to cheeks"
        case .middleToLower: return "Middle to lower face"
        case .eyeSpacing: return "Eye spacing"
        case .asymmetry: return "Left and right sides"
        }
    }

    /// What the number describes, in plain words.
    public func describe(_ v: Double) -> String {
        switch self {
        case .lengthToWidth:
            return String(format: "%.2f: estimated face length for every 1 of cheek width. ", v) + (v > 1.55 ? "Over 1.55 counts as a longer face." :
                v < 1.3 ? "Under 1.3 counts as a shorter face, which reads square or round." : "Between 1.3 and 1.55 counts as medium length.")
        case .jawToCheek:
            return String(format: "%.2f. ", v) + (v > 0.9 ? "Your jaw is about as wide as your cheeks." :
                v < 0.78 ? "Your face narrows toward the chin." : "Your jaw is a little narrower than your cheeks.")
        case .middleToLower:
            return String(format: "%.2f. ", v) + (v > 1.1 ? "The middle of your face is longer than the lower part." :
                v < 0.9 ? "The lower part of your face is longer than the middle." : "The middle and lower parts are about even.")
        case .eyeSpacing:
            return String(format: "%.2f eye widths apart.", v)
        case .asymmetry:
            return String(format: "The two sides differ by about %.0f%% of face width. Every face differs a little, and camera angle adds some.", v * 100)
        }
    }
}

public enum FaceShapeKind: String, Sendable, CaseIterable {
    case oval, round, square, oblong, tapered

    public var title: String {
        switch self {
        case .oval: return "Oval"
        case .round: return "Round"
        case .square: return "Square"
        case .oblong: return "Oblong"
        case .tapered: return "Heart"
        }
    }

    public var summary: String {
        switch self {
        case .oval: return "A medium-length face, with the jaw a bit narrower than the cheeks."
        case .round: return "A shorter face, with a softer, narrower jaw."
        case .square: return "A shorter face, with the jaw close to the width of the cheeks."
        case .oblong: return "A longer face, with the jaw close to the width of the cheeks or a little narrower."
        case .tapered: return "Widest at the cheeks, narrowing toward the chin."
        }
    }

    /// Haircuts, beard lines and glasses that tend to suit this shape, from common barber and optician guidance.
    public var haircuts: [String] {
        switch self {
        case .oval: return ["Most cuts work, from short crops to longer textured styles.", "A side part or quiff keeps things balanced."]
        case .round: return ["Height on top with shorter sides, like a quiff or pompadour.", "An angled side part adds length."]
        case .square: return ["Textured crops and side parts keep it sharp.", "Slightly longer, softer tops if you want less angle."]
        case .oblong: return ["Fuller sides and less height on top.", "A fringe or forward crop shortens the look of length."]
        case .tapered: return ["Medium length with some volume at the sides.", "A side-swept fringe balances a wider forehead."]
        }
    }

    public var beard: [String] {
        switch self {
        case .oval: return ["Light stubble to a short full beard all suit; keep the cheek line clean."]
        case .round: return ["A beard a little longer at the chin and shorter on the cheeks adds length.", "Keep the cheek line higher and crisp."]
        case .square: return ["A short boxed beard or stubble follows the jaw.", "Rounding the corners softens the angle if you want."]
        case .oblong: return ["Fuller on the cheeks and shorter at the chin.", "Avoid a long, pointed chin beard, which adds length."]
        case .tapered: return ["A fuller beard around the jaw and chin adds width low down.", "A short, full stubble works well."]
        }
    }

    public var glasses: [String] {
        switch self {
        case .oval: return ["Most frames suit; match the frame width to your face width."]
        case .round: return ["Rectangular or angular frames add definition."]
        case .square: return ["Round or oval frames contrast the angles."]
        case .oblong: return ["Deeper frames with a strong top line, like aviators or tall rectangles."]
        case .tapered: return ["Frames that are wider at the bottom, or light rimless styles."]
        }
    }

    /// Descriptive buckets from the averaged proportions.
    public static func classify(lengthToWidth l: Double, jawToCheek j: Double) -> FaceShapeKind {
        if j < 0.78 { return .tapered }
        if l > 1.55 { return .oblong }
        if l < 1.3 { return j > 0.9 ? .square : .round }
        return j > 0.92 ? .square : .oval
    }
}

/// The face shape reference, averaged over the clearest photos. Still learning until there are enough.
public struct FaceShapeReference: Equatable, Sendable {
    public static let photosNeeded = 5
    public var usablePhotos: Int
    public var averages: [FaceProportion: Double]
    public var kind: FaceShapeKind?
    public var isLearning: Bool { usablePhotos < Self.photosNeeded }

    public static let cautions = [
        "A laptop camera is close to your face, which makes the middle of the face look wider and the edges narrower than they are. Treat these numbers as approximate.",
        "Hair usually covers the forehead, so face length is estimated from brows to chin.",
        "A full beard can change the jaw reading.",
        "This is a reference for choosing cuts and frames. It isn't a score and doesn't change from day to day.",
    ]

    /// Only well-lit, level, sharp photos count.
    public static func usable(_ m: FaceReading) -> Bool {
        guard let p = m.proportions, p[FaceProportion.lengthToWidth.rawValue] != nil,
              p[FaceProportion.jawToCheek.rawValue] != nil else { return false }
        return !m.isLowLight && m.quality >= 0.45 && abs(m[.headRoll] ?? 99) < 3
    }

    public static func from(history: [DayRecord]) -> FaceShapeReference {
        let photos = history.map(\.measurement).filter(usable).suffix(30)
        var averages: [FaceProportion: Double] = [:]
        for p in FaceProportion.allCases {
            let values = photos.compactMap { $0.proportions?[p.rawValue] }.sorted()
            guard !values.isEmpty else { continue }
            averages[p] = values[values.count / 2] // median: one odd photo doesn't move it
        }
        var kind: FaceShapeKind?
        if photos.count >= photosNeeded, let l = averages[.lengthToWidth], let j = averages[.jawToCheek] {
            kind = FaceShapeKind.classify(lengthToWidth: l, jawToCheek: j)
        }
        return FaceShapeReference(usablePhotos: photos.count, averages: averages, kind: kind)
    }
}

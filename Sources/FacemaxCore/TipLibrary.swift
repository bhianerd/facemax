import Foundation

/// Short, practical, kind. Every tip is about something you can do this week.
/// Nothing here comments on face shape, features, weight or build.
public enum TipLibrary {
    /// A deviation at least this big is worth a tip.
    static let tipThreshold = 0.8

    static let tips: [Metric: [String]] = [
        .redness: [
            "Skin looks a little more flushed than usual. A gentle cleanser and skipping hot water on your face tonight can calm it down.",
            "A bit more redness than your usual. Fragrance-free moisturizer and SPF tomorrow morning tend to help it settle.",
        ],
        .texture: [
            "Skin texture is rougher than your usual. Moisturize right after washing, while your skin is still damp.",
            "Your skin looks drier or bumpier than usual. Drinking more water and a plain moisturizer tonight is an easy reset.",
        ],
        .spotFraction: [
            "A few more spots than usual. Keep hands off them, and a dab of benzoyl peroxide or salicylic acid overnight helps.",
            "Some breakouts showing up. Swapping your pillowcase and washing after the gym tends to cut these down.",
        ],
        .underEyeShadow: [
            "Under-eyes look darker than your usual, which usually tracks sleep. An earlier night tonight should show up tomorrow.",
            "More shadow under the eyes than usual. A cold rinse in the morning and a bit more sleep this week both help.",
        ],
        .beardDensity: [
            "Your beard has grown in past your usual length. A quick trim brings it back to how you normally keep it.",
            "Facial hair is fuller than your usual. A trim or shave this week would put it back to your normal look.",
        ],
        .cheekStubble: [
            "The beard line on your cheeks is less crisp than usual. Cleaning up the edges takes two minutes with a trimmer.",
            "Stray hair above your usual beard line. Tidying the cheek line makes the whole beard look kept.",
        ],
        .browGap: [
            "A little growth between the brows. A quick tweeze or trim keeps them looking tidy.",
        ],
        .hairHeight: [
            "Your hair is longer on top than your usual. It might be about time to book a haircut.",
            "Hair has grown out past your usual length. A cut in the next week or two keeps it in shape.",
        ],
        .hairRoughness: [
            "Hair looks less styled than usual today. A bit of product or a quick brush makes a big difference on camera.",
            "Your hair's a bit messier than your usual. Wetting it and styling it for a minute is an easy fix.",
        ],
        .shoulderTilt: [
            "Your shoulders are uneven today. Drop the higher one, and check that your laptop isn't off to one side.",
        ],
        .neckRatio: [
            "Your head is sitting forward of your shoulders. Raise the screen a little and tuck your chin back.",
            "Head-forward posture today. A few chin tucks and setting your laptop on a stand help a lot.",
        ],
        .faceToShoulder: [
            "You're leaning in toward the screen more than usual. Sit back so your ears line up over your shoulders.",
        ],
        .headRoll: [
            "Your head is tilted to one side. Leveling it out also takes strain off your neck.",
        ],
    ]

    static let slipTips: [Metric: String] = [
        .redness: "Redness has been above your usual most of this week. A simpler routine for a few days may let it settle.",
        .texture: "Skin has looked drier or rougher most of this week. Moisturizing every night would turn this around.",
        .spotFraction: "Breakouts have been more frequent this week than your usual.",
        .underEyeShadow: "Under-eyes have been darker most of this week, which often means short sleep.",
        .beardDensity: "Your beard has been past your usual trim for most of this week.",
        .cheekStubble: "The cheek line has been less tidy than usual for most of this week.",
        .browGap: "Brows have been less tidy than usual this week.",
        .hairHeight: "Your hair has been growing past your usual length for a while now. A cut would reset it.",
        .hairRoughness: "Hair has been less styled than usual most days this week.",
        .shoulderTilt: "Shoulders have been uneven most days this week. Your desk setup may be pulling you to one side.",
        .neckRatio: "Your head has been sitting forward most days this week. A laptop stand could help.",
        .faceToShoulder: "You've been leaning in toward the screen most days this week.",
        .headRoll: "Your head has been tilted most days this week.",
    ]

    static func stableIndex(_ key: String, count: Int) -> Int {
        guard count > 1 else { return 0 }
        var hash: UInt64 = 1469598103934665603
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        return Int(hash % UInt64(count))
    }

    public static func pick(day: String, report: DailyReport) -> Tip {
        let candidates = Metric.allCases.compactMap { metric -> (Metric, Double)? in
            guard let d = report.deviation(metric), d >= tipThreshold else { return nil }
            return (metric, d * metric.weight)
        }
        if let best = candidates.max(by: { $0.1 < $1.1 }), let options = tips[best.0] {
            let metric = best.0
            return Tip(category: metric.category, metric: metric,
                       text: options[stableIndex(day + metric.rawValue, count: options.count)])
        }
        if report.lowLight {
            return Tip(category: nil, metric: nil,
                       text: "The light was dim today, so skin readings count for less. Facing a window gives the clearest read.")
        }
        if report.isLearning {
            return Tip(category: nil, metric: nil,
                       text: "Still learning your usual. Same spot and same light each day makes the scores more accurate.")
        }
        let steady = [
            "Everything's at or better than your usual. Keep the routine going.",
            "Right on your usual today. Nothing to fix.",
            "Looking kept. Whatever you're doing this week is working.",
        ]
        return Tip(category: nil, metric: nil, text: steady[stableIndex(day, count: steady.count)])
    }

    /// The tip for one reading, worded the same way all day.
    public static func text(for metric: Metric, day: String) -> String {
        let options = tips[metric] ?? []
        guard !options.isEmpty else { return slipText(for: metric) }
        return options[stableIndex(day + metric.rawValue, count: options.count)]
    }

    public static func slipText(for metric: Metric) -> String {
        slipTips[metric] ?? "This has drifted from your usual this week."
    }

    public static func categorySlipText(for category: ScoreCategory) -> String {
        switch category {
        case .skin: return "Skin scores have been lower this week than your usual. A few nights of the basics (wash, moisturize, sleep) usually brings them back."
        case .grooming: return "Grooming has drifted this week compared with your usual. A trim and a tidy-up this weekend would reset it."
        case .posture: return "Posture has been slipping this week. A quick look at your desk and screen height may help."
        }
    }
}

import Foundation

/// How the cover of a weekly challenge is drawn. The app draws the picture
/// itself; only these choices are stored with the challenge.
struct OfficialWeeklyCoverRecipe: Equatable {
    static let palettes = ["sage", "ocean", "amber", "violet", "rose", "slate"]
    static let scenes = ["coast", "forest", "city", "track", "mountain", "studio"]
    static let lights = ["sunrise", "daylight", "golden_hour", "dusk"]
    static let motifs = ["route", "waves", "steps", "pulse", "streak", "group"]
    static let energies = ["calm", "steady", "energetic"]
    static let variants = 1...4

    let palette: String
    let scene: String
    let light: String
    let motif: String
    let energy: String
    let variant: Int

    init(palette: String, scene: String, light: String, motif: String, energy: String, variant: Int) {
        self.palette = palette
        self.scene = scene
        self.light = light
        self.motif = motif
        self.energy = energy
        self.variant = variant
    }

    init?(asset: String) {
        guard
            let components = URLComponents(string: asset),
            components.scheme == "athlth-cover",
            components.host == "v1"
        else {
            return nil
        }

        let values = Dictionary(
            (components.queryItems ?? []).map { ($0.name, $0.value ?? "") },
            uniquingKeysWith: { first, _ in first }
        )

        palette = values["palette"] ?? "sage"
        scene = values["scene"] ?? "mountain"
        light = values["light"] ?? "daylight"
        motif = values["motif"] ?? "route"
        energy = values["energy"] ?? "steady"
        variant = Int(values["variant"] ?? "1") ?? 1
    }

    /// The form that is stored with the challenge.
    var asset: String {
        "athlth-cover://v1?palette=\(palette)&scene=\(scene)&light=\(light)&motif=\(motif)&energy=\(energy)&variant=\(variant)"
    }

    /// Used as it is when Apple AI is not available on the phone.
    static func standard(for kind: OfficialRunningChallengeKind) -> Self {
        switch kind {
        case .distance:
            return Self(palette: "sage", scene: "coast", light: "daylight", motif: "route", energy: "energetic", variant: 1)
        case .sessions:
            return Self(palette: "violet", scene: "track", light: "daylight", motif: "group", energy: "energetic", variant: 2)
        case .minutes:
            return Self(palette: "ocean", scene: "coast", light: "golden_hour", motif: "pulse", energy: "steady", variant: 3)
        case .streak:
            return Self(palette: "amber", scene: "forest", light: "sunrise", motif: "streak", energy: "steady", variant: 4)
        }
    }

    /// Anything the app cannot draw is replaced by the standard choice.
    func applying(_ choice: OfficialWeeklyCoverChoice) -> Self {
        func pick(_ value: String?, _ allowed: [String], _ standard: String) -> String {
            guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                .replacingOccurrences(of: " ", with: "_"), allowed.contains(value) else { return standard }
            return value
        }
        return Self(
            palette: pick(choice.palette, Self.palettes, palette),
            scene: pick(choice.scene, Self.scenes, scene),
            light: pick(choice.light, Self.lights, light),
            motif: pick(choice.motif, Self.motifs, motif),
            energy: pick(choice.energy, Self.energies, energy),
            variant: choice.variant.flatMap { Self.variants.contains($0) ? $0 : nil } ?? variant
        )
    }
}

/// What Apple AI suggested, before it is checked.
struct OfficialWeeklyCoverChoice: Equatable, Sendable {
    var palette: String?
    var scene: String?
    var light: String?
    var motif: String?
    var energy: String?
    var variant: Int?
}

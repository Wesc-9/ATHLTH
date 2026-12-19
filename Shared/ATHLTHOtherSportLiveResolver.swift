import Foundation
import SwiftUI

/// Avoid invented distance, repetitions or stroke rate on unsupported sports.
/// Only cycling is distance-first when the workout source has a valid measure.
enum ATHLTHOtherSportLiveFocus: Equatable {
    case measuredDistance
    case elapsed
}

enum ATHLTHOtherSportLiveResolver {
    static func resolve(
        kind: WatchWorkoutKind,
        distanceMeters: Double
    ) -> ATHLTHOtherSportLiveFocus {
        switch kind {
        case .cycling:
            if distanceMeters.isFinite && distanceMeters > 0 {
                return .measuredDistance
            }
            return .elapsed
        case .running, .walking, .strength, .hiit, .functional,
             .rowing, .stairClimbing, .yoga, .other:
            return .elapsed
        }
    }
}

enum ATHLTHSportCategory: String, CaseIterable, Identifiable, Codable {
    case football, cageball, futsal, handball, basketball, volleyball, tennis, padel, badminton, squash, floorball, hockey, golf, climbing, martialArts, other
    var id: String { rawValue }

    var title: String {
        switch self {
        case .football: return tr("Football", "Fotball")
        case .cageball: return "Cageball"
        case .futsal: return "Futsal"
        case .handball: return tr("Handball", "Håndball")
        case .basketball: return "Basketball"
        case .volleyball: return "Volleyball"
        case .tennis: return "Tennis"
        case .padel: return "Padel"
        case .badminton: return "Badminton"
        case .squash: return "Squash"
        case .floorball: return tr("Floorball", "Innebandy")
        case .hockey: return tr("Hockey", "Hockey")
        case .golf: return "Golf"
        case .climbing: return tr("Climbing", "Klatring")
        case .martialArts: return tr("Martial arts", "Kampsport")
        case .other: return tr("Other sports", "Annen idrett")
        }
    }
    var systemImage: String {
        switch self {
        case .football, .cageball, .futsal: return "soccerball"
        case .handball: return "figure.handball"
        case .basketball: return "basketball.fill"
        case .volleyball: return "volleyball.fill"
        case .tennis, .padel, .badminton, .squash: return "tennis.racket"
        case .floorball, .hockey: return "hockey.puck.fill"
        case .golf: return "figure.golf"
        case .climbing: return "figure.climbing"
        case .martialArts: return "figure.martial.arts"
        case .other: return "sportscourt.fill"
        }
    }
    private func tr(_ en: String, _ no: String) -> String {
        ATHLTHLocalization.choose(english: en, norwegian: no)
    }

    static func isSport(metadata: [String: String]?) -> Bool {
        let kind = metadata?["kind"]?.lowercased() ?? ""
        let subtype = metadata?["activity_subtype"]?.lowercased() ?? ""
        return ["sports", "sport", "idrett", "play"].contains(kind) ||
            ["sports", "sport", "idrett", "play"].contains(subtype) ||
            metadata?["sport_category"].flatMap(Self.init(rawValue:)) != nil ||
            specificName(metadata?["sport_name"]) != nil
    }

    private static func specificName(_ value: String?) -> String? {
        guard let name = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty, !isGenericTitle(name) else { return nil }
        if let category = allCases.first(where: { $0.rawValue.caseInsensitiveCompare(name) == .orderedSame }) {
            return category.title
        }
        return name
    }

    static func isGenericTitle(_ title: String) -> Bool {
        ["", "workout", "workout completed", "other", "other completed", "other workout",
         "sports", "sport", "sports session", "sports workout", "sports completed", "play",
         "idrett", "idrettsøkt", "generell idrett", "økt", "trening", "fri trening", "free training"]
            .contains(title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    static func title(from metadata: [String: String]?) -> String {
        metadata?["sport_category"].flatMap(Self.init(rawValue:))?.title ??
            specificName(metadata?["sport_name"]) ??
            ATHLTHLocalization.choose(english: "Sports", norwegian: "Idrett")
    }

    static func feedTitle(_ title: String, metadata: [String: String]?) -> String {
        guard isSport(metadata: metadata) else { return title }
        if let custom = metadata?["custom_workout_title"], !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return custom }
        if metadata?["sport_category"].flatMap(Self.init(rawValue:)) != nil || specificName(metadata?["sport_name"]) != nil {
            return Self.title(from: metadata)
        }
        return isGenericTitle(title) ? Self.title(from: metadata) : title
    }
}

struct ATHLTHSportTimerPanel: View {
    let category: ATHLTHSportCategory
    let elapsedText: String
    let status: String
    var paused = false
    var compact = false

    private var gold: Color { Color(red: 0.91, green: 0.78, blue: 0.54) }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 18) {
            HStack(spacing: 6) {
                Image(systemName: category.systemImage)
                    .foregroundStyle(gold)
                Text(category.title)
                    .lineLimit(2)
                Spacer(minLength: 0)
                Circle().fill(paused ? Color.orange : gold)
                    .frame(width: compact ? 6 : 8, height: compact ? 6 : 8)
                    .accessibilityHidden(true)
            }
            .font(compact ? .subheadline.weight(.semibold) : .title2.weight(.semibold))
            Divider().overlay(Color.white.opacity(0.18))
            VStack(alignment: .leading, spacing: 4) {
                Text(ATHLTHLocalization.choose(english: "Workout time", norwegian: "Økttid"))
                    .font(compact ? .caption2 : .subheadline)
                    .foregroundStyle(Color.white.opacity(0.74))
                Text(elapsedText)
                    .font(.system(size: compact ? 39 : 70, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.48)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(status)
                    .font(compact ? .caption2.weight(.medium) : .subheadline.weight(.medium))
                    .foregroundStyle(paused ? Color.orange : gold)
            }
        }
        .foregroundStyle(.white)
        .padding(compact ? 11 : 21)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: compact ? 18 : 26)
                .fill(LinearGradient(colors: [Color(red: 0.12, green: 0.19, blue: 0.27),
                                              Color(red: 0.045, green: 0.08, blue: 0.13)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay {
            RoundedRectangle(cornerRadius: compact ? 18 : 26)
                .strokeBorder(gold.opacity(0.35), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }
}

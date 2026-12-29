import Foundation

/// Ready-made weekly challenges for clubs. They are about doing something
/// together and are not the ones ATHLTH uses for the whole community.
struct ATHLTHClubWeeklySuggestion: Identifiable, Hashable {
    enum Category: String, CaseIterable, Identifiable {
        case season, together, easy, running, walking, cycling, strength

        var id: String { rawValue }
        var title: String {
            switch self {
            case .season: ATHLTHLocalization.choose(english: "In season", norwegian: "Akkurat nå")
            case .together: ATHLTHLocalization.choose(english: "Together", norwegian: "Sammen")
            case .easy: ATHLTHLocalization.choose(english: "Easy start", norwegian: "Lavterskel")
            case .running: ATHLTHLocalization.choose(english: "Running", norwegian: "Løping")
            case .walking: ATHLTHLocalization.choose(english: "Walking", norwegian: "Gåtur")
            case .cycling: ATHLTHLocalization.choose(english: "Cycling", norwegian: "Sykling")
            case .strength: ATHLTHLocalization.choose(english: "Strength", norwegian: "Styrke")
            }
        }
        var symbol: String {
            switch self {
            case .season: "sparkles"
            case .together: "person.3.fill"
            case .easy: "leaf.fill"
            case .running: "figure.run"
            case .walking: "figure.walk"
            case .cycling: "bicycle"
            case .strength: "dumbbell.fill"
            }
        }
    }

    let id: String
    let category: Category
    let english: String
    let norwegian: String
    let englishText: String
    let norwegianText: String
    let metric: CommunityGroupChallengeMetric
    let activity: String?
    /// What one member usually manages in a week.
    let perMember: Double
    let artwork: ATHLTHStandardArtwork
    /// Only offered in these months. Empty means all year.
    var months: Set<Int> = []
    /// The goal is always a whole number of these, such as marathons.
    var whole: Double?
    /// The idea is about one shared goal, so it is not offered to each member.
    var sharedOnly = false

    var title: String { ATHLTHLocalization.choose(english: english, norwegian: norwegian) }
    var text: String { ATHLTHLocalization.choose(english: englishText, norwegian: norwegianText) }

    func item(people: Int, individual: Bool = false) -> ATHLTHClubWeeklyItem {
        ATHLTHClubWeeklyItem(
            suggestion: id, title: title, summary: text, metric: metric,
            target: target(people: individual ? 1 : people),
            activity: activity, image: artwork.reference, individual: individual ? true : nil)
    }

    private func target(people: Int) -> Double {
        guard let whole else {
            return ATHLTHClubWeeklyGoal.target(perMember: perMember, people: people, metric: metric)
        }
        return max((perMember * Double(max(people, 1)) / whole).rounded(), 1) * whole
    }

    func isInSeason(_ month: Int) -> Bool { months.isEmpty || months.contains(month) }

    static func available(month: Int, individual: Bool = false) -> [Self] {
        all.filter { $0.isInSeason(month) && !(individual && $0.sharedOnly) }
    }

    /// A varied list for the coming weeks: never the same kind twice in a row,
    /// and never one that is already in the plan.
    static func series(starts: [Date], people: Int, already: [ATHLTHClubWeeklyItem],
                       individual: Bool = false, calendar: Calendar = .current) -> [ATHLTHClubWeeklyItem] {
        var used = Set(already.compactMap(\.suggestion))
        var last = already.last?.suggestion.flatMap { id in all.first { $0.id == id }?.category }
        var turn = Category.allCases.firstIndex { $0 == last }.map { $0 + 1 } ?? 0
        var result: [ATHLTHClubWeeklyItem] = []
        for start in starts {
            let choices = available(month: calendar.component(.month, from: start), individual: individual)
                .filter { !used.contains($0.id) }
            let order = (0..<Category.allCases.count).map { Category.allCases[(turn + $0) % Category.allCases.count] }
            let pick = order.lazy.filter { $0 != last }.compactMap { category in
                choices.first { $0.category == category }
            }.first ?? choices.first
            guard let pick else { break }
            used.insert(pick.id)
            last = pick.category
            turn = (Category.allCases.firstIndex(of: pick.category) ?? 0) + 1
            result.append(pick.item(people: people, individual: individual))
        }
        return result
    }

    static let all: [Self] = [
        // In season
        .init(id: "reflex-week", category: .season, english: "Light Up the Dark", norwegian: "Refleksuka",
              englishText: "Put a reflector on and get out there, however dark it is.",
              norwegianText: "Refleks på og ut i mørket. Tell alle øktene dere får til.",
              metric: .workouts, activity: nil, perMember: 3, artwork: .walking, months: [11, 12, 1]),
        .init(id: "january-job", category: .season, english: "The January Shift", norwegian: "Januarjobben",
              englishText: "The year starts here. Every active minute counts.",
              norwegianText: "Året starter her. Hvert aktive minutt teller.",
              metric: .activeMinutes, activity: nil, perMember: 120, artwork: .progress, months: [1, 2]),
        .init(id: "spring-air", category: .season, english: "Spring in the Air", norwegian: "Vår i lufta",
              englishText: "Walk the winter out of your legs and collect kilometres together.",
              norwegianText: "Gå vinteren ut av beina og samle kilometer sammen.",
              metric: .distanceKM, activity: "walking", perMember: 10, artwork: .endurance, months: [3, 4, 5]),
        .init(id: "summer-legs", category: .season, english: "Summer Legs", norwegian: "Sommerbeina",
              englishText: "Run, walk or ride wherever summer takes you.",
              norwegianText: "Løp, gå eller sykle der sommeren tar deg.",
              metric: .distanceKM, activity: nil, perMember: 20, artwork: .adventure, months: [6, 7, 8]),
        .init(id: "autumn-layers", category: .season, english: "Autumn Layers", norwegian: "Høstjakka på",
              englishText: "Clear air and clear heads. Collect active minutes before winter comes.",
              norwegianText: "Klar luft og klart hode. Samle aktive minutter før vinteren kommer.",
              metric: .activeMinutes, activity: nil, perMember: 120, artwork: .mountain, months: [9, 10]),
        // Together
        .init(id: "relay-baton", category: .together, english: "Pass the Baton", norwegian: "Stafettpinnen",
              englishText: "Every workout passes the baton on. How far does the club get in a week?",
              norwegianText: "Hver økt sender pinnen videre. Hvor langt kommer klubben på en uke?",
              metric: .workouts, activity: nil, perMember: 3, artwork: .running, sharedOnly: true),
        .init(id: "all-hands", category: .together, english: "All Hands", norwegian: "Dugnaden",
              englishText: "Everyone does their bit. Every active minute counts, whatever you do.",
              norwegianText: "Alle tar i et tak. Hvert aktive minutt teller, uansett hva dere trener.",
              metric: .activeMinutes, activity: nil, perMember: 150, artwork: .endurance),
        .init(id: "whole-team", category: .together, english: "The Whole Team Is In", norwegian: "Hele laget på banen",
              englishText: "Bring someone who has not trained for a while. Two workouts each gets you there.",
              norwegianText: "Dra med deg en som ikke har trent på en stund. To økter hver, så er dere i mål.",
              metric: .workouts, activity: nil, perMember: 2, artwork: .adventure),
        .init(id: "one-pot", category: .together, english: "All in One Pot", norwegian: "Felles pott",
              englishText: "Run, walk or ride. All kilometres go in the same pot.",
              norwegianText: "Løp, gå eller sykle. Alle kilometer går i samme pott.",
              metric: .distanceKM, activity: nil, perMember: 25, artwork: .mountain, sharedOnly: true),
        .init(id: "derby-week", category: .together, english: "Derby Week", norwegian: "Derbyuka",
              englishText: "One week where everyone gives a little extra. Cheer each other on in the chat.",
              norwegianText: "En uke der alle gir litt ekstra. Hei på hverandre i chatten.",
              metric: .workouts, activity: nil, perMember: 4, artwork: .sprint),
        // Easy start
        .init(id: "doorstep", category: .easy, english: "Past the Doorstep", norwegian: "Dørstokkmila",
              englishText: "The first workout is the longest one. One each is all it takes.",
              norwegianText: "Den første økta er den lengste. Én hver er alt som skal til.",
              metric: .workouts, activity: nil, perMember: 1, artwork: .progress),
        .init(id: "three-quarters", category: .easy, english: "Three Quarters", norwegian: "Tre kvarter",
              englishText: "45 minutes each, split into as many small workouts as you like.",
              norwegianText: "45 minutter hver, delt på så mange små økter dere vil.",
              metric: .activeMinutes, activity: nil, perMember: 45, artwork: .consistency),
        .init(id: "talking-pace", category: .easy, english: "Talking Pace", norwegian: "Snakketempo",
              englishText: "A gentle week. Keep it so easy that you can talk all the way.",
              norwegianText: "En rolig uke. Hold det så lett at dere kan prate hele veien.",
              metric: .activeMinutes, activity: nil, perMember: 60, artwork: .relax),
        // Running
        .init(id: "shared-marathon", category: .running, english: "Marathon for Four", norwegian: "Maraton på fire",
              englishText: "Four runners share a marathon distance. How many can the club put together?",
              norwegianText: "Fire løpere deler en maratondistanse. Hvor mange får klubben til?",
              metric: .distanceKM, activity: "running", perMember: 10.55, artwork: .running, whole: 42.2, sharedOnly: true),
        .init(id: "out-the-door", category: .running, english: "Shoes On", norwegian: "Skoene på",
              englishText: "Short runs count as much as long ones. Two each is a good week.",
              norwegianText: "Korte løpeturer teller like mye som lange. To hver er en fin uke.",
              metric: .workouts, activity: "running", perMember: 2, artwork: .sprint),
        .init(id: "running-clock", category: .running, english: "Against the Clock", norwegian: "Klokka går",
              englishText: "Pace does not matter, only the minutes you spend running.",
              norwegianText: "Farten betyr ingenting, bare minuttene dere løper.",
              metric: .activeMinutes, activity: "running", perMember: 60, artwork: .endurance),
        // Walking
        .init(id: "coffee-walk", category: .walking, english: "The Coffee Walk", norwegian: "Kaffeturen",
              englishText: "Bring your cup and go for a walk, together if you can.",
              norwegianText: "Ta med koppen og gå en tur, gjerne sammen.",
              metric: .workouts, activity: "walking", perMember: 2, artwork: .adventure),
        .init(id: "happy-trails", category: .walking, english: "Happy Trails", norwegian: "På tur, aldri sur",
              englishText: "Collect walking kilometres in woods, towns and mountains.",
              norwegianText: "Samle turkilometer i skog, by og fjell.",
              metric: .distanceKM, activity: "walking", perMember: 10, artwork: .walking),
        .init(id: "evening-air", category: .walking, english: "Evening Air", norwegian: "Kveldslufta",
              englishText: "A walk after dinner is enough. Count the minutes, not the kilometres.",
              norwegianText: "En tur etter middag holder. Tell minuttene, ikke kilometerne.",
              metric: .activeMinutes, activity: "walking", perMember: 90, artwork: .relax),
        // Cycling
        .init(id: "bike-train", category: .cycling, english: "The Bike Train", norwegian: "Sykkeltoget",
              englishText: "Hop on. Every kilometre by bike pulls the train along.",
              norwegianText: "Heng dere på. Hver kilometer på sykkel drar toget videre.",
              metric: .distanceKM, activity: "cycling", perMember: 40, artwork: .mountain, sharedOnly: true),
        .init(id: "two-wheels", category: .cycling, english: "Two Wheels, One Club", norwegian: "To hjul, én klubb",
              englishText: "To work, on the trainer or a long ride: every ride counts.",
              norwegianText: "Til jobb, på rulla eller på langtur: alle turer teller.",
              metric: .workouts, activity: "cycling", perMember: 2, artwork: .event),
        .init(id: "saddle-time", category: .cycling, english: "Saddle Time", norwegian: "Tid i setet",
              englishText: "Two hours each on the bike, split any way you like.",
              norwegianText: "To timer hver på sykkelen, delt opp som dere vil.",
              metric: .activeMinutes, activity: "cycling", perMember: 120, artwork: .progress),
        // Strength
        .init(id: "elephant", category: .strength, english: "An Elephant Each", norwegian: "En elefant hver",
              englishText: "Five tonnes each, about what an elephant weighs. Sets, reps and kilos all add up.",
              norwegianText: "Fem tonn hver, omtrent det en elefant veier. Alle sett og kilo legges sammen.",
              metric: .strengthVolume, activity: "strength", perMember: 5_000, artwork: .strength),
        .init(id: "rep-bank", category: .strength, english: "The Rep Bank", norwegian: "Repetisjonsbanken",
              englishText: "Every repetition goes in the bank, light or heavy.",
              norwegianText: "Hver repetisjon settes i banken, lett eller tung.",
              metric: .strengthReps, activity: "strength", perMember: 250, artwork: .recovery),
        .init(id: "iron-duty", category: .strength, english: "Iron Duty", norwegian: "Jernvakta",
              englishText: "Two strength workouts each. Pick your own exercises.",
              norwegianText: "To styrkeøkter hver. Velg øvelsene selv.",
              metric: .workouts, activity: "strength", perMember: 2, artwork: .consistency)
    ]
}

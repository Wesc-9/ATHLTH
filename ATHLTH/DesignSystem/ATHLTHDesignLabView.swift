import SwiftUI
import Charts

/// Owner-only visual playground. All values are fictional, in-memory samples.
/// No workout engine, HealthKit, social, AI, or persistence dependencies.
struct ATHLTHDesignLabView: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var category: LabCategory = .all
    @State private var query = ""
    @State private var favorites: Set<LabExample> = []
    @State private var favoritesOnly = false

    private var examples: [LabExample] {
        LabExample.allCases.filter { example in
            (category == .all || example.category == category)
                && (!favoritesOnly || favorites.contains(example))
                && (query.isEmpty || example.rawValue.localizedStandardContains(query))
        }
    }

    var body: some View {
        Group {
            if session.signedIn && session.currentRole == .owner {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        introduction
                        premiumFoundation
                        filters
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)], spacing: 16) {
                            ForEach(examples) { example in
                                LabSpecimen(example: example, isFavorite: favorites.contains(example)) {
                                    if favorites.contains(example) {
                                        favorites.remove(example)
                                    } else {
                                        favorites.insert(example)
                                    }
                                }
                            }
                        }
                        if examples.isEmpty {
                            ContentUnavailableView("Ingen treff", systemImage: "magnifyingglass", description: Text("Prøv et annet søk eller filter."))
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: 1100)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
            } else {
                ContentUnavailableView("Ingen tilgang", systemImage: "lock")
            }
        }
        .background(ATHLTHTheme.canvasTop.ignoresSafeArea())
        .foregroundStyle(ATHLTHTheme.primaryText)
        .navigationTitle("Design Lab")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .tint(ATHLTHTheme.planGoldInk)
        .onChange(of: session.currentRole) { _, role in
            if role != .owner { dismiss() }
        }
        .onChange(of: session.signedIn) { _, signedIn in
            if !signedIn { dismiss() }
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("A T H L T H   /   S T U D I O")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ATHLTHTheme.planGoldInk)
            Text("Design Lab")
                .font(.system(.largeTitle, design: .serif).weight(.regular))
            Text("Utforsk \(LabExample.allCases.count) designmønstre. Trykk, dra og utvid kortene. Alt er eksempeldata.")
                .font(.subheadline)
                .foregroundStyle(ATHLTHTheme.mutedText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }

    /// Actual production chrome, with fictional content only.
    private var premiumFoundation: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Premium · grunnstandard").font(.title2.weight(.semibold))
            Text("Felles kort, kontrast og visuell prioritet på tvers av appen.")
                .font(.caption).foregroundStyle(ATHLTHTheme.secondaryText)
            VStack(alignment: .leading, spacing: 10) {
                Text("NESTE ØKT").font(.caption2.weight(.semibold))
                Text("Overkropp").font(.system(.title, design: .serif))
                Text("7 øvelser · 55 min").font(.subheadline)
                Text("Start trening")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(ATHLTHTheme.featuredActionInk)
                    .background(ATHLTHTheme.featuredActionFill, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityLabel("Eksempel på startknapp")
            }.foregroundStyle(ATHLTHTheme.featuredText)
                .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .athlthPremiumSurface(.featured)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 10) { foundationMetric; foundationSelected }
                VStack(spacing: 10) { foundationMetric; foundationSelected }
            }
        }
    }

    private var foundationMetric: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("UKENS ØKTER").font(.caption2.weight(.medium))
                .foregroundStyle(ATHLTHTheme.secondaryText)
            Text("4 / 5").font(.title.monospacedDigit().weight(.semibold))
            ProgressView(value: 0.8).tint(ATHLTHTheme.premiumGold)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .athlthPremiumSurface(.compact)
    }

    private var foundationSelected: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Valgt", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(ATHLTHTheme.planGoldInk)
            Text("Tren sammen").font(.headline)
            Text("Tydelig valg uten farget kortbakgrunn").font(.caption)
                .foregroundStyle(ATHLTHTheme.secondaryText)
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .athlthPremiumSurface(.selected)
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("Søk etter design", text: $query)
                Button {
                    favoritesOnly.toggle()
                } label: {
                    Image(systemName: favoritesOnly ? "heart.fill" : "heart")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Vis favoritter")
                .accessibilityAddTraits(favoritesOnly ? .isSelected : [])
            }
            .padding(.horizontal, 14)
            .background(.white, in: RoundedRectangle(cornerRadius: 18))
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(LabCategory.allCases) { item in
                        Button {
                            category = item
                        } label: {
                            Text(item.rawValue)
                                .font(.subheadline.weight(category == item ? .semibold : .regular))
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .background(category == item ? ATHLTHTheme.planPaleGold : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(category == item ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}

private enum LabCategory: String, CaseIterable, Identifiable {
    case all = "Alle", cards = "Kort", controls = "Kontroller", motion = "Animasjon"
    case data = "Treningsdata", navigation = "Navigasjon", coach = "Coach", materials = "Materialer"
    var id: Self { self }
}

private enum LabExample: String, CaseIterable, Identifiable {
    case editorial = "01 · Editorial", bento = "02 · Bento grid", timeline = "03 · Tidslinje"
    case slider = "04 · Intensitet", segments = "05 · Segmentert valg", stepper = "06 · Kompakt stepper"
    case expand = "07 · Utvidbart kort", flip = "08 · Kort med bakside", morph = "09 · Morphing card"
    case trend = "10 · Interaktiv trend", ring = "11 · Fremdriftsring", zones = "12 · Pulssoner"
    case tabs = "13 · Understreket navigasjon", sheet = "14 · Bottom sheet", dock = "15 · Flytende dock"
    case focus = "16 · Muskelvalg", distribution = "17 · Treningsfordeling", proposal = "18 · Coach-forslag"
    case glass = "19 · Glassmateriale", gold = "20 · Champagne", type = "21 · Typografi"
    var id: Self { self }
    var category: LabCategory {
        switch self {
        case .editorial, .bento, .timeline: .cards
        case .slider, .segments, .stepper: .controls
        case .expand, .flip, .morph: .motion
        case .trend, .ring, .zones: .data
        case .tabs, .sheet, .dock: .navigation
        case .focus, .distribution, .proposal: .coach
        case .glass, .gold, .type: .materials
        }
    }
}

private struct LabSpecimen: View {
    let example: LabExample
    let isFavorite: Bool
    let favoriteAction: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var intensity = 65.0
    @State private var selected = 0
    @State private var count = 4
    @State private var expanded = false
    @State private var sheetVisible = false
    @State private var focus: Set<String> = ["Rygg"]
    @State private var chartDay: Int?
    @Namespace private var motionID

    private let samples = [42, 55, 48, 73, 64, 82, 69]
    private var gold: Color { ATHLTHTheme.premiumGold }
    private var ink: Color { ATHLTHTheme.planGoldInk }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(example.rawValue)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(action: favoriteAction) {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .foregroundStyle(ink)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isFavorite ? "Fjern favoritt" : "Merk favoritt")
            }
            specimen
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(ATHLTHTheme.card, in: RoundedRectangle(cornerRadius: 24))
                .overlay {
                    RoundedRectangle(cornerRadius: 24).strokeBorder(ATHLTHTheme.border, lineWidth: 1)
                }
            Text(example.category.rawValue + " · Eksempeldata")
                .font(.caption2)
                .foregroundStyle(ATHLTHTheme.mutedText)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .sheet(isPresented: $sheetVisible) {
            VStack(alignment: .leading, spacing: 20) {
                Text("Øktdetaljer").font(.title2.weight(.semibold))
                Text("En kompakt meny som kan utvides uten å miste kontekst.")
                timeline
                Button("Lukk") { sheetVisible = false }
                    .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder private var specimen: some View {
        switch example {
        case .editorial: editorial
        case .bento: bento
        case .timeline: timeline
        case .slider: intensityControl
        case .segments: segments
        case .stepper: stepper
        case .expand: expandable
        case .flip: flipCard
        case .morph: morphCard
        case .trend: trend
        case .ring: ring
        case .zones: zones
        case .tabs: tabs
        case .sheet: sheetCard
        case .dock: dock
        case .focus: muscleSelection
        case .distribution: distribution
        case .proposal: proposal
        case .glass: glassCard
        case .gold: goldCard
        case .type: typography
        }
    }

    private func animate(_ action: () -> Void) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85), action)
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(value).font(.title2.weight(.medium)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var editorial: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("DAGENS ØKT / 01").font(.caption2.weight(.semibold)).tracking(2).foregroundStyle(ink)
            Text("Sterkere,\nén økt av gangen.").font(.system(.title, design: .serif))
            Rectangle().fill(gold).frame(width: 40, height: 2)
            HStack {
                Text("Fullkropp · 45 min").font(.subheadline)
                Spacer()
                Image(systemName: "arrow.up.right")
            }
        }
    }

    private var bento: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                metric("84", "Dagens form").padding(12)
                    .background(ATHLTHTheme.planPaleGold, in: RoundedRectangle(cornerRadius: 14))
                metric("7 t 42", "Søvn").padding(12)
                    .background(ATHLTHTheme.surfaceStone, in: RoundedRectangle(cornerRadius: 14))
            }
            HStack {
                Image(systemName: "figure.run").font(.title2)
                metric("4 / 5", "Ukens økter")
            }
            .padding(12)
            .background(ATHLTHTheme.cardWarm, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(0..<3) { i in
                HStack(spacing: 12) {
                    VStack(spacing: 3) {
                        Circle().fill(i == 1 ? gold : ATHLTHTheme.planGoldRule).frame(width: 10, height: 10)
                        if i < 2 { Rectangle().fill(ATHLTHTheme.planGoldRule).frame(width: 1, height: 24) }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(["Oppvarming", "4 × 4 intervall", "Nedjogging"][i]).font(.subheadline.weight(.medium))
                        Text(["10 min", "28 min inkl. pause", "5 min"][i]).font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
                    }
                    Spacer()
                    Image(systemName: ["flame", "figure.run", "wind"][i]).foregroundStyle(ink)
                }
            }
        }
    }

    private var intensityControl: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Intensitet").font(.headline)
                Spacer()
                Text("\(Int(intensity)) %").font(.title2.monospacedDigit()).foregroundStyle(ink)
            }
            Slider(value: $intensity, in: 0...100, step: 5).tint(gold)
            HStack {
                Text("Rolig")
                Spacer()
                Text("Hard")
            }.font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
        }
    }

    private var segments: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Treningsmodus", selection: $selected) {
                Text("Løp").tag(0)
                Text("Gå").tag(1)
                Text("Styrke").tag(2)
            }.pickerStyle(.segmented)
            Label(["Tempo og puls", "Tid og distanse", "Sett og repetisjoner"][selected], systemImage: ["figure.run", "figure.walk", "dumbbell"][selected])
                .font(.subheadline)
        }
    }

    private var stepper: some View {
        HStack {
            metric("\(count)", "Antall drag")
            Stepper("Antall drag", value: $count, in: 1...12).labelsHidden()
        }
    }

    private var expandable: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                animate { expanded.toggle() }
            } label: {
                HStack {
                    metric("45 min", "Planlagt styrkeøkt")
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                }
            }.buttonStyle(.plain)
            .accessibilityLabel(expanded ? "Skjul øktdetaljer" : "Vis øktdetaljer")
            if expanded { Divider(); timeline }
        }
    }

    private var flipCard: some View {
        Button {
            animate { expanded.toggle() }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                Text(expanded ? "Bakgrunn" : "Dagens anbefaling").font(.caption.weight(.semibold)).foregroundStyle(ink)
                Text(expanded ? "God balanse mellom belastning og hvile i eksempeluken." : "Rolig løpetur").font(.title2.weight(.medium))
                Label("Snu kort", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
            }
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
            .contentTransition(.opacity)
        }.buttonStyle(.plain)
    }

    private var morphCard: some View {
        Button {
            animate { expanded.toggle() }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                if expanded {
                    Image(systemName: "figure.run").font(.largeTitle)
                        .matchedGeometryEffect(id: "activity", in: motionID)
                    Text("Løp · 5 km").font(.title2.weight(.medium))
                    Text("30 minutter · sone 2").font(.caption)
                } else {
                    HStack {
                        Image(systemName: "figure.run").font(.title2)
                            .matchedGeometryEffect(id: "activity", in: motionID)
                        Text("Løp").font(.headline)
                        Spacer()
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ATHLTHTheme.planPaleGold, in: RoundedRectangle(cornerRadius: expanded ? 22 : 14))
        }.buttonStyle(.plain)
        .accessibilityLabel(expanded ? "Gjør løpekort mindre" : "Utvid løpekort")
    }

    private var trend: some View {
        VStack(alignment: .leading, spacing: 8) {
            metric(chartDay.flatMap { samples.indices.contains($0) ? "\(samples[$0])" : nil } ?? "69", "Eksempel · treningsbelastning")
            Chart {
                ForEach(samples.indices, id: \.self) { i in
                    LineMark(x: .value("Dag", i), y: .value("Belastning", samples[i]))
                        .interpolationMethod(.monotone).foregroundStyle(gold)
                    PointMark(x: .value("Dag", i), y: .value("Belastning", samples[i]))
                        .foregroundStyle(chartDay == i ? ink : gold)
                }
                if let day = chartDay {
                    RuleMark(x: .value("Dag", day)).foregroundStyle(ink.opacity(0.5))
                }
            }
            .chartXScale(domain: 0...6)
            .chartYScale(domain: 0...100)
            .chartXAxis(.hidden)
            .chartXSelection(value: $chartDay)
            .frame(height: 110)
            .onChange(of: chartDay) { _, day in
                if let day, !samples.indices.contains(day) { chartDay = nil }
            }
            Text("Dra over grafen for detaljer").font(.caption2).foregroundStyle(ATHLTHTheme.mutedText)
        }
    }

    private var ring: some View {
        HStack(spacing: 20) {
            ZStack {
                Circle().stroke(ATHLTHTheme.planPaleGold, lineWidth: 9)
                Circle().trim(from: 0, to: CGFloat(count) / 12)
                    .stroke(gold, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(count)/12").font(.headline.monospacedDigit())
            }.frame(width: 88, height: 88)
            VStack(alignment: .leading) {
                Text("Månedsmål").font(.headline)
                Button("Registrer eksempel") { animate { count = count == 12 ? 0 : count + 1 } }
                    .font(.subheadline)
            }
        }
    }

    private var zones: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tid i pulssoner").font(.headline)
            ForEach(0..<5) { i in
                Button {
                    selected = i
                } label: {
                    HStack {
                        Text("S\(i + 1)").font(.caption.monospacedDigit())
                        GeometryReader { geometry in
                            Capsule().fill(ATHLTHTheme.planPaleGold)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(selected == i ? ink : gold)
                                        .frame(width: geometry.size.width * [0.14, 0.78, 0.42, 0.28, 0.06][i])
                                }
                        }.frame(height: 8)
                        Text("\([4, 23, 12, 8, 2][i]) min").font(.caption.monospacedDigit())
                    }.frame(minHeight: 30)
                }.buttonStyle(.plain)
                .accessibilityAddTraits(selected == i ? .isSelected : [])
            }
        }
    }

    private var tabs: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ForEach(0..<3) { i in
                    Button {
                        animate { selected = i }
                    } label: {
                        VStack(spacing: 8) {
                            Text(["Økt", "Uke", "Måned"][i]).font(.subheadline)
                            Rectangle().fill(selected == i ? gold : .clear).frame(height: 2)
                        }.frame(minHeight: 44)
                    }.buttonStyle(.plain)
                    .accessibilityAddTraits(selected == i ? .isSelected : [])
                }
            }
            metric(["45 min", "3 t 12", "14 t 30"][selected], "Treningstid")
        }
    }

    private var sheetCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Behold konteksten").font(.headline)
            Text("Detaljer åpnes i et kort nedenfra.").font(.subheadline).foregroundStyle(ATHLTHTheme.mutedText)
            Button { sheetVisible = true } label: {
                Label("Åpne detaljer", systemImage: "rectangle.bottomthird.inset.filled")
            }.buttonStyle(.bordered)
        }
    }

    private var dock: some View {
        VStack(alignment: .leading, spacing: 12) {
            metric(["Oversikt", "Øvelser", "Innsikt"][selected], "Eksempel på lokal navigasjon")
            HStack(spacing: 0) {
                ForEach(0..<3) { i in
                    Button {
                        animate { selected = i }
                    } label: {
                        Image(systemName: ["house", "dumbbell", "chart.bar.xaxis"][i])
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(selected == i ? ATHLTHTheme.planPaleGold : .clear, in: Capsule())
                    }.buttonStyle(.plain)
                    .accessibilityLabel(["Oversikt", "Øvelser", "Innsikt"][i])
                    .accessibilityAddTraits(selected == i ? .isSelected : [])
                }
            }.padding(5).background(.regularMaterial, in: Capsule())
        }
    }

    private var muscleSelection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Hva vil du trene?").font(.headline)
            ForEach(["Bryst", "Rygg", "Bein", "Skuldre", "Kjerne"], id: \.self) { item in
                Button {
                    if focus.contains(item) { focus.remove(item) } else { focus.insert(item) }
                } label: {
                    HStack {
                        Text(item)
                        Spacer()
                        Image(systemName: focus.contains(item) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(ink)
                    }.frame(minHeight: 44)
                }.buttonStyle(.plain)
                .accessibilityAddTraits(focus.contains(item) ? .isSelected : [])
            }
        }
    }

    private var distribution: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                metric("\(Int(intensity)) %", "Styrke")
                metric("\(100 - Int(intensity)) %", "Løping")
            }
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    Rectangle().fill(gold).frame(width: geometry.size.width * CGFloat(intensity / 100))
                    Rectangle().fill(ATHLTHTheme.planGoldRule)
                }
                .clipShape(Capsule())
            }.frame(height: 12)
            Slider(value: $intensity, in: 0...100, step: 5)
                .tint(gold)
                .accessibilityLabel("Andel styrke")
        }
    }

    private var proposal: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("COACH / EKSEMPEL", systemImage: "sparkles").font(.caption2.weight(.semibold)).foregroundStyle(ink)
            Text("Fullkropp · 45 min").font(.title3.weight(.medium))
            Text("Knebøy, roing, press og kjernestabilitet.").font(.subheadline)
            if expanded {
                Text("3 sett per øvelse · 8–12 repetisjoner · 90 sek pause").font(.caption)
            }
            Button(expanded ? "Skjul detaljer" : "Se øktforslag") { animate { expanded.toggle() } }
                .buttonStyle(.bordered)
        }
    }

    private var glassCard: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(colors: [ATHLTHTheme.planPaleGold, gold.opacity(0.7), .white], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(.white.opacity(0.45)).frame(width: 120, height: 120).offset(x: 70, y: -20)
            HStack {
                Image(systemName: "waveform.path.ecg")
                Text("Live · 142 bpm").font(.subheadline.weight(.semibold))
                Spacer()
            }.padding(14).background(.ultraThinMaterial, in: Capsule()).padding(12)
        }
        .frame(height: 140)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var goldCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("P E R F O R M A N C E").font(.caption2.weight(.semibold)).foregroundStyle(ink)
            Text("Ny personlig rekord").font(.system(.title2, design: .serif))
            metric("100 kg", "Knebøy")
        }
        .padding(16)
        .background(LinearGradient(colors: [.white, ATHLTHTheme.planPaleGold], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18))
    }

    private var typography: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("D I N   U K E").font(.caption2.weight(.semibold)).foregroundStyle(ink)
            Text("4:32").font(.system(.largeTitle, design: .rounded).weight(.light)).monospacedDigit()
            Text("Timer i bevegelse").font(.subheadline.weight(.medium))
            Text("Klar typografisk rangering · uten ekstra bokser").font(.caption).foregroundStyle(ATHLTHTheme.mutedText)
        }
    }
}

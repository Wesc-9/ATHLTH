import SwiftUI

/// The second-generation Train plan composer. New UI and navigation;
/// existing plan persistence is intentionally preserved.
struct ATHLTHTrainProgramComposerView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: AppSessionStore

    /// Pass false when the user chose "New plan" rather than "Continue".
    var resumesDraftOnAppear = false
    var draftID: UUID? = nil
    var onCreated: ((UUID) -> Void)? = nil

    @StateObject private var catalog = TrainingPlanLibraryStore()

    @AppStorage("athlth.planWorkspace.advancedMode")
    private var advancedMode = false

    @State private var step: Step = .identity
    @State private var title = ""
    @State private var weeks = 8
    @State private var customWeeks = false
    @State private var startDate = Calendar.current.startOfDay(for: Date())
    @State private var source: Source = .scratch
    @State private var savedPlanID: UUID?
    @State private var catalogPlanID: UUID?
    @State private var focus: TrainingPlanFocus = .generalFitness
    @State private var secondaryFocus: TrainingPlanFocus?
    @State private var goal: TrainingPlanGoalType = .improveFitness
    @State private var goalDetail = ""
    @State private var selectedMuscles: Set<String> = []
    @State private var sessionDays: Set<Int> = [1, 3, 5]
    @State private var sessionsPerWeek = 3
    @State private var autoWeekStructure = false
    @State private var durationPerWorkout = 60
    @State private var equipment = "gym"
    @State private var limitations = ""
    @State private var errorText: String?
    @State private var didResolveDate = false

    private let ink = Color(red: 0.17, green: 0.17, blue: 0.17)
    private let charcoal = Color(red: 0.29, green: 0.28, blue: 0.27)
    private let bronze = Color(red: 0.65, green: 0.52, blue: 0.34)
    private let paper = Color(red: 0.986, green: 0.978, blue: 0.964)
    private let faint = Color(red: 0.954, green: 0.943, blue: 0.923)
    private let border = Color(red: 0.88, green: 0.86, blue: 0.83)

    private enum Step: Int, CaseIterable {
        case identity, source, goals, schedule, confirm
        var number: Int { rawValue + 1 }
    }

    private enum Source: String {
        case scratch, saved, template
    }

    private struct Muscle: Identifiable {
        let id: String
        let name: String
    }

    private let muscles: [Muscle] = [
        .init(id: "biceps", name: "Biceps"),
        .init(id: "triceps", name: "Triceps"),
        .init(id: "chest", name: "Bryst"),
        .init(id: "back", name: "Rygg"),
        .init(id: "shoulders", name: "Skuldre"),
        .init(id: "core", name: "Kjerne"),
        .init(id: "quads", name: "Forside lår"),
        .init(id: "hamstrings", name: "Bakside lår"),
        .init(id: "glutes", name: "Sete"),
        .init(id: "calves", name: "Legger")
    ]

    private var selectedSavedPlan: TrainingPlan? {
        session.planTemplates.first { $0.id == savedPlanID }
    }

    private var selectedCatalogPlan: TrainingPlanCatalogEntry? {
        catalog.entries.first { $0.id == catalogPlanID }
    }

    private var durationWeeks: Int {
        switch source {
        case .scratch: return weeks
        case .saved: return selectedSavedPlan?.weeks.count ?? weeks
        case .template: return selectedCatalogPlan?.durationWeeks ?? weeks
        }
    }

    private var endingDate: Date {
        Calendar.current.date(
            byAdding: .day,
            value: max(durationWeeks * 7 - 1, 0),
            to: Calendar.current.startOfDay(for: startDate)
        ) ?? startDate
    }

    private var conflictingPlan: TrainingPlan? {
        session.trainingPlanConflict(startDate: startDate, endDate: endingDate)
    }

    /// Preserve existing callers while using one shared plan builder.
    /// No second persistence or scheduling implementation is introduced.
    var body: some View {
        ATHLTHTrainingPlanBuilderFlow(
            startsAtSourceChoice: true,
            initialAdvanced: advancedMode,
            resumesDraftOnAppear: resumesDraftOnAppear,
            draftID: draftID,
            onCreated: onCreated
        )
    }

    private var progressHeader: some View {
        VStack(spacing: 13) {
            HStack {
                Text(
                    tr("CREATE YOUR PROGRAM", "BYGG TRENINGSPROGRAM")
                )
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.6)
                Spacer()
                Text("\(step.number) / 5")
                    .font(.caption.monospacedDigit().weight(.medium))
            }
            .foregroundStyle(charcoal)

            HStack(spacing: 5) {
                ForEach(0..<5, id: \.self) { position in
                    Capsule()
                        .fill(position <= step.rawValue ? bronze : border)
                        .frame(height: 3)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 15)
        .background(.white.opacity(0.82))
    }

    private var selectedSourceTitle: String {
        switch source {
        case .scratch: return tr("Blank plan", "Fra bunnen")
        case .saved: return selectedSavedPlan?.title ?? tr("Saved plan", "Lagret plan")
        case .template: return selectedCatalogPlan?.title ?? tr("Template", "Treningsmal")
        }
    }

    private var bottomControls: some View {
        HStack(spacing: 11) {
            if step != .identity {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        step = Step(rawValue: step.rawValue - 1) ?? .identity
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.medium))
                        .frame(width: 49, height: 49)
                        .foregroundStyle(ink)
                        .background(faint, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }

            Button {
                if step == .confirm {
                    create()
                } else {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        step = Step(rawValue: step.rawValue + 1) ?? .confirm
                    }
                }
            } label: {
                HStack {
                    Spacer()
                    Text(step == .confirm
                         ? tr("Create plan", "Opprett treningsplan")
                         : tr("Continue", "Fortsett"))
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "arrow.right")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 17)
                .frame(height: 49)
                .background(ink, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .disabled(!canContinue)
            .opacity(canContinue ? 1 : 0.45)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
        .background(.white)
        .overlay(alignment: .top) {
            Rectangle().fill(border).frame(height: 0.65)
        }
    }

    private var canContinue: Bool {
        switch step {
        case .identity:
            return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .source:
            return source == .scratch ||
                (source == .saved && selectedSavedPlan != nil) ||
                (source == .template && selectedCatalogPlan != nil)
        case .goals:
            return true
        case .schedule:
            return !sessionDays.isEmpty
        case .confirm:
            return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && conflictingPlan == nil && !sessionDays.isEmpty
        }
    }

    private func create() {
        guard canContinue else { return }
        let created: TrainingPlan?

        switch source {
        case .scratch:
            let profile = TrainingPlanBuilderProfile(
                mode: advancedMode ? .advanced : .basic,
                primaryFocus: focus,
                secondaryFocus: advancedMode ? secondaryFocus : nil,
                primaryFocusWeightPercent: advancedMode && secondaryFocus != nil ? 70 : nil,
                goal: goal,
                goalDetail: goalDetail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? nil : goalDetail,
                competitionDate: nil,
                sessionsPerWeek: sessionDays.count,
                preferredDayIndexes: sessionDays.sorted(),
                injuriesOrLimitations: limitations.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? nil : limitations,
                priorityMuscles: selectedMuscles.sorted(),
                equipmentContext: equipment,
                weeklyTimeBudgetMinutes: durationPerWorkout * sessionDays.count,
                preferredWorkoutKindsByDay: [:]
            )
            created = session.createConfiguredTrainingPlan(
                title: title,
                summary: goalDetail,
                weekCount: weeks,
                startDate: startDate,
                builderProfile: profile,
                seedSuggestedWeek: autoWeekStructure
            )

        case .saved:
            guard let savedPlanID else { return }
            created = session.usePlanTemplate(savedPlanID, startDate: startDate)

        case .template:
            guard let entry = selectedCatalogPlan,
                  let savedTemplate = session.saveCatalogPlanTemplate(entry) else {
                errorText = tr("Could not load template.", "Kunne ikke laste treningsmalen.")
                return
            }
            created = session.usePlanTemplate(savedTemplate.id, startDate: startDate)
        }

        guard let created else {
            errorText = tr(
                "Could not save this training plan. Check for conflicting program dates.",
                "Kunne ikke lagre planen. Sjekk om perioden overlapper en annen plan."
            )
            return
        }

        if source != .scratch {
            let _ = session.updateTrainingPlanMetadata(
                planID: created.id,
                title: title,
                summary: created.summary,
                visibility: .privateOnly,
                tags: created.tags,
                startDate: created.startDate ?? startDate
            )
        }

        onCreated?(created.id)
        dismiss()
    }

    private func heading(number: String, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("STEP " + number)
                .font(.system(size: 10, weight: .semibold))
                .tracking(2)
                .foregroundStyle(bronze)
            Text(title)
                .font(.system(size: 34, weight: .regular, design: .serif))
                .foregroundStyle(ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(charcoal)
                .fixedSize(horizontal: false, vertical: true)
            if step == .goals || step == .schedule {
                HStack {
                    Text(tr("Level of control", "Detaljnivå"))
                        .font(.caption)
                        .foregroundStyle(charcoal)
                    Spacer()
                    Picker("", selection: $advancedMode) {
                        Text("Basic").tag(false)
                        Text(tr("Advanced", "Avansert")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 185)
                }
                .padding(12)
                .surface(line: border)
            }
        }
    }

    private func fieldTitle(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ink)
    }

    private func choiceRow(
        title: String,
        detail: String,
        chosen: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(charcoal)
                }
                Spacer()
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(chosen ? bronze : border)
            }
            .foregroundStyle(ink)
            .padding(14)
            .surface(line: border)
        }
        .buttonStyle(.plain)
    }

    private func tile(
        title: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(selected ? .white : ink)
                .frame(maxWidth: .infinity, minHeight: 43)
                .background(selected ? ink : .white,
                            in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(selected ? ink : border, lineWidth: 0.7)
                }
        }
        .buttonStyle(.plain)
    }

    private func summaryRow(_ label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(label)
                .font(.caption)
                .foregroundStyle(charcoal)
                .frame(width: 91, alignment: .leading)
            Spacer(minLength: 4)
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(ink)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 13)
    }

    private func dayName(_ i: Int) -> String {
        let en = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        let no = ["Man", "Tir", "Ons", "Tor", "Fre", "Lør", "Søn"]
        let idx = min(max(i - 1, 0), 6)
        return tr(en[idx], no[idx])
    }

    private func tr(_ english: String, _ norwegian: String) -> String {
        ATHLTHLocalization.choose(english: english, norwegian: norwegian)
    }
}

private extension View {
    func surface(line: Color) -> some View {
        self
            .background(.white, in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(line, lineWidth: 0.7)
            }
    }
}

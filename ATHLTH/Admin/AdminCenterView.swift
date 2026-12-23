import SwiftUI
import Supabase

enum AdminAccountStatus: String, Codable, Hashable {
    case active
    case suspended

    var title: String {
        switch self {
        case .active: return "Active"
        case .suspended: return "Suspended"
        }
    }
}

struct AdminConnectionSummary: Codable, Hashable {
    var appleHealth: Bool
    var appleWatch: Bool
    var spotify: Bool
}

struct AdminUserRecord: Identifiable, Codable, Hashable {
    let id: UUID
    var username: String
    var email: String
    var role: AccountRole
    var subscription: SubscriptionTier
    var createdAt: Date
    var lastActiveAt: Date
    var onboardingCompleted: Bool
    var currentGoal: AchievementGoal?
    var interests: Set<ATHLTHInterest>
    var offerConsent: PersonalizedOfferConsent
    var connections: AdminConnectionSummary
    var status: AdminAccountStatus
}

struct AdminMetricBreakdown: Identifiable, Hashable {
    let id: String
    var title: String
    var count: Int
    var percentage: Double
}

struct AdminAnalyticsSnapshot: Hashable {
    var totalUsers: Int
    var freeUsers: Int
    var trialUsers: Int
    var paidUsers: Int
    var privilegedUsers: Int
    var newUsers7Days: Int
    var newUsers30Days: Int
    var activeUsers7Days: Int
    var activeUsers30Days: Int
    var onboardingCompletionPercent: Double
    var appleHealthConnectedPercent: Double
    var appleWatchConnectedPercent: Double
    var spotifyConnectedPercent: Double
    var personalizedOfferConsentPercent: Double
    var goalBreakdown: [AdminMetricBreakdown]
    var interestBreakdown: [AdminMetricBreakdown]
}

struct AdminAuditEvent: Identifiable, Hashable {
    let id: UUID
    var actor: String
    var action: String
    var target: String
    var createdAt: Date
}

enum AdminSafetyStatus: String, Hashable {
    case open
    case reviewing
    case resolved

    var title: String {
        switch self {
        case .open: return "Open"
        case .reviewing: return "Reviewing"
        case .resolved: return "Resolved"
        }
    }
}

struct AdminSafetyCase: Identifiable, Hashable {
    let id: UUID
    var username: String
    var category: String
    var status: AdminSafetyStatus
    var createdAt: Date
}

enum MarketingDeliveryState: String, Codable {
    case disabled
    case previewOnly
    case enabled

    var title: String {
        switch self {
        case .disabled: return "Disabled"
        case .previewOnly: return "Preview only"
        case .enabled: return "Enabled"
        }
    }
}

struct OfferCampaignDraft: Identifiable, Hashable {
    let id: UUID
    var title: String
    var productName: String
    var targetGoal: AchievementGoal?
    var requiredInterests: Set<ATHLTHInterest>
    var minimumAccountAgeDays: Int
    var deliveryState: MarketingDeliveryState

    init(
        id: UUID = UUID(),
        title: String,
        productName: String,
        targetGoal: AchievementGoal?,
        requiredInterests: Set<ATHLTHInterest> = [],
        minimumAccountAgeDays: Int,
        deliveryState: MarketingDeliveryState = .disabled
    ) {
        self.id = id
        self.title = title
        self.productName = productName
        self.targetGoal = targetGoal
        self.requiredInterests = requiredInterests
        self.minimumAccountAgeDays = minimumAccountAgeDays
        self.deliveryState = deliveryState
    }
}

struct MarketingEligibilityResult {
    var segmentMatches: Bool
    var sendEligible: Bool
    var reasons: [String]
}

enum MarketingEligibilityEngine {
    static func evaluate(
        profile: OnboardingProfileData?,
        accountCreatedAt: Date,
        draft: OfferCampaignDraft
    ) -> MarketingEligibilityResult {
        var segmentReasons: [String] = []

        guard let profile else {
            return MarketingEligibilityResult(
                segmentMatches: false,
                sendEligible: false,
                reasons: [
                    "No onboarding personalization data is available.",
                    "Campaign sending is disabled in V0.1."
                ]
            )
        }

        if let targetGoal = draft.targetGoal,
           profile.currentGoal?.type != targetGoal {
            segmentReasons.append("Current self-declared goal does not match this draft.")
        }

        if !draft.requiredInterests.isSubset(of: profile.interests) {
            segmentReasons.append("Required self-declared interests are missing.")
        }

        let accountAgeDays = Calendar.current.dateComponents(
            [.day],
            from: accountCreatedAt,
            to: Date()
        ).day ?? 0

        if accountAgeDays < draft.minimumAccountAgeDays {
            segmentReasons.append("Account is younger than the draft's waiting period.")
        }

        let segmentMatches = segmentReasons.isEmpty
        var reasons = segmentReasons

        if segmentMatches {
            reasons.append("Self-declared goal/interests match this draft's preview segment.")
        }

        if profile.personalizedOfferConsent != .granted {
            reasons.append("Personalized-offer consent has not been granted.")
        }

        if draft.deliveryState != .enabled {
            reasons.append("Campaign sending is disabled in V0.1.")
        }

        return MarketingEligibilityResult(
            segmentMatches: segmentMatches,
            sendEligible:
                segmentMatches &&
                profile.personalizedOfferConsent == .granted &&
                draft.deliveryState == .enabled,
            reasons: reasons
        )
    }
}

@MainActor
final class AdminControlCenterStore: ObservableObject {
    @Published var users: [AdminUserRecord]
    @Published var auditEvents: [AdminAuditEvent]
    @Published var safetyCases: [AdminSafetyCase]
    @Published var campaignHistory: [CampaignHistoryRecord]

    let analytics: AdminAnalyticsSnapshot
    let campaignDrafts: [OfferCampaignDraft]

    init() {
        users = []
        auditEvents = []
        safetyCases = []
        campaignHistory = []
        analytics = AdminAnalyticsSnapshot(
            totalUsers: 0,
            freeUsers: 0,
            trialUsers: 0,
            paidUsers: 0,
            privilegedUsers: 0,
            newUsers7Days: 0,
            newUsers30Days: 0,
            activeUsers7Days: 0,
            activeUsers30Days: 0,
            onboardingCompletionPercent: 0,
            appleHealthConnectedPercent: 0,
            appleWatchConnectedPercent: 0,
            spotifyConnectedPercent: 0,
            personalizedOfferConsentPercent: 0,
            goalBreakdown: [],
            interestBreakdown: []
        )
        campaignDrafts = []
    }

    func campaignEvents(for userID: UUID) -> [UserCampaignEvent] {
        campaignHistory
            .flatMap { campaign in
                campaign.recipients
                    .filter { $0.userID == userID }
                    .map { recipient in
                        UserCampaignEvent(
                            id: UUID(),
                            campaignID: campaign.id,
                            campaignTitle: campaign.title,
                            channels: campaign.channels,
                            status: campaign.status,
                            sentAt: recipient.deliveredAt ?? campaign.sentAt,
                            openedAt: recipient.openedAt,
                            convertedAt: recipient.convertedAt
                        )
                    }
            }
            .sorted { ($0.sentAt ?? .distantPast) > ($1.sentAt ?? .distantPast) }
    }

    func previewGeneralFreeAudience() -> Int {
        analytics.freeUsers
    }

    func saveBlockedFreeCampaignDraft(
        title: String,
        message: String,
        channels: Set<CampaignChannel>,
        actorUsername: String
    ) {
        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedTitle.isEmpty, !cleanedMessage.isEmpty, !channels.isEmpty else { return }

        let record = CampaignHistoryRecord(
            id: UUID(),
            title: cleanedTitle,
            message: cleanedMessage,
            audience: .freeUsers,
            channels: channels,
            status: .blocked,
            createdByUsername: actorUsername,
            createdAt: Date(),
            sentAt: nil,
            audienceCount: analytics.freeUsers,
            deliveredCount: 0,
            openedCount: 0,
            convertedCount: 0,
            recipients: []
        )

        campaignHistory.insert(record, at: 0)

        auditEvents.insert(
            AdminAuditEvent(
                id: UUID(),
                actor: "@\(actorUsername)",
                action: "Prepared Free-user campaign",
                target: cleanedTitle,
                createdAt: Date()
            ),
            at: 0
        )
    }

    func setRole(
        userID: UUID,
        role: AccountRole,
        actingRole: AccountRole,
        actorUsername: String
    ) {
        guard actingRole.canManageAdmins else { return }
        guard let index = users.firstIndex(where: { $0.id == userID }) else { return }
        guard users[index].role != .owner else { return }

        let oldRole = users[index].role
        users[index].role = role

        auditEvents.insert(
            AdminAuditEvent(
                id: UUID(),
                actor: "@\(actorUsername)",
                action: "Changed role \(oldRole.title) → \(role.title)",
                target: "@\(users[index].username)",
                createdAt: Date()
            ),
            at: 0
        )
    }

    func setAccountStatus(
        userID: UUID,
        status: AdminAccountStatus,
        actingRole: AccountRole,
        actorUsername: String
    ) {
        guard actingRole.canAccessControlCenter else { return }
        guard let index = users.firstIndex(where: { $0.id == userID }) else { return }
        guard users[index].role != .owner else { return }

        users[index].status = status
        auditEvents.insert(
            AdminAuditEvent(
                id: UUID(),
                actor: "@\(actorUsername)",
                action: status == .suspended ? "Suspended account" : "Reactivated account",
                target: "@\(users[index].username)",
                createdAt: Date()
            ),
            at: 0
        )
    }
}

struct AdminCenterView: View {
    @AppStorage("admin.activityCenterAIVisualsEnabled")
    private var activityCenterAIVisualsEnabled = false
    @EnvironmentObject private var session: AppSessionStore
    @StateObject private var store = AdminControlCenterStore()

    var body: some View {
        Group {
            if session.currentRole.canAccessControlCenter {
                dashboard
            } else {
                ContentUnavailableView(
                    "Admin access required",
                    systemImage: "lock.shield.fill",
                    description: Text("This account does not have access to ATHLTH Control Center.")
                )
            }
        }
        .navigationTitle("Control Center")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var dashboard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                previewBanner

                summaryGrid

                AdminSectionCard(title: "Growth", icon: "chart.line.uptrend.xyaxis") {
                    NavigationLink {
                        AdminGrowthView(analytics: store.analytics)
                    } label: {
                        VStack(spacing: 12) {
                            adminMetricRow("New users · 7 days", value: "+\(store.analytics.newUsers7Days)")
                            adminMetricRow("New users · 30 days", value: "+\(store.analytics.newUsers30Days)")
                            adminMetricRow("Active users · 7 days", value: formatNumber(store.analytics.activeUsers7Days))
                            adminMetricRow("Active users · 30 days", value: formatNumber(store.analytics.activeUsers30Days))
                        }
                    }
                    .buttonStyle(.plain)
                }

                AdminSectionCard(title: "Users & access", icon: "person.3.fill") {
                    NavigationLink {
                        ATHLTHAdminUserDirectoryView()
                    } label: {
                        adminNavigationRow(
                            title: "Users",
                            subtitle: "Verified accounts, roles and support actions",
                            icon: "person.2"
                        )
                    }
                    .buttonStyle(.plain)

                    Divider()

                    NavigationLink {
                        ATHLTHAdminUserDirectoryView()
                    } label: {
                        adminNavigationRow(
                            title: "Admins & owner",
                            subtitle: "Manage roles with audited owner access",
                            icon: "person.badge.key.fill"
                        )
                    }
                    .buttonStyle(.plain)
                }

                AdminSectionCard(title: "Audience", icon: "target") {
                    NavigationLink {
                        AdminAudienceView(analytics: store.analytics)
                    } label: {
                        adminNavigationRow(
                            title: "Goals & interests",
                            subtitle: "Aggregated self-declared preferences",
                            icon: "scope"
                        )
                    }
                    .buttonStyle(.plain)

                    Divider()

                    NavigationLink {
                        AdminIntegrationsView(analytics: store.analytics)
                    } label: {
                        adminNavigationRow(
                            title: "Integrations",
                            subtitle: "Aggregated connection adoption",
                            icon: "link"
                        )
                    }
                    .buttonStyle(.plain)
                }

                AdminSectionCard(title: "Campaigns & offers", icon: "megaphone.fill") {
                    NavigationLink {
                        AdminGeneralCampaignComposerView(store: store)
                    } label: {
                        adminNavigationRow(
                            title: "New Free-user campaign",
                            subtitle: "Compose a general campaign for eligible Free users",
                            icon: "paperplane.fill"
                        )
                    }
                    .buttonStyle(.plain)

                    Divider()

                    NavigationLink {
                        AdminCampaignHistoryView(store: store)
                    } label: {
                        adminNavigationRow(
                            title: "Campaign history",
                            subtitle: "Sent, blocked and draft campaign records",
                            icon: "clock.arrow.circlepath"
                        )
                    }
                    .buttonStyle(.plain)

                    Divider()

                    NavigationLink {
                        AdminOffersView(store: store)
                    } label: {
                        adminNavigationRow(
                            title: "Personalized offer readiness",
                            subtitle: "Consent, segments and personalized drafts",
                            icon: "slider.horizontal.3"
                        )
                    }
                    .buttonStyle(.plain)

                    Text("HealthKit measurements and individual health results are excluded from campaign and offer targeting.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                AdminSectionCard(title: "Marketplace", icon: "bag.fill") {
                    NavigationLink {
                        ATHLTHMarketplaceReviewQueueView()
                    } label: {
                        adminNavigationRow(title: ATHLTHLocalization.choose(english: "Publication review", norwegian: "Publiseringskontroll"), subtitle: ATHLTHLocalization.choose(english: "New and changed publications", norwegian: "Nye og endrede publiseringer"), icon: "checklist")
                    }
                    .buttonStyle(.plain)
                    Divider()
                    NavigationLink {
                        ATHLTHPTAdminReviewView()
                    } label: {
                        adminNavigationRow(title: ATHLTHLocalization.choose(english: "PT applications", norwegian: "PT-søknader"), subtitle: ATHLTHLocalization.choose(english: "Verify identity and qualification", norwegian: "Kontroller identitet og kvalifikasjon"), icon: "person.badge.shield.checkmark")
                    }
                    .buttonStyle(.plain)
                    Divider()
                    NavigationLink {
                        ATHLTHMarketplaceModerationView()
                    } label: {
                        adminNavigationRow(title: "Content moderation", subtitle: "Reports and hidden publications", icon: "flag")
                    }
                    .buttonStyle(.plain)
                    Divider()
                    NavigationLink {
                        AdminMarketplaceView()
                    } label: {
                        adminNavigationRow(
                            title: "Products & payments",
                            subtitle: "Prepared for plans, purchases and subscriptions",
                            icon: "creditcard.fill"
                        )
                    }
                    .buttonStyle(.plain)
                }

                AdminSectionCard(title: "Safety & audit", icon: "shield.lefthalf.filled") {
                    NavigationLink {
                        AdminSafetyView(store: store)
                    } label: {
                        adminNavigationRow(
                            title: "Safety",
                            subtitle: "\(openSafetyCount) open or reviewing cases",
                            icon: "exclamationmark.shield.fill"
                        )
                    }
                    .buttonStyle(.plain)

                    Divider()

                    NavigationLink {
                        AdminAuditLogView(store: store)
                    } label: {
                        adminNavigationRow(
                            title: "Audit log",
                            subtitle: "Administrative actions and role changes",
                            icon: "clock.arrow.circlepath"
                        )
                    }
                    .buttonStyle(.plain)
                }

                AdminSectionCard(title: ATHLTHLocalization.choose(english: "Reports", norwegian: "Rapporter"), icon: "exclamationmark.bubble") {
                    NavigationLink {
                        ATHLTHAdminSupportReportsView()
                    } label: {
                        adminNavigationRow(title: ATHLTHLocalization.choose(english: "Error reports and feedback", norwegian: "Feilrapporter og tilbakemeldinger"),
                                           subtitle: ATHLTHLocalization.choose(english: "Crashes, performance and report status", norwegian: "Krasj, ytelse og rapportstatus"), icon: "ladybug")
                    }
                    .buttonStyle(.plain)
                }

                AdminSectionCard(title: "System", icon: "gearshape.2.fill") {
                    adminMetricRow("Marketing delivery", value: "Disabled")
                    adminMetricRow("Signed-in role", value: session.currentRole.title)

                    Divider()

                    Toggle(isOn: $activityCenterAIVisualsEnabled) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("AI Activity Center visuals")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ATHLTHTheme.primaryText)

                            Text(
                                activityCenterAIVisualsEnabled
                                    ? "AI visual recipes may enrich outdoor workout cards."
                                    : "Off · Route Ribbon is the only running-route visual."
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .tint(ATHLTHTheme.vitality)

                    Divider()

                    NavigationLink {
                        GhostReplaySimulatorView()
                    } label: {
                        adminNavigationRow(
                            title: "Ghost Replay Simulator",
                            subtitle: "Replay saved GPS runs through Ghost Race without starting a real workout",
                            icon: "play.rectangle.on.rectangle.fill"
                        )
                    }
                    .buttonStyle(.plain)

                    Label(
                        "Individual Apple Health / HealthKit values are not shown in Control Center.",
                        systemImage: "lock.shield.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.green)
                }
            }
            .padding(16)
        }
    }

    private var previewBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "wrench.and.screwdriver.fill")
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 2) {
                Text("Backend connection required")
                    .font(.subheadline.weight(.semibold))
                Text("Live analytics, user directory, safety cases, audit history and campaigns stay empty until Control Center is connected to the ATHLTH backend.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 16))
    }

    private var summaryGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 10),
                GridItem(.flexible(), spacing: 10)
            ],
            spacing: 10
        ) {
            summaryCard(
                title: "Users",
                value: formatNumber(store.analytics.totalUsers),
                subtitle: "+\(store.analytics.newUsers30Days) this month",
                icon: "person.3.fill"
            )

            summaryCard(
                title: "Free",
                value: formatNumber(store.analytics.freeUsers),
                subtitle: percentage(store.analytics.freeUsers, of: store.analytics.totalUsers),
                icon: "person.fill"
            )

            summaryCard(
                title: "Trial",
                value: formatNumber(store.analytics.trialUsers),
                subtitle: "7-day ATHLTH+ access",
                icon: "sparkles"
            )

            summaryCard(
                title: "ATHLTH+",
                value: formatNumber(store.analytics.paidUsers),
                subtitle: percentage(store.analytics.paidUsers, of: store.analytics.totalUsers),
                icon: "creditcard.fill"
            )

            summaryCard(
                title: "Admins",
                value: "\(store.users.filter { $0.role.canAccessControlCenter }.count)",
                subtitle: "Owner + admins",
                icon: "person.badge.key.fill"
            )
        }
    }

    private func summaryCard(
        title: String,
        value: String,
        subtitle: String,
        icon: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(.green)
                Spacer()
            }

            Text(value)
                .font(.title.bold())

            Text(title)
                .font(.headline)

            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private func adminMetricRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
        }
        .font(.subheadline)
    }

    private func adminNavigationRow(
        title: String,
        subtitle: String,
        icon: String
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .frame(width: 28)
                .foregroundStyle(.green)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
        }
    }

    private var openSafetyCount: Int {
        store.safetyCases.filter { $0.status != .resolved }.count
    }

    private func formatNumber(_ value: Int) -> String {
        value.formatted(.number)
    }

    private func percentage(_ value: Int, of total: Int) -> String {
        guard total > 0 else { return "0%" }
        return String(format: "%.1f%%", Double(value) / Double(total) * 100)
    }
}

private struct AdminSectionCard<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: Content

    init(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label(title, systemImage: icon)
                .font(.headline)

            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct AdminGrowthView: View {
    let analytics: AdminAnalyticsSnapshot

    var body: some View {
        List {
            Section("Acquisition") {
                metric("New users · 7 days", value: analytics.newUsers7Days)
                metric("New users · 30 days", value: analytics.newUsers30Days)
            }

            Section("Activity") {
                metric("Active users · 7 days", value: analytics.activeUsers7Days)
                metric("Active users · 30 days", value: analytics.activeUsers30Days)
            }

            Section("Onboarding") {
                percentageRow("Completed onboarding", value: analytics.onboardingCompletionPercent)
            }

            Section {
                Text("Growth metrics remain unavailable until analytics events and the Control Center backend are connected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Growth")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func metric(_ title: String, value: Int) -> some View {
        LabeledContent(title, value: value.formatted(.number))
    }

    @ViewBuilder
    private func percentageRow(_ title: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.0f%%", value))
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: value, total: 100)
                .tint(.green)
        }
    }
}

private struct AdminAudienceView: View {
    let analytics: AdminAnalyticsSnapshot

    var body: some View {
        List {
            Section("Current goals") {
                ForEach(analytics.goalBreakdown) { item in
                    breakdownRow(item)
                }
            }

            Section("Interests") {
                ForEach(analytics.interestBreakdown) { item in
                    breakdownRow(item)
                }
            }

            Section {
                Text("These are aggregated self-declared goals and interests. This view intentionally does not expose individual HealthKit measurements.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Goals & Interests")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func breakdownRow(_ item: AdminMetricBreakdown) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(item.title)
                Spacer()
                Text("\(item.count.formatted(.number)) · \(String(format: "%.1f%%", item.percentage))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: item.percentage, total: 100)
                .tint(.green)
        }
    }
}

private struct AdminIntegrationsView: View {
    let analytics: AdminAnalyticsSnapshot

    var body: some View {
        List {
            Section("Adoption") {
                percentageRow("Apple Health", value: analytics.appleHealthConnectedPercent)
                percentageRow("Apple Watch", value: analytics.appleWatchConnectedPercent)
                percentageRow("Spotify", value: analytics.spotifyConnectedPercent)
            }

            Section {
                Text("Only aggregate connection rates belong here. Individual health measurements remain outside Control Center.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Integrations")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func percentageRow(_ title: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.0f%%", value))
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: value, total: 100)
                .tint(.green)
        }
    }
}

private struct AdminOffersView: View {
    @EnvironmentObject private var session: AppSessionStore
    @ObservedObject var store: AdminControlCenterStore

    var body: some View {
        List {
            Section("System status") {
                LabeledContent("Marketing delivery", value: "Disabled")
                LabeledContent(
                    "Current-user consent",
                    value: session.onboardingProfile?.personalizedOfferConsent.title ?? "Not requested"
                )
                LabeledContent(
                    "Consent rate",
                    value: String(format: "%.0f%%", store.analytics.personalizedOfferConsentPercent)
                )

                Label("No campaign can be sent from V0.1.", systemImage: "lock.shield.fill")
                    .foregroundStyle(.green)
            }

            Section("Campaign drafts") {
                ForEach(store.campaignDrafts) { draft in
                    NavigationLink {
                        AdminCampaignDetailView(draft: draft)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(draft.title)
                                .font(.headline)
                            Text(draft.productName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(ATHLTHLocalization.format(
                            english: "Delivery: %@",
                            norwegian: "Levering: %@",
                            draft.deliveryState.title
                        ))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }

            Section {
                Text("Segmentation may use self-declared ATHLTH goals, interests, consent and product timing. HealthKit measurements, workout results, weight changes, HRV, sleep and similar Apple Health data are excluded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Offer Readiness")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AdminCampaignDetailView: View {
    @EnvironmentObject private var session: AppSessionStore
    let draft: OfferCampaignDraft

    private var result: MarketingEligibilityResult {
        MarketingEligibilityEngine.evaluate(
            profile: session.onboardingProfile,
            accountCreatedAt: session.accountCreatedAt,
            draft: draft
        )
    }

    var body: some View {
        List {
            Section("Draft") {
                LabeledContent("Offer", value: draft.productName)
                LabeledContent("Delivery", value: draft.deliveryState.title)
                LabeledContent("Target goal", value: draft.targetGoal?.title ?? "Any")
                LabeledContent("Minimum account age", value: "\(draft.minimumAccountAgeDays) days")
                LabeledContent(
                    "Required interests",
                    value: draft.requiredInterests.isEmpty
                        ? "None"
                        : draft.requiredInterests.map(\.title).sorted().joined(separator: ", ")
                )
            }

            Section("Current-user preview") {
                LabeledContent(
                    "Segment preview",
                    value: result.segmentMatches ? "Match" : "No match"
                )

                Label(
                    result.sendEligible ? "Send eligible" : "Sending blocked",
                    systemImage: result.sendEligible ? "checkmark.circle.fill" : "lock.circle.fill"
                )
                .foregroundStyle(result.sendEligible ? .green : .secondary)

                ForEach(result.reasons, id: \.self) { reason in
                    Text(reason)
                        .font(.subheadline)
                }
            }

            Section {
                Button("Send campaign") {}
                    .disabled(true)

                Text("Sending is intentionally unavailable in V0.1.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(draft.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AdminMarketplaceView: View {
    var body: some View {
        List {
            Section("Marketplace readiness") {
                LabeledContent("Products", value: "0")
                LabeledContent("ATHLTH+ users", value: "Tracked")
                LabeledContent("Trial users", value: "Tracked separately")
                LabeledContent("Revenue", value: "Not connected")
                LabeledContent("Subscriptions", value: "Not connected")
                LabeledContent("Refunds", value: "Not connected")
            }

            Section("Prepared product types") {
                Label("Training plans", systemImage: "figure.strengthtraining.traditional")
                Label("Nutrition plans", systemImage: "fork.knife")
                Label("Combined programs", systemImage: "square.grid.2x2.fill")
            }

            Section {
                Text("Payment-provider and App Store purchase logic will be connected later. Subscription tier is intentionally separate from account role.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Marketplace")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AdminSafetyView: View {
    @ObservedObject var store: AdminControlCenterStore

    var body: some View {
        List {
            Section("Cases") {
                ForEach(store.safetyCases) { safetyCase in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("@\(safetyCase.username)")
                                .font(.headline)
                            Spacer()
                            Text(safetyCase.status.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(
                                    safetyCase.status == .resolved ? .green : .orange
                                )
                        }

                        Text(safetyCase.category)
                            .font(.subheadline)

                        Text(safetyCase.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Text("Account suspension is available from the user detail screen. Production safety tooling will require backend enforcement and audit logging.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Safety")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AdminAuditLogView: View {
    @ObservedObject var store: AdminControlCenterStore

    var body: some View {
        List {
            ForEach(store.auditEvents) { event in
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.action)
                        .font(.headline)

                    Text("\(event.actor) → \(event.target)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Text(event.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .navigationTitle("Audit Log")
        .navigationBarTitleDisplayMode(.inline)
    }
}


/// Moderation access is checked again by database RLS. Reports contain
/// listing metadata only, never private training history.
private struct ATHLTHMarketplaceModerationView: View {
    @EnvironmentObject private var session: AppSessionStore
    @State private var reports: [Report] = []
    @State private var moderation: [Moderation] = []
    @State private var busy = false
    @State private var error: String?
    private struct Report: Decodable, Identifiable {
        let id: UUID
        let source_type: String
        let item_id: UUID
        let title: String
        let reason: String
        let status: String
    }
    private struct Moderation: Decodable {
        let source_type: String
        let item_id: UUID
        let hidden: Bool
    }
    private struct Decision: Encodable {
        let source_type: String
        let item_id: UUID
        let hidden: Bool
        let moderator_id: UUID
        let updated_at: Date
    }
    private struct Resolution: Encodable { let status: String }
    var body: some View {
        List {
            if let error { Text(error).foregroundStyle(.secondary) }
            if reports.isEmpty && !busy {
                ContentUnavailableView("No reports", systemImage: "flag")
            }
            ForEach(reports) { report in
                VStack(alignment: .leading, spacing: 7) {
                    Text(report.title).font(.headline)
                    Text(report.source_type + " · " + report.reason + " · " + report.status)
                        .font(.caption).foregroundStyle(.secondary)
                    let hidden = moderation.contains { $0.source_type == report.source_type && $0.item_id == report.item_id && $0.hidden }
                    HStack {
                        Button(hidden ? "Restore" : "Hide content", role: hidden ? nil : .destructive) {
                            Task { await decide(report, hidden: !hidden) }
                        }
                        .buttonStyle(.bordered)
                        if report.status == "open" {
                            Button("Resolve") { Task { await resolve(report) } }
                                .buttonStyle(.bordered)
                        }
                    }
                }
            }
            if busy { ProgressView() }
        }
        .disabled(busy)
        .navigationTitle("Marketplace reports")
        .task(id: session.profile.userID) { await load() }
        .refreshable { await load() }
    }
    @MainActor private func load() async {
        guard session.currentRole.canAccessControlCenter else { reports = []; moderation = []; return }
        let owner = session.profile.userID
        busy = true
        defer { busy = false }
        do {
            let items: [Report] = try await SupabaseEnvironment.client.from("athlth_marketplace_reports")
                .select("id,source_type,item_id,title,reason,status").order("created_at", ascending: false).limit(100).execute().value
            let states: [Moderation] = try await SupabaseEnvironment.client.from("athlth_marketplace_moderation")
                .select("source_type,item_id,hidden").limit(1000).execute().value
            guard owner == session.profile.userID, !Task.isCancelled else { return }
            reports = items; moderation = states; error = nil
        } catch { if owner == session.profile.userID { self.error = error.localizedDescription } }
    }
    @MainActor private func decide(_ report: Report, hidden: Bool) async {
        guard !busy, session.currentRole.canAccessControlCenter else { return }
        busy = true
        defer { busy = false }
        do {
            try await SupabaseEnvironment.client.from("athlth_marketplace_moderation")
                .upsert(Decision(source_type: report.source_type, item_id: report.item_id,
                    hidden: hidden, moderator_id: session.profile.userID, updated_at: Date()),
                    onConflict: "source_type,item_id").execute()
            await load()
        } catch { self.error = error.localizedDescription }
    }
    @MainActor private func resolve(_ report: Report) async {
        guard !busy, session.currentRole.canAccessControlCenter else { return }
        busy = true
        defer { busy = false }
        do {
            try await SupabaseEnvironment.client.from("athlth_marketplace_reports")
                .update(Resolution(status: "resolved")).eq("id", value: report.id.uuidString).execute()
            await load()
        } catch { self.error = error.localizedDescription }
    }
}


/// A reviewer sees the exact immutable revision, not the mutable source.
private struct ATHLTHMarketplaceReviewQueueView: View {
    @EnvironmentObject private var session: AppSessionStore
    @State private var rows: [Row] = []
    @State private var error: String?
    @State private var loading = false
    private struct Row: Decodable, Identifiable {
        let source_type: String
        let item_id: UUID
        let owner_id: UUID
        let revision: Int
        let status: String
        let content_text: String
        var id: String { "\(source_type)|\(item_id)|\(revision)" }
        var title: String {
            guard let data = content_text.data(using: .utf8),
                  let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return source_type }
            return object["exercise_name"] as? String ?? object["title"] as? String ?? source_type
        }
    }
    var body: some View {
        List {
            if let error { Text(error).foregroundStyle(.secondary) }
            if loading { ProgressView() }
            if rows.isEmpty && !loading { ContentUnavailableView("Ingen publiseringer til kontroll", systemImage: "checklist") }
            ForEach(rows) { row in
                NavigationLink {
                    ATHLTHMarketplaceReviewRevisionView(
                        sourceType: row.source_type, itemID: row.item_id,
                        ownerID: row.owner_id, revision: row.revision, title: row.title,
                        contentText: row.content_text, onReviewed: { await load() })
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.title).font(.headline)
                        Text("\(row.source_type) · v\(row.revision)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Publiseringskontroll")
        .task(id: session.profile.userID) { await load() }
        .refreshable { await load() }
    }
    @MainActor private func load() async {
        guard session.currentRole.canAccessControlCenter else { rows = []; return }
        let owner = session.profile.userID
        loading = true
        defer { loading = false }
        do {
            let fetched: [Row] = try await SupabaseEnvironment.client.rpc("athlth_marketplace_review_queue").execute().value
            guard owner == session.profile.userID, !Task.isCancelled else { return }
            rows = fetched; error = nil
        } catch { if owner == session.profile.userID { self.error = error.localizedDescription } }
    }
}
private struct ATHLTHMarketplaceReviewRevisionView: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss
    let sourceType: String
    let itemID: UUID
    let ownerID: UUID
    let revision: Int
    let title: String
    let contentText: String
    let onReviewed: @MainActor () async -> Void
    @State private var textReviewed = false
    @State private var safetyReviewed = false
    @State private var rightsReviewed = false
    @State private var busy = false
    @State private var error: String?
    private struct Decision: Encodable {
        let status: String
        let reviewer_id: UUID
        let reviewed_at: Date
    }
    private var readableContent: String {
        guard let data = contentText.data(using: .utf8),
              var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return contentText }
        if let payload = object["payload"] as? String, let bytes = payload.data(using: .utf8),
           let decoded = try? JSONSerialization.jsonObject(with: bytes) { object["payload"] = decoded }
        if let bytes = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
           let output = String(data: bytes, encoding: .utf8) { return output }
        return contentText
    }
    var body: some View {
        Form {
            Section(ATHLTHLocalization.choose(english: "Version \(revision)", norwegian: "Versjon \(revision)")) {
                Text(title).font(.headline)
                Text("Kontroller hele innholdet. Usikkert innhold skal ikke godkjennes. Ikke godkjenn egen publisering.")
                    .font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("Vis hele publiseringsinnholdet") {
                    Text(readableContent).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                }
            }
            Section("Kontrollpunkter") {
                Toggle("Språk, seksualisering og trakassering kontrollert", isOn: $textReviewed)
                Toggle("Treningssikkerhet og relevant innhold kontrollert", isOn: $safetyReviewed)
                Toggle("Personvern og rettigheter kontrollert", isOn: $rightsReviewed)
            }
            if let error { Text(error).foregroundStyle(.secondary) }
            Section {
                Button(ATHLTHLocalization.choose(english: "Approve v\(revision)", norwegian: "Godkjenn v\(revision)")) { Task { await decide("approved") } }
                    .disabled(!textReviewed || !safetyReviewed || !rightsReviewed)
                Button(ATHLTHLocalization.choose(english: "Reject v\(revision)", norwegian: "Avvis v\(revision)"), role: .destructive) { Task { await decide("rejected") } }
            }
            .disabled(busy || ownerID == session.profile.userID)
        }
        .navigationTitle("Gjennomgå innhold")
        .navigationBarTitleDisplayMode(.inline)
    }
    @MainActor private func decide(_ status: String) async {
        guard !busy, session.currentRole.canAccessControlCenter, ownerID != session.profile.userID else { return }
        busy = true
        defer { busy = false }
        do {
            try await SupabaseEnvironment.client.from("athlth_marketplace_review_versions")
                .update(Decision(status: status, reviewer_id: session.profile.userID, reviewed_at: Date()))
                .eq("source_type", value: sourceType).eq("item_id", value: itemID.uuidString)
                .eq("revision", value: revision).eq("status", value: "pending").execute()
            await onReviewed()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

/// Applications contain verification references rather than publicly shared
/// identity documents. The badge is derived exclusively from reviewed rows.
private struct ATHLTHPTAdminReviewView: View {
    @EnvironmentObject private var session: AppSessionStore
    @State private var rows: [ATHLTHPTApplicationRecord] = []
    @State private var error: String?
    @State private var loading = false
    var body: some View {
        List {
            if let error { Text(error).foregroundStyle(.secondary) }
            if loading { ProgressView() }
            if rows.isEmpty && !loading { ContentUnavailableView("Ingen PT-søknader", systemImage: "person.badge.shield.checkmark") }
            ForEach(rows) { row in
                NavigationLink {
                    ATHLTHPTAdminDecisionView(application: row, onReviewed: { await load() })
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(row.legal_name).font(.headline)
                        Text(row.qualification + " · " + row.statusTitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("PT-søknader")
        .task(id: session.profile.userID) { await load() }
        .refreshable { await load() }
    }
    @MainActor private func load() async {
        guard session.currentRole.canAccessControlCenter else { rows = []; return }
        let owner = session.profile.userID
        loading = true
        defer { loading = false }
        do {
            let items: [ATHLTHPTApplicationRecord] = try await SupabaseEnvironment.client.from("athlth_pt_applications")
                .select().order("created_at", ascending: false).limit(100).execute().value
            guard owner == session.profile.userID, !Task.isCancelled else { return }
            rows = items; error = nil
        } catch { if owner == session.profile.userID { self.error = error.localizedDescription } }
    }
}
private struct ATHLTHPTAdminDecisionView: View {
    @EnvironmentObject private var session: AppSessionStore
    @Environment(\.dismiss) private var dismiss
    let application: ATHLTHPTApplicationRecord
    let onReviewed: @MainActor () async -> Void
    @State private var identity = false
    @State private var issuer = false
    @State private var qualification = false
    @State private var notes = ""
    @State private var validUntil = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var error: String?
    @State private var busy = false
    private struct Decision: Encodable {
        let status: String
        let identity_verified: Bool
        let issuer_verified: Bool
        let qualification_verified: Bool
        let reviewer_id: UUID
        let reviewer_notes: String
        let reviewed_at: Date
        let valid_until: String?
    }
    var body: some View {
        Form {
            Section("Søknad") {
                LabeledContent("Navn", value: application.legal_name)
                LabeledContent("Utsteder", value: application.issuer)
                LabeledContent("Kvalifikasjon", value: application.qualification)
                LabeledContent("Land", value: application.country)
                LabeledContent("Utstedt", value: application.qualification_date)
                Text(application.credential_reference).textSelection(.enabled)
                Text(application.statusTitle).font(.caption)
            }
            Section("Uavhengig verifisering") {
                Text("Søk selv opp utstederens offisielle kontaktinformasjon. Et skjermbilde, dokument eller en lenke fra søkeren er ikke i seg selv bevis.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Identitet samsvarer med kvalifikasjonen", isOn: $identity)
                Toggle("Utsteder eller register har bekreftet ekthet", isOn: $issuer)
                Toggle("Nivå, gyldighet og kvalifikasjon er kontrollert", isOn: $qualification)
                TextField("Kontrollmetode og resultat (ikke ID-numre)", text: $notes, axis: .vertical)
                    .lineLimit(3...6)
                DatePicker("Verifisert frem til", selection: $validUntil, in: Date()..., displayedComponents: .date)
            }
            if let error { Text(error).foregroundStyle(.secondary) }
            Section {
                Button("Godkjenn som PT") { Task { await decide("approved") } }
                    .disabled(!identity || !issuer || !qualification || notes.trimmingCharacters(in: .whitespacesAndNewlines).count < 10)
                Button("Be om mer informasjon") { Task { await decide("needs_information") } }
                Button("Avslå søknad", role: .destructive) { Task { await decide("rejected") } }
                if application.status == "approved" {
                    Button("Trekk tilbake PT-status", role: .destructive) { Task { await decide("revoked") } }
                }
            }
            .disabled(busy || application.user_id == session.profile.userID)
        }
        .navigationTitle("Vurder PT-søknad")
        .navigationBarTitleDisplayMode(.inline)
    }
    @MainActor private func decide(_ status: String) async {
        guard !busy, session.currentRole.canAccessControlCenter, application.user_id != session.profile.userID else { return }
        busy = true
        defer { busy = false }
        do {
            try await SupabaseEnvironment.client.from("athlth_pt_applications")
                .update(Decision(status: status, identity_verified: identity, issuer_verified: issuer,
                    qualification_verified: qualification, reviewer_id: session.profile.userID,
                    reviewer_notes: String(notes.prefix(2000)), reviewed_at: Date(),
                    valid_until: status == "approved" ? ATHLTHPTDate.string(validUntil) : nil))
                .eq("id", value: application.id.uuidString).execute()
            await onReviewed()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

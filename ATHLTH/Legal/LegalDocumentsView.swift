import SwiftUI

enum LegalDocumentKind: String, Identifiable {
    case terms
    case privacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .terms: return "Terms of Service"
        case .privacy: return "Privacy Policy"
        }
    }
}

private struct LegalSectionData: Identifiable {
    let id = UUID()
    let title: String
    let body: String
}

struct LegalDocumentView: View {
    let kind: LegalDocumentKind

    private let effectiveDate = "28 September 2026"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(kind.title)
                    .font(.largeTitle.weight(.bold))

                Text("Effective: \(effectiveDate)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                #if DEBUG
                if !ATHLTHLegalIdentity.isFullyConfigured {
                    Label(
                        "Set ATHLTH_LEGAL_OPERATOR_NAME and ATHLTH_PRIVACY_CONTACT_EMAIL before a public App Store release.",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(12)
                    .background(
                        .orange.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 14)
                    )
                }
                #endif

                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(section.title)
                            .font(.headline)

                        Text(section.body)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var sections: [LegalSectionData] {
        switch kind {
        case .terms:
            return termsSections
        case .privacy:
            return privacySections
        }
    }

    private var termsSections: [LegalSectionData] {
        [
            LegalSectionData(
                title: "1. About ATHLTH",
                body: "ATHLTH is a fitness and wellness service for planning workouts, recording training, reviewing health and activity information, managing routes, and optionally interacting with other users. Features may include Apple Health, supported wearable integrations such as Apple Watch, future Garmin Connect support, Spotify, Home Assistant, routes, challenges, training plans and social functionality."
            ),
            LegalSectionData(
                title: "2. Your account",
                body: "You are responsible for the information submitted through your account and for keeping your login credentials secure. Usernames must not impersonate another person, violate rights, or be used for abuse, fraud or unlawful activity. You must meet the minimum age and other eligibility requirements that apply where you live."
            ),
            LegalSectionData(
                title: "3. Fitness information — not medical advice",
                body: "ATHLTH provides fitness, training and wellness information. It is not a medical service, medical device, emergency service or substitute for professional medical advice, diagnosis or treatment. Training recommendations, recovery indicators and similar features are informational and may be incomplete or inaccurate. Stop exercising and seek appropriate professional help if you have health concerns or symptoms."
            ),
            LegalSectionData(
                title: "4. Health and wearable integrations",
                body: "Apple Health and wearable integrations are optional. ATHLTH can be used without a watch. If you connect Apple Health, Apple Watch or another supported wearable provider, you choose which available data sources and permissions to use. Availability depends on the provider. ATHLTH is designed to keep health-derived data private unless you explicitly choose an allowed sharing action. HealthKit data is not used for advertising and is not sold to advertising platforms, data brokers or information resellers."
            ),
            LegalSectionData(
                title: "5. Workouts and training plans",
                body: "You may create, copy, follow and use training plans and workouts. Plans may contain estimates, targets or content provided by users or third-party exercise sources. You remain responsible for deciding whether a workout is appropriate for you. A plan shared by another user is not professional coaching unless that provider separately represents it as such."
            ),
            LegalSectionData(
                title: "6. Routes and location",
                body: "Route features may use or display location data. Sharing routes can reveal sensitive locations such as your home or workplace. ATHLTH may provide privacy controls such as hiding route start and end areas, but you are responsible for reviewing a route before sharing it."
            ),
            LegalSectionData(
                title: "7. Social features and user content",
                body: "If you post plans, activities, routes, comments, messages or other content, you remain responsible for that content. Do not post unlawful, threatening, abusive, deceptive, infringing or privacy-invasive material. ATHLTH may provide reporting, blocking and moderation tools and may restrict content or accounts when reasonably necessary to operate or protect the service."
            ),
            LegalSectionData(
                title: "8. Spotify and other integrations",
                body: "Third-party integrations are optional and subject to the third party's own terms and privacy practices. A linked Spotify playlist may start when a workout from a linked training plan begins if you enable that behavior. Home Assistant and other integrations are configured separately and are not required to use ATHLTH."
            ),
            LegalSectionData(
                title: "9. Availability and changes",
                body: "ATHLTH may change, add, remove or discontinue features as the product develops. Health, wearable, location, Spotify and third-party functionality may depend on hardware, operating-system permissions, network access, provider approval or third-party services outside ATHLTH's control. A provider shown as planned is not connected until authorization support is enabled."
            ),
            LegalSectionData(
                title: "10. Intellectual property",
                body: "ATHLTH's software, branding, original design and service content are protected by applicable intellectual-property laws. Your own user content remains yours. By making content visible to other users, you grant ATHLTH the limited rights necessary to host, display and deliver that content according to your selected privacy settings."
            ),
            LegalSectionData(
                title: "11. Suspension and deletion",
                body: "You can permanently delete your ATHLTH account from Settings. Account deletion removes the ATHLTH cloud account and associated ATHLTH data except information that must be retained where required by law. ATHLTH may suspend or restrict accounts for serious or repeated violations of these Terms, security threats, unlawful use or abuse of other users."
            ),
            LegalSectionData(
                title: "12. Disclaimers and liability",
                body: "ATHLTH is provided on an as-available basis to the extent permitted by applicable law. Nothing in these Terms excludes rights or remedies that cannot legally be excluded. You are responsible for exercising safely and for verifying information before relying on it."
            ),
            LegalSectionData(
                title: "13. Changes to these Terms",
                body: "These Terms may be updated as ATHLTH changes or legal requirements develop. Material changes should be communicated through the app or another appropriate channel before they take effect where required."
            ),
            LegalSectionData(
                title: "14. Contact",
                body: ATHLTHLegalIdentity.termsContactStatement
            )
        ]
    }

    private var privacySections: [LegalSectionData] {
        [
            LegalSectionData(
                title: "1. Controller and scope",
                body: "\(ATHLTHLegalIdentity.controllerStatement) This Privacy Policy explains how ATHLTH handles information when you use the app, including account information, training data, optional Apple Health or supported wearable data, routes, social features and optional integrations."
            ),
            LegalSectionData(
                title: "2. Account and profile information",
                body: "ATHLTH may process your email address or Sign in with Apple identifier, unique username, display name, profile image, biography, privacy settings, selected goals and account preferences. Optional profile information can include date of birth, sex used for health calculations, height and weight."
            ),
            LegalSectionData(
                title: "3. Apple Health data",
                body: "If you choose to connect Apple Health, ATHLTH may request access to health and fitness categories needed for features you use, such as workouts, workout routes, heart rate, resting heart rate, heart-rate variability, sleep, active energy, walking/running distance, height and body mass. Apple controls the permission sheet, and you can change permissions at any time. ATHLTH may receive less data than requested if you deny or limit access."
            ),
            LegalSectionData(
                title: "4. How HealthKit data is used",
                body: "HealthKit-derived data is used to provide health and fitness functionality to you, such as workout history, recovery context, activity summaries and linked workout metrics. ATHLTH does not use HealthKit data for advertising, marketing profiles or unrelated data mining, and does not sell HealthKit data to advertising platforms, data brokers or information resellers."
            ),
            LegalSectionData(
                title: "5. Workout, plan and exercise data",
                body: "ATHLTH may store workouts, planned sessions, exercises, sets, repetitions, weights, RPE, rest periods, training notes, progress records, achievements and related training data that you create in the app. Some of this data may be linked to a workout from Apple Health, Apple Watch or another wearable provider that you explicitly connect."
            ),
            LegalSectionData(
                title: "6. Routes and location information",
                body: "If you import, create or record a route, ATHLTH may process route coordinates, distance, elevation and related workout information. Route sharing is controlled separately from HealthKit permissions. Location-related information can be sensitive, so route privacy settings should be reviewed before sharing."
            ),
            LegalSectionData(
                title: "7. Social information",
                body: "If social features are used, ATHLTH may process friendship relationships, followers/following, public or friends-only profiles, shared plans, shared routes, challenges, comments, messages and activity visibility. Content you choose to make public can be visible to other users."
            ),
            LegalSectionData(
                title: "8. Wearables and other integrations",
                body: "Optional integrations may require identifiers, authorization tokens or connection state needed to provide the integration. Apple Watch can provide supported workout functionality. Garmin Connect support is prepared but remains inactive until ATHLTH has the required provider authorization. Spotify and Home Assistant are optional. Third-party services process data under their own privacy policies."
            ),
            LegalSectionData(
                title: "9. Why information is processed",
                body: "Information is processed to create and secure accounts, provide requested fitness and health features, save plans and settings, synchronize optional integrations, support social features, prevent abuse, troubleshoot the service and comply with applicable legal obligations. Where law requires consent — particularly for sensitive health data or optional permissions — ATHLTH will rely on the appropriate user choice or consent."
            ),
            LegalSectionData(
                title: "10. Sharing and disclosure",
                body: "ATHLTH does not make HealthKit-derived performance, personal-record, workout-total, recent-activity or training-presence data visible to other users by default. Social sharing controls are opt-in. Information may be shared when you explicitly enable a sharing feature, with processors needed to operate the service, with an integration you choose to connect, or when legally required. HealthKit-derived data is not used or disclosed for advertising or unrelated data mining."
            ),
            LegalSectionData(
                title: "11. Data retention and deletion",
                body: "ATHLTH-owned account, workout, plan, route and social data may be retained while your account is active and for as long as reasonably necessary to provide the service, maintain security or meet legal obligations. You can initiate permanent account deletion from Settings. ATHLTH deletes the cloud account and associated ATHLTH data, subject only to information that must be retained where required by law or unavoidable short-term backup retention. Data stored by Apple Health is controlled separately through Apple."
            ),
            LegalSectionData(
                title: "12. Your choices and rights",
                body: "Depending on where you live, you may have rights to access, correct, export, restrict or delete personal data and to withdraw consent. You can manage HealthKit permissions through Apple, change ATHLTH privacy settings, disable integrations, block users and permanently delete your ATHLTH account from Settings."
            ),
            LegalSectionData(
                title: "13. Security",
                body: "ATHLTH is designed to use appropriate technical and organizational safeguards for account and health-related information. No service can guarantee absolute security. Do not share credentials, and keep your devices and operating systems appropriately secured."
            ),
            LegalSectionData(
                title: "14. Children",
                body: "ATHLTH is intended for people who are legally able to use the service and consent to the relevant data processing in their country or region. If local law requires consent from a parent or guardian, the service must not be used without that consent."
            ),
            LegalSectionData(
                title: "15. Changes to this policy",
                body: "This policy may be updated as ATHLTH develops or legal requirements change. Material changes should be presented through the app or another appropriate notice where required."
            ),
            LegalSectionData(
                title: "16. Privacy contact",
                body: "\(ATHLTHLegalIdentity.privacyContactStatement) Account deletion is available directly in Settings."
            ),
            LegalSectionData(
                title: "17. Optional cloud training backup",
                body: "Cloud training backup is off until you explicitly enable it in Settings > Account & security > Cloud backup. With your consent, ATHLTH stores plans, planned saved routes, goals, exercise libraries, Coach preferences, completed strength logs and iPhone workout summaries with Supabase for backup and restoration. Goals, notes and workout records may reveal health information. Planned routes contain location data. Imported pulse/calorie readings, recorded GPS traces, the Apple Health library, health-profile details and local photos are excluded from these backups. Backup does not make your data public. The current database region is EU North (Stockholm); provider access, support, logs and subprocessors can involve other locations and require separate contractual safeguards. The latest copy from each device and pre-restore recovery copies remain until you delete cloud backups or your account. Turning backup off stops new uploads but does not delete existing copies. Delete cloud backups stops uploads for the account and removes its active backup records; provider disaster-recovery copies expire according to the provider’s retention arrangements. Local app data and Apple Health data are not deleted by this action."
            ),
            LegalSectionData(
                title: "18. Optional Coach history sharing",
                body: "History sharing with Coach is a separate opt-in, off by default. When enabled, requesting a new or adapted plan sends Groq a limited summary of up to the preceding 28 days of available workouts, such as activity type, dates, duration, distance and workout counts. Raw GPS traces, pulse, sleep and HRV readings are excluded from this history summary. Goals, plan information and notes you supply for the requested Coach function are processed separately as part of that request. Cloud backup permission does not authorize Coach history sharing. Turn history sharing off in Settings > Training data & Coach to prevent future history summaries being sent. Withdrawal cannot undo a request already processed."
            ),
            LegalSectionData(
                title: "19. ATHLTH Coach AI chat and optional health sharing",
                body: "ATHLTH Coach AI chat is optional and uses Groq, an external AI provider. Before first use you must actively allow AI chat: messages you type are then sent to Groq to generate answers. You may decline and still use other ATHLTH features. Sleep, heart-rate variability (HRV), resting heart rate, training load, muscle recovery and check-in values are a separate, optional permission that is OFF by default. Even if you allow it, you must select Share health data and confirm every health-aware question before these metrics are sent. A confirmed health-aware question can also include up to 16 preceding chat turns for context; ordinary questions do not include previous turns. You can change health sharing or withdraw AI permission in the Coach menu. Withdrawal stops future requests but cannot undo information already processed by the provider. Chat history is kept locally on your device and can be deleted by starting a new conversation or deleting your account. Information processed by Groq is governed by the provider agreements and retention arrangements; see the current privacy notice and provider information for details."
            ),
            LegalSectionData(
                title: "20. Optional AI analysis within Insights",
                body: "ATHLTH Insights provides locally calculated recovery information without sending those readings to an external AI provider. Personalized automatic AI Insights is a separate, optional feature for eligible accounts, off by default. Before it first processes health data, you must actively choose whether to allow Groq to receive your recovery score, sleep duration, HRV, resting heart rate, training load and minutes, muscle recovery and any energy, stress, soreness and motivation check-ins, including relevant personal baselines. Raw GPS routes are not included in that request. Previous Apple Health authorization or general AI preferences do not authorize this disclosure. If enabled, opening or refreshing Insights can send this limited context to Groq automatically, with a six-hour on-device response cache. You can refuse or withdraw this permission within Insights and continue using locally calculated insights. Withdrawal immediately stops future AI Insights requests and removes the cached response; it cannot reverse information already processed by the provider. Groq documents that some inference data may be temporarily retained for reliability or abuse review for up to 30 days depending on the customer's Data Controls settings, and that customer data can be stored in the United States. ATHLTH must verify its Groq data-processing terms, applicable cross-border safeguards and Zero Data Retention configuration before public rollout."
            ),
        ]
    }
}

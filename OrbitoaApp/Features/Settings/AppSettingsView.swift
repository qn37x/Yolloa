import SwiftData
import SwiftUI

/// Primary App Settings hub covering Account, Preferences, Integrations, and Legal/Reset (UILand Flow #32).
public struct AppSettingsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var modelContext
    @Query private var profiles: [UserProfile]
    @Query private var tasks: [OrbitoaTask]
    @Query private var routines: [RoutineTemplate]
    @Query private var calendars: [CalendarConnection]

    @State private var fallbackViewModel: SettingsViewModel?
    @State private var displayNameDraft: String = ""
    @State private var didSeedNameDraft = false
    private let injectedViewModel: SettingsViewModel?

    public let onOpenAccount: (() -> Void)?
    public let onOpenCalendars: (() -> Void)?
    public let onOpenWidgets: (() -> Void)?
    public let onOpenDesktop: (() -> Void)?
    public let onOpenLegal: (() -> Void)?
    public let onReplayOnboarding: (() -> Void)?

    public init(
        viewModel: SettingsViewModel? = nil,
        onOpenAccount: (() -> Void)? = nil,
        onOpenCalendars: (() -> Void)? = nil,
        onOpenWidgets: (() -> Void)? = nil,
        onOpenDesktop: (() -> Void)? = nil,
        onOpenLegal: (() -> Void)? = nil,
        onReplayOnboarding: (() -> Void)? = nil
    ) {
        self.injectedViewModel = viewModel
        self.onOpenAccount = onOpenAccount
        self.onOpenCalendars = onOpenCalendars
        self.onOpenWidgets = onOpenWidgets
        self.onOpenDesktop = onOpenDesktop
        self.onOpenLegal = onOpenLegal
        self.onReplayOnboarding = onReplayOnboarding
        _fallbackViewModel = State(initialValue: viewModel == nil ? SettingsViewModel() : nil)
    }

    private var activeViewModel: SettingsViewModel {
        if let injectedViewModel {
            return injectedViewModel
        }
        if let fallbackViewModel {
            return fallbackViewModel
        }
        return SettingsViewModel()
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OrbitoaSpacing.lg) {
                feedbackBanner
                accountSection
                preferencesSection
                integrationsSection
                supportAndLegalSection
            }
            .padding(OrbitoaSpacing.md)
        }
        .background(OrbitoaColor.canvas.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            syncDraftNameIfNeeded()
        }
        .alert("Reset demo workspace?", isPresented: resetAlertBinding) {
            Button("Reset Demo Data", role: .destructive) {
                performResetDemoWorkspace()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "This restores the sample tasks, routines, calendars, and profile defaults "
                    + "on this device."
            )
        }
    }
}

private extension AppSettingsView {
    var resetAlertBinding: Binding<Bool> {
        Binding(
            get: { activeViewModel.isShowingResetConfirmation },
            set: { activeViewModel.isShowingResetConfirmation = $0 }
        )
    }

    @ViewBuilder
    var feedbackBanner: some View {
        if let error = activeViewModel.errorMessage, !error.isEmpty {
            SettingsFeedbackBanner(text: error, isError: true)
                .orbitoaAutoDismiss(id: "err-\(error)", after: .seconds(4.5)) {
                    activeViewModel.errorMessage = nil
                }
        } else if let status = activeViewModel.statusMessage, !status.isEmpty {
            SettingsFeedbackBanner(text: status, isError: false)
                .orbitoaAutoDismiss(id: "status-\(status)", after: .seconds(3.5)) {
                    activeViewModel.statusMessage = nil
                }
        }
    }

    var accountSection: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.xs) {
            sectionHeader("ACCOUNT")
            SettingsAccountProCard(
                profile: profiles.first,
                onOpenAccount: onOpenAccount
            )
        }
    }

    @ViewBuilder
    var preferencesSection: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.xs) {
            sectionHeader("PREFERENCES")
            if let profile = profiles.first {
                SettingsPreferencesCard(
                    displayNameDraft: $displayNameDraft,
                    profile: profile,
                    handlers: preferenceHandlers(for: profile)
                )
            } else {
                missingProfileCard
            }
        }
    }

    var missingProfileCard: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.sm) {
            Text("No active profile yet")
                .font(OrbitoaTypography.cardTitle)
                .foregroundStyle(OrbitoaColor.primaryInk)

            Text("Create a local profile or reset demo data to customize preferences.")
                .font(OrbitoaTypography.caption)
                .foregroundStyle(OrbitoaColor.secondaryInk)

            OrbitoaSecondaryButton(title: "Create Local Profile", leadingSystemImage: "person.badge.plus") {
                let profile = UserProfile()
                modelContext.insert(profile)
                modelContext.orbitoaSave(operation: "AppSettingsView")
                displayNameDraft = profile.displayName
            }
        }
        .padding(OrbitoaSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .orbitoaCardStyle()
    }

    var integrationsSection: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.xs) {
            sectionHeader("INTEGRATIONS")

            navDestinationRow(
                card: SettingsNavRowCard(
                    title: "Calendar Sync",
                    subtitle: "Apple EventKit and Google Calendar overlays",
                    systemImage: "calendar",
                    badgeColor: .mint,
                    trailingBadge: "\(calendars.filter(\.isEnabled).count) active"
                ),
                callback: onOpenCalendars
            ) {
                CalendarSettingsView()
            }

            navDestinationRow(
                card: SettingsNavRowCard(
                    title: "Widgets & Live Activities",
                    subtitle: "Home Screen, Lock Screen, and Dynamic Island",
                    systemImage: "square.grid.2x2.fill",
                    badgeColor: .sky
                ),
                callback: onOpenWidgets
            ) {
                WidgetGalleryGuideView()
            }

            navDestinationRow(
                card: SettingsNavRowCard(
                    title: "Desktop Companion",
                    subtitle: "Pair with app.orbitoa.demo using a 6-character code",
                    systemImage: "desktopcomputer",
                    badgeColor: .lavender,
                    trailingBadge: activeViewModel.desktopSession.code
                ),
                callback: onOpenDesktop
            ) {
                DesktopCompanionView(viewModel: activeViewModel)
            }
        }
    }

    var supportAndLegalSection: some View {
        VStack(alignment: .leading, spacing: OrbitoaSpacing.xs) {
            sectionHeader("SUPPORT & LEGAL")

            navDestinationRow(
                card: SettingsNavRowCard(
                    title: "Privacy, Terms & Data Safety",
                    subtitle: "Local-first storage details, privacy terms, and licenses",
                    systemImage: "hand.raised.fill",
                    badgeColor: .sage
                ),
                callback: onOpenLegal
            ) {
                LegalPrivacyView()
            }

            Button {
                _ = activeViewModel.exportLocalSummaryJSON(
                    profile: profiles.first,
                    tasks: tasks,
                    routines: routines
                )
            } label: {
                SettingsNavRowCard(
                    title: "Export Local Summary (JSON)",
                    subtitle: "Prepare non-secret counts, planning style, and streak summary",
                    systemImage: "square.and.arrow.up",
                    badgeColor: .butter
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Export local summary JSON")

            Button {
                replayOnboarding()
            } label: {
                SettingsNavRowCard(
                    title: "Replay Onboarding",
                    subtitle: "Revisit personalization, routine chips, and gentle setup",
                    systemImage: "sparkles",
                    badgeColor: .peach
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Replay onboarding")

            Button {
                activeViewModel.isShowingResetConfirmation = true
            } label: {
                SettingsNavRowCard(
                    title: "Reset Demo Data",
                    subtitle: "Restore sample tasks, routines, calendars, and defaults",
                    systemImage: "arrow.counterclockwise",
                    badgeColor: .blush,
                    isDestructive: true
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reset demo data")
        }
    }

    func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(OrbitoaTypography.sectionPill)
            .tracking(0.8)
            .foregroundStyle(OrbitoaColor.secondaryInk)
            .padding(.top, OrbitoaSpacing.xxs)
    }

    @ViewBuilder
    func navDestinationRow<Destination: View>(
        card: SettingsNavRowCard,
        callback: (() -> Void)?,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        if let callback {
            Button(action: callback) {
                card
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink {
                destination()
            } label: {
                card
            }
            .buttonStyle(.plain)
        }
    }

    func preferenceHandlers(for profile: UserProfile) -> SettingsPreferencesHandlers {
        SettingsPreferencesHandlers(
            onSaveName: {
                activeViewModel.updateDisplayName(displayNameDraft, profile: profile, in: modelContext)
            },
            onSelectAppearance: { appearance in
                activeViewModel.updateAppearance(appearance, profile: profile, in: modelContext)
            },
            onSelectPlanningStyle: { style in
                activeViewModel.updatePlanningStyle(style, profile: profile, in: modelContext)
            },
            onToggle24HourClock: { enabled in
                activeViewModel.updateUse24HourClock(enabled, profile: profile, in: modelContext)
            },
            onToggleNotifications: { enabled in
                activeViewModel.updateNotificationsEnabled(enabled, profile: profile, in: modelContext)
            },
            onToggleHaptics: { enabled in
                activeViewModel.updateHapticsEnabled(enabled, profile: profile, in: modelContext)
            },
            onSelectSoundscape: { soundscape in
                activeViewModel.updatePreferredSoundscape(soundscape, profile: profile, in: modelContext)
            }
        )
    }

    func syncDraftNameIfNeeded() {
        guard !didSeedNameDraft, let profile = profiles.first else {
            return
        }
        displayNameDraft = profile.displayName
        didSeedNameDraft = true
    }

    func replayOnboarding() {
        if let onReplayOnboarding {
            onReplayOnboarding()
            return
        }
        if let profile = profiles.first {
            profile.hasCompletedOnboarding = false
            modelContext.orbitoaSave(operation: "AppSettingsView")
        }
        activeViewModel.statusMessage = "Onboarding marked ready to replay."
    }

    func performResetDemoWorkspace() {
        let didReset = activeViewModel.resetDemoWorkspace(in: modelContext)
        guard didReset else {
            return
        }
        let refreshedName = (try? modelContext.fetch(FetchDescriptor<UserProfile>()).first?.displayName)
            ?? "Orbitoa Friend"
        if reduceMotion {
            displayNameDraft = refreshedName
        } else {
            withAnimation(.snappy(duration: 0.2)) {
                displayNameDraft = refreshedName
            }
        }
    }
}

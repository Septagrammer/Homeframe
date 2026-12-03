import SwiftUI
#if targetEnvironment(macCatalyst)
import UIKit
#endif

@main
struct HomeframeApp: App {
    @StateObject private var homeStore: HomeStore
    @State private var isPresentingFirstLaunchSetup: Bool
    @State private var didStartHomeKitAlertSupportOperation = false
    @AppStorage("themePreference") private var themePreference = AppTheme.system.rawValue
    @AppStorage("accentColor") private var accentColor = AppAccent.orange.rawValue

    init() {
        // The hosted XCTest bundle launches this `App` too. Exit before any
        // Keychain read, UserDefaults migration or integration startup, or a
        // normal unit-test run can present real Home/local-network prompts.
        if AppRuntimeEnvironment.isAutomatedTest() {
            _homeStore = StateObject(wrappedValue: HomeStore(
                startAppleHome: false,
                startExternalIntegrations: false
            ))
            _isPresentingFirstLaunchSetup = State(initialValue: false)
            return
        }

        let defaults = UserDefaults.standard
        let preferenceKeys = [
            "showSourceBadges",
            "themePreference",
            "accentColor",
            "sceneUseCounts",
            "homeframe.integrationHomeID",
            "homeframe.appleHomeAssistantDeviceLinks",
        ]
        let evidence = OnboardingLegacyEvidence(
            hasHomeframePreferences: preferenceKeys.contains { defaults.object(forKey: $0) != nil },
            hasHomeAssistantConfiguration: HomeAssistantBridge.hasApplicationConfiguration,
            hasPhilipsHueConfiguration: HueBridgeClient.hasApplicationConfiguration
        )
        let decision = OnboardingPolicy.launchDecision(
            completedVersion: defaults.integer(forKey: "homeframe.onboarding.completedVersion"),
            hasInstallationMarker: defaults.bool(forKey: "homeframe.onboarding.installationMarker"),
            legacyEvidence: evidence
        )
        defaults.set(true, forKey: "homeframe.onboarding.installationMarker")
        if decision == .migrateLegacyInstall {
            defaults.set(OnboardingPolicy.currentVersion, forKey: "homeframe.onboarding.completedVersion")
            defaults.set(AppleHomeSetupPreference.enabled.rawValue, forKey: "homeframe.appleHomePreference")
        }
        if decision == .continueNormally,
           defaults.string(forKey: "homeframe.appleHomePreference") == nil {
            defaults.set(AppleHomeSetupPreference.enabled.rawValue, forKey: "homeframe.appleHomePreference")
        }

        let applePreference = AppleHomeSetupPreference(
            rawValue: defaults.string(forKey: "homeframe.appleHomePreference") ?? ""
        ) ?? .undecided
        let shouldPresentSetup = decision == .present
        let store = HomeStore(
            startAppleHome: !shouldPresentSetup && applePreference != .skipped,
            startExternalIntegrations: OnboardingPolicy.startsExternalIntegrations(for: decision)
        )
        _homeStore = StateObject(wrappedValue: store)
        _isPresentingFirstLaunchSetup = State(initialValue: shouldPresentSetup)
    }

    var body: some Scene {
        WindowGroup("Homeframe") {
            Group {
                if isPresentingFirstLaunchSetup {
                    IntegrationSetupView(
                        homeStore: homeStore,
                        mode: .firstLaunch,
                        onFinish: completeFirstLaunchSetup
                    )
                    .transition(.opacity)
                } else {
                    ContentView()
                        .transition(.opacity)
                }
            }
                .animation(.easeInOut(duration: 0.24), value: isPresentingFirstLaunchSetup)
                .environmentObject(homeStore)
                .environmentObject(homeStore.controlState)
                .tint(AppAccent(rawValue: accentColor)?.color ?? .orange)
                .preferredColorScheme(AppTheme(rawValue: themePreference)?.colorScheme)
                .onAppear {
                    #if targetEnvironment(macCatalyst)
                    // Catalyst controls the native title-bar font. Hide its
                    // unstyleable title and let the dashboard own the single,
                    // consistently styled Homeframe heading.
                    UIApplication.shared.connectedScenes
                        .compactMap { $0 as? UIWindowScene }
                        .forEach { $0.titlebar?.titleVisibility = .hidden }
                    #endif
                }
                .task {
                    guard !didStartHomeKitAlertSupportOperation,
                          HomeKitAlertSupportLaunchPolicy.shouldRun(
                              arguments: ProcessInfo.processInfo.arguments,
                              isAutomatedTest: AppRuntimeEnvironment.isAutomatedTest()
                          ) else { return }
                    didStartHomeKitAlertSupportOperation = true
                    let deadline = Date().addingTimeInterval(30)
                    while !homeStore.homeAssistantConnectionVerified,
                          Date() < deadline,
                          !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 250_000_000)
                    }
                    guard !Task.isCancelled else { return }
                    homeStore.configureAppleHomeAlerts()
                }
        }
    }

    private func completeFirstLaunchSetup() {
        let defaults = UserDefaults.standard
        defaults.set(OnboardingPolicy.currentVersion, forKey: "homeframe.onboarding.completedVersion")
        defaults.set(IntegrationSetupStepPersistence.welcome, forKey: "homeframe.onboarding.currentStep")
        withAnimation(.easeInOut(duration: 0.24)) {
            isPresentingFirstLaunchSetup = false
        }
    }
}

/// Kept outside the private setup-step enum so app wiring can reset a finished
/// flow without depending on the view's internal navigation representation.
private enum IntegrationSetupStepPersistence {
    static let welcome = 0
}

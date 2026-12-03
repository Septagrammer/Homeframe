import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum IntegrationSetupMode {
    case firstLaunch
    case reconfigure
}

enum IntegrationProvider: Hashable {
    case appleHome
    case homeAssistant
    case philipsHue
}

private enum IntegrationSetupStep: Int, CaseIterable {
    case welcome
    case appleHome
    case homeAssistant
    case philipsHue
    case summary

    var symbol: String {
        switch self {
        case .welcome: "house.fill"
        case .appleHome: "homekit"
        case .homeAssistant: "server.rack"
        case .philipsHue: "lightbulb.led.wide.fill"
        case .summary: "checkmark.circle.fill"
        }
    }
}

/// One shared connection flow powers both first launch and Settings. Provider
/// calls stay in `HomeStore`; this view only owns navigation and draft input.
struct IntegrationSetupView: View {
    @ObservedObject var homeStore: HomeStore
    let mode: IntegrationSetupMode
    let onFinish: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @AppStorage("homeframe.onboarding.currentStep") private var persistedStep = 0
    @AppStorage("homeframe.appleHomePreference") private var appleHomePreference = AppleHomeSetupPreference.undecided.rawValue
    @State private var step: IntegrationSetupStep
    @State private var homeAssistantURL: String
    @State private var homeAssistantToken = ""

    private var isCompact: Bool {
        horizontalSizeClass == .compact
    }

    init(
        homeStore: HomeStore,
        mode: IntegrationSetupMode,
        initialProvider: IntegrationProvider? = nil,
        onFinish: @escaping () -> Void
    ) {
        self.homeStore = homeStore
        self.mode = mode
        self.onFinish = onFinish
        let savedStep = UserDefaults.standard.integer(forKey: "homeframe.onboarding.currentStep")
        let initialStep: IntegrationSetupStep
        if mode == .firstLaunch {
            initialStep = IntegrationSetupStep(rawValue: savedStep) ?? .welcome
        } else {
            switch initialProvider {
            case .appleHome: initialStep = .appleHome
            case .homeAssistant: initialStep = .homeAssistant
            case .philipsHue: initialStep = .philipsHue
            case nil: initialStep = .welcome
            }
        }
        _step = State(initialValue: initialStep)
        _homeAssistantURL = State(initialValue: homeStore.homeAssistantConfiguredEndpoint ?? "")
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.accentColor.opacity(0.15), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                progressHeader
                Divider().opacity(0.45)
                ScrollView {
                    stepContent
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(isCompact ? 20 : 32)
                }
                Divider().opacity(0.45)
                footer
            }
            // Restored Catalyst windows can be narrower than the preferred
            // wizard size. Max constraints keep every action reachable rather
            // than pushing the card beyond the viewport. Compact iPhone uses
            // smaller outer margins and a flexible height so Dynamic Type and
            // the software keyboard never clip actions.
            .frame(
                maxWidth: CGFloat(AdaptivePresentation.setupWizardMaxWidth),
                maxHeight: isCompact ? nil : CGFloat(AdaptivePresentation.setupWizardMaxHeight)
            )
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 30, y: 14)
            .padding(isCompact ? 16 : 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: step) { _, newStep in
            if mode == .firstLaunch { persistedStep = newStep.rawValue }
        }
        .onChange(of: homeStore.homeAssistantConfiguredEndpoint) { _, endpoint in
            guard let endpoint else { return }
            homeAssistantURL = endpoint
            homeAssistantToken = ""
        }
    }

    private var progressHeader: some View {
        HStack(spacing: 10) {
            ForEach(IntegrationSetupStep.allCases, id: \.rawValue) { item in
                Image(systemName: item.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(item.rawValue <= step.rawValue ? Color.accentColor : Color.secondary)
                    .frame(width: 32, height: 32)
                    .background(
                        (item == step ? Color.accentColor.opacity(0.16) : Color.clear),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                    .accessibilityHidden(true)
                if item != IntegrationSetupStep.allCases.last {
                    Rectangle()
                        .fill(item.rawValue < step.rawValue ? Color.accentColor.opacity(0.65) : Color.secondary.opacity(0.22))
                        .frame(height: 2)
                }
            }
        }
        .padding(.horizontal, isCompact ? 20 : 28)
        .padding(.vertical, isCompact ? 14 : 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.setupProgress(step.rawValue + 1, total: IntegrationSetupStep.allCases.count))
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .welcome:
            setupHeader(
                title: mode == .firstLaunch ? L10n.setupWelcomeTitle : L10n.setupConnectionsTitle,
                description: mode == .firstLaunch ? L10n.setupWelcomeDescription : L10n.setupConnectionsDescription,
                symbol: "house.and.flag.fill"
            )
            providerOverview
        case .appleHome:
            setupHeader(
                title: L10n.setupAppleHomeTitle,
                description: L10n.setupAppleHomeDescription,
                symbol: "homekit"
            )
            statusCard(
                title: appleHomeStatusTitle,
                description: appleHomeStatusDescription,
                symbol: appleHomeStatusSymbol,
                colour: appleHomeStatusColour
            )
            VStack(spacing: 12) {
                if homeStore.appleHomeAuthorizationDetermined && !homeStore.appleHomeAuthorized {
                    primaryAction(L10n.openSystemSettings, symbol: "gear") { openSystemSettings() }
                } else if !homeStore.appleHomeAuthorized {
                    primaryAction(L10n.connectAppleHome, symbol: "homekit") {
                        appleHomePreference = AppleHomeSetupPreference.enabled.rawValue
                        homeStore.requestAppleHomeAccess()
                    }
                    .disabled(homeStore.appleHomeConnectionEnabled && !homeStore.appleHomeAuthorizationDetermined)
                }
                if homeStore.appleHomeConnectionEnabled && !homeStore.appleHomeAuthorizationDetermined {
                    Label {
                        Text("Waiting for the system permission response")
                    } icon: {
                        ProgressView().controlSize(.small)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }
        case .homeAssistant:
            setupHeader(
                title: L10n.setupHomeAssistantTitle,
                description: L10n.setupHomeAssistantDescription,
                symbol: "server.rack"
            )
            VStack(alignment: .leading, spacing: 12) {
                TextField(L10n.homeAssistantURL, text: $homeAssistantURL)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField(L10n.homeAssistantToken, text: $homeAssistantToken)
                    .textFieldStyle(.roundedBorder)
                    .textContentType(.password)
                Text(L10n.setupHomeAssistantTokenHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let error = homeStore.homeAssistantConfigurationError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color.red.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                } else if homeStore.homeAssistantConnectionVerified {
                    Label(L10n.setupConnectionVerified, systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.green)
                } else if homeStore.homeAssistantConfiguredEndpoint != nil {
                    Label(L10n.setupSavedNotVerified, systemImage: "clock.badge.exclamationmark")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    Button(L10n.homeAssistantConnect) {
                        homeStore.configureHomeAssistant(
                            baseURL: homeAssistantURL,
                            token: homeAssistantToken
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: isCompact ? 44 : 0)
                    .disabled(
                        homeStore.homeAssistantConfigurationInProgress
                            || homeAssistantURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                    if homeStore.homeAssistantConfigurationInProgress {
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .padding(isCompact ? 16 : 20)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        case .philipsHue:
            setupHeader(
                title: L10n.setupHueTitle,
                description: L10n.setupHueDescription,
                symbol: "lightbulb.led.wide.fill"
            )
            statusCard(
                title: hueStatusTitle,
                description: hueStatusDescription,
                symbol: hueStatusSymbol,
                colour: hueStatusColour
            )
            if !hueIsVerified {
                VStack(alignment: .leading, spacing: 14) {
                    instructionRow(number: 1, text: "Keep your iPhone or Mac on the same network as the Hue Bridge.")
                    instructionRow(number: 2, text: "Press the round button on top of the bridge when Homeframe asks.")
                    primaryAction(hueButtonTitle, symbol: "antenna.radiowaves.left.and.right") {
                        if case .stale = homeStore.hueBridgeConnectionState {
                            homeStore.retryPhilipsHueBridgeRefresh()
                        } else {
                            homeStore.connectPhilipsHueBridge()
                        }
                    }
                    .disabled(hueIsBusy)
                    if hueIsBusy {
                        Label {
                            Text("Looking for the bridge and waiting for its button")
                        } icon: {
                            ProgressView().controlSize(.small)
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(isCompact ? 16 : 18)
                .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        case .summary:
            setupHeader(
                title: L10n.setupReadyTitle,
                description: L10n.setupReadyDescription,
                symbol: "checkmark.seal.fill"
            )
            VStack(spacing: 12) {
                summaryRow("Apple Home", status: appleHomeSummaryStatus, symbol: "homekit")
                summaryRow("Home Assistant", status: homeAssistantSummaryStatus, symbol: "server.rack")
                summaryRow("Philips Hue", status: hueSummaryStatus, symbol: "lightbulb.led.wide.fill")
            }
        }
    }

    private var providerOverview: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                overviewRow("Apple Home", description: L10n.setupAppleHomeShort, symbol: "homekit")
                Divider().padding(.leading, 56)
                overviewRow("Home Assistant", description: L10n.setupHomeAssistantShort, symbol: "server.rack")
                Divider().padding(.leading, 56)
                overviewRow("Philips Hue", description: L10n.setupHueShort, symbol: "lightbulb.led.wide.fill")
            }
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            CredentialTransferPanel(homeStore: homeStore, isCompact: isCompact)
        }
    }

    private func setupHeader(title: String, description: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.system(size: isCompact ? 25 : 28, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: isCompact ? 52 : 58, height: isCompact ? 52 : 58)
                .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                Text(title)
                    .font(.system(size: isCompact ? 24 : 28, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(description)
                    .font(isCompact ? .subheadline : .body)
                    .foregroundStyle(Color.primary.opacity(0.64))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.bottom, isCompact ? 16 : 24)
    }

    private func overviewRow(_ title: String, description: String, symbol: String) -> some View {
        HStack(spacing: isCompact ? 12 : 16) {
            Image(systemName: symbol)
                .font(.system(size: isCompact ? 17 : 20, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: isCompact ? 32 : 36, height: isCompact ? 32 : 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(description)
                    .font(isCompact ? .caption : .subheadline)
                    .foregroundStyle(Color.primary.opacity(0.62))
                    .lineLimit(isCompact ? 1 : 2)
            }
            Spacer()
        }
        .padding(.horizontal, isCompact ? 12 : 16)
        .padding(.vertical, isCompact ? 9 : 14)
    }

    private func statusCard(
        title: String,
        description: String,
        symbol: String,
        colour: Color
    ) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(colour)
                .frame(width: 38, height: 38)
                .background(colour.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(Color.primary.opacity(0.64))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(18)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.bottom, 18)
    }

    private func primaryAction(
        _ title: String,
        symbol: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(minHeight: isCompact ? 48 : 44)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private func instructionRow(number: Int, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(String(number))
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 26, height: 26)
                .background(Color.accentColor.opacity(0.13), in: Circle())
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Color.primary.opacity(0.64))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func summaryRow(_ title: String, status: IntegrationSetupSummaryStatus, symbol: String) -> some View {
        return HStack(spacing: 14) {
            Image(systemName: symbol)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)
            Text(title).font(.headline)
            Spacer()
            Label(
                summaryTitle(status),
                systemImage: summarySymbol(status)
            )
            .font(.subheadline.weight(.medium))
            .foregroundStyle(summaryColour(status))
        }
        .padding(16)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private func summaryTitle(_ status: IntegrationSetupSummaryStatus) -> String {
        switch status {
        case .connected: L10n.setupConnected
        case .saved: L10n.setupSavedNotVerified
        case .failed: L10n.setupConnectionFailed
        case .pending: L10n.setupConnecting
        case .skipped: L10n.setupSkipped
        }
    }

    private func summarySymbol(_ status: IntegrationSetupSummaryStatus) -> String {
        switch status {
        case .connected: "checkmark.circle.fill"
        case .saved: "clock.badge.exclamationmark"
        case .failed: "exclamationmark.triangle.fill"
        case .pending: "clock.fill"
        case .skipped: "minus.circle"
        }
    }

    private func summaryColour(_ status: IntegrationSetupSummaryStatus) -> Color {
        switch status {
        case .connected: .green
        case .failed: Color.red.opacity(0.8)
        case .saved, .pending, .skipped: .secondary
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if step != .welcome {
                Button(L10n.back) { moveBack() }
                    .buttonStyle(.bordered)
                    .frame(minHeight: isCompact ? 44 : 0)
            }
            Spacer()
            switch step {
            case .welcome:
                if mode == .reconfigure {
                    Button(L10n.close) { onFinish() }
                        .buttonStyle(.bordered)
                        .frame(minHeight: isCompact ? 44 : 0)
                }
                Button(L10n.setupStart) { moveForward() }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: isCompact ? 44 : 0)
            case .summary:
                Button(mode == .firstLaunch ? L10n.setupOpenHomeframe : L10n.done) {
                    persistedStep = IntegrationSetupStep.welcome.rawValue
                    onFinish()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .frame(minHeight: isCompact ? 44 : 0)
            default:
                Button(setupOperationInProgress
                    ? L10n.setupConnecting
                    : (providerConnected ? L10n.continueAction : L10n.notNow)) {
                    if step == .appleHome,
                       !homeStore.appleHomeConnectionEnabled,
                       AppleHomeSetupPreference(rawValue: appleHomePreference) != .enabled {
                        appleHomePreference = AppleHomeSetupPreference.skipped.rawValue
                    }
                    moveForward()
                }
                .buttonStyle(.borderedProminent)
                .tint(providerConnected ? Color.accentColor : Color.secondary.opacity(0.7))
                .disabled(setupOperationInProgress)
                .frame(minHeight: isCompact ? 44 : 0)
            }
        }
        .padding(.horizontal, isCompact ? 20 : 28)
        .padding(.vertical, isCompact ? 14 : 18)
    }

    private var providerConnected: Bool {
        switch step {
        case .appleHome: homeStore.appleHomeAuthorized
        case .homeAssistant: homeStore.homeAssistantConnectionVerified
        case .philipsHue: hueIsVerified
        case .welcome, .summary: false
        }
    }

    private var setupOperationInProgress: Bool {
        if step == .homeAssistant { return homeStore.homeAssistantConfigurationInProgress }
        if step == .philipsHue,
           case .discovering = homeStore.hueBridgeConnectionState { return true }
        return false
    }

    private func moveForward() {
        guard let next = IntegrationSetupStep(rawValue: step.rawValue + 1) else { return }
        withAnimation(.easeInOut(duration: 0.22)) { step = next }
    }

    private func moveBack() {
        guard let previous = IntegrationSetupStep(rawValue: step.rawValue - 1) else { return }
        withAnimation(.easeInOut(duration: 0.22)) { step = previous }
    }

    private var appleHomeStatusTitle: String {
        if homeStore.appleHomeAuthorized { return L10n.setupAppleHomeConnected }
        if homeStore.appleHomeAuthorizationDetermined { return L10n.setupAppleHomeDenied }
        if homeStore.appleHomeConnectionEnabled { return L10n.setupWaitingForPermission }
        return L10n.setupNotConnected
    }

    private var appleHomeStatusDescription: String {
        if homeStore.appleHomeAuthorized { return L10n.setupAppleHomeConnectedDescription }
        if homeStore.appleHomeAuthorizationDetermined { return L10n.homeAccessDeniedDescription }
        if homeStore.appleHomeConnectionEnabled { return L10n.homeAccessDescription }
        return L10n.setupAppleHomeNotConnectedDescription
    }

    private var appleHomeStatusSymbol: String {
        homeStore.appleHomeAuthorized ? "checkmark.circle.fill" :
            (homeStore.appleHomeAuthorizationDetermined ? "exclamationmark.triangle.fill" : "homekit")
    }

    private var appleHomeStatusColour: Color {
        homeStore.appleHomeAuthorized ? .green :
            (homeStore.appleHomeAuthorizationDetermined ? Color.red.opacity(0.8) : Color.accentColor)
    }

    private var hueIsVerified: Bool {
        if case .ready = homeStore.hueBridgeConnectionState { return true }
        return false
    }

    private var appleHomeSummaryStatus: IntegrationSetupSummaryStatus {
        IntegrationSetupSummaryResolver.resolve(
            connectionStatus: IntegrationConnectionStatusResolver.appleHome(
                connectionEnabled: homeStore.appleHomeConnectionEnabled,
                authorizationDetermined: homeStore.appleHomeAuthorizationDetermined,
                authorized: homeStore.appleHomeAuthorized
            )
        )
    }

    private var homeAssistantSummaryStatus: IntegrationSetupSummaryStatus {
        IntegrationSetupSummaryResolver.resolve(
            connectionStatus: IntegrationConnectionStatusResolver.homeAssistant(
                hasConfiguration: homeStore.homeAssistantConfiguredEndpoint != nil,
                verified: homeStore.homeAssistantConnectionVerified,
                configurationInProgress: homeStore.homeAssistantConfigurationInProgress
            ),
            attemptFailed: homeStore.homeAssistantConfigurationError != nil
        )
    }

    private var hueSummaryStatus: IntegrationSetupSummaryStatus {
        let phase: HueIntegrationConnectionPhase
        let attemptFailed: Bool
        switch homeStore.hueBridgeConnectionState {
        case .notConnected:
            phase = .notConnected
            attemptFailed = false
        case .discovering, .retrying, .needsLinkButton:
            phase = .connecting
            attemptFailed = false
        case .ready:
            phase = .ready
            attemptFailed = false
        case .stale:
            phase = .stale
            attemptFailed = false
        case .failed:
            phase = .failed
            attemptFailed = true
        }
        return IntegrationSetupSummaryResolver.resolve(
            connectionStatus: IntegrationConnectionStatusResolver.philipsHue(
                phase: phase,
                hasStoredConfiguration: homeStore.hueBridgeHasStoredConfiguration
            ),
            attemptFailed: attemptFailed
        )
    }

    private var hueIsBusy: Bool {
        switch homeStore.hueBridgeConnectionState {
        case .discovering, .retrying: true
        default: false
        }
    }

    private var hueButtonTitle: String {
        switch homeStore.hueBridgeConnectionState {
        case .stale: L10n.retry
        case .needsLinkButton: L10n.connectHueAfterButton
        case .discovering, .retrying: L10n.findingHue
        default: L10n.connectHue
        }
    }

    private var hueStatusTitle: String {
        switch homeStore.hueBridgeConnectionState {
        case .ready: L10n.setupConnectionVerified
        case .discovering, .retrying: L10n.findingHue
        case .needsLinkButton: L10n.setupHueButtonRequired
        case .stale: L10n.setupHueTemporarilyUnavailable
        case .failed: L10n.setupConnectionFailed
        case .notConnected: L10n.setupNotConnected
        }
    }

    private var hueStatusDescription: String {
        switch homeStore.hueBridgeConnectionState {
        case .ready: L10n.hueDirectReady
        case .notConnected: L10n.hueNotConnected
        case .discovering: L10n.findingHueStatus
        case .retrying(let message, let attempt): L10n.hueRetrying(message, attempt: attempt)
        case .stale(let message): L10n.hueStale(message)
        case .needsLinkButton: L10n.hueLinkButtonRequired
        case .failed(let message): message
        }
    }

    private var hueStatusSymbol: String {
        switch homeStore.hueBridgeConnectionState {
        case .ready: "checkmark.circle.fill"
        case .failed, .stale: "exclamationmark.triangle.fill"
        default: "lightbulb.led.wide.fill"
        }
    }

    private var hueStatusColour: Color {
        switch homeStore.hueBridgeConnectionState {
        case .ready: .green
        case .failed, .stale: Color.red.opacity(0.8)
        default: Color.accentColor
        }
    }

    private func openSystemSettings() {
        // Catalyst keeps its existing System Settings route; on iPhone/iPad
        // the same supported app-settings URL opens this app's Settings page.
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

struct CredentialTransferPanel: View {
    @ObservedObject var homeStore: HomeStore
    let isCompact: Bool

    private var isBusy: Bool {
        switch homeStore.credentialTransferState {
        case .preparing, .importing: true
        default: false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "iphone.and.arrow.forward")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 42, height: 42)
                    .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(panelTitle)
                        .font(.headline)
                    Text(panelDescription)
                        .font(isCompact ? .caption : .subheadline)
                        .foregroundStyle(Color.primary.opacity(0.62))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            transferStatus

            Button {
#if targetEnvironment(macCatalyst)
                homeStore.prepareCredentialTransfer()
#else
                homeStore.importCredentialTransfer()
#endif
            } label: {
                Label(actionTitle, systemImage: actionSymbol)
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: isCompact ? 48 : 44)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isBusy)
        }
        .padding(isCompact ? 14 : 18)
        .background(Color.accentColor.opacity(0.075), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder
    private var transferStatus: some View {
        switch homeStore.credentialTransferState {
        case .idle:
            EmptyView()
        case .preparing:
            statusLabel("Preparing the encrypted transfer…", symbol: "arrow.triangle.2.circlepath", colour: .secondary, progress: true)
        case .ready(let expiresAt, let providers):
            statusLabel(
                "Ready for \(providerNames(providers)) until \(expiresAt.formatted(date: .omitted, time: .shortened)).",
                symbol: "checkmark.circle.fill",
                colour: .green
            )
        case .importing:
            statusLabel("Verifying the transferred connections…", symbol: "arrow.triangle.2.circlepath", colour: .secondary, progress: true)
        case .imported(let providers):
            statusLabel("Imported and verified \(providerNames(providers)).", symbol: "checkmark.circle.fill", colour: .green)
        case .partial(let imported, let failed):
            statusLabel(
                "Imported \(providerNames(imported)); \(providerNames(failed)) could not be verified. Existing connections were kept.",
                symbol: "exclamationmark.triangle.fill",
                colour: .orange
            )
        case .failed(let message):
            statusLabel(message, symbol: "exclamationmark.triangle.fill", colour: Color.red.opacity(0.85))
        }
    }

    private func statusLabel(
        _ text: String,
        symbol: String,
        colour: Color,
        progress: Bool = false
    ) -> some View {
        HStack(alignment: .top, spacing: 9) {
            if progress {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: symbol)
            }
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
        .foregroundStyle(colour)
    }

    private var actionTitle: String {
#if targetEnvironment(macCatalyst)
        switch homeStore.credentialTransferState {
        case .ready: "Replace transfer"
        case .preparing: "Preparing…"
        default: "Prepare transfer"
        }
#else
        switch homeStore.credentialTransferState {
        case .importing: "Importing…"
        case .partial, .failed: "Try import again"
        default: "Import from Mac"
        }
#endif
    }

    private var panelTitle: String {
#if targetEnvironment(macCatalyst)
        "Set up your iPhone"
#else
        "Use connections from your Mac"
#endif
    }

    private var panelDescription: String {
#if targetEnvironment(macCatalyst)
        "Make your verified Home Assistant and Philips Hue connections available for one hour through iCloud Keychain."
#else
        "Import Home Assistant and Philips Hue without entering their credentials again."
#endif
    }

    private var actionSymbol: String {
#if targetEnvironment(macCatalyst)
        "iphone.and.arrow.forward"
#else
        "square.and.arrow.down"
#endif
    }

    private func providerNames(_ providers: Set<CredentialTransferProvider>) -> String {
        providers.map(\.displayName).sorted().joined(separator: " and ")
    }
}

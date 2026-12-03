import Foundation
import HomeKit
import OSLog

private enum HomeStoreError: LocalizedError {
    case homeNotFound
    case accessoryNotFound
    case nameRequired
    case operationInProgress
    case homeAssistantSnapshotStale

    var errorDescription: String? {
        switch self {
        case .homeNotFound: "Apple Home was not found."
        case .accessoryNotFound: "Apple Home accessory was not found."
        case .nameRequired: "A device name is required."
        case .operationInProgress: L10n.operationInProgress
        case .homeAssistantSnapshotStale: L10n.homeAssistantDataStale
        }
    }
}

struct HomeSnapshot: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let rooms: [RoomSnapshot]
    let accessories: [AccessorySnapshot]
    let scenes: [SceneSnapshot]
}

struct RoomSnapshot: Codable, Identifiable, Equatable {
    let id: String
    let name: String
}

struct SceneSnapshot: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let roomID: String?
    let roomIDs: [String]
    let actionCount: Int
    let isExecuting: Bool
    /// Saved colours from all lights participating in the scene, in a stable
    /// order. The UI uses the full palette for the scene gradient.
    let accents: [SceneAccent]

    var accent: SceneAccent? { accents.first }
}

struct AccessorySnapshot: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    /// HomeKit's UUID is the sole room identity. `room` remains display-only;
    /// duplicate or renamed room labels must never affect grouping or writes.
    let roomID: String?
    let room: String?
    let category: String
    let reachable: Bool
    let bridged: Bool
    let bridge: String?
    let bridgeID: String?
    let bridgeManufacturer: String?
    let bridgeModel: String?
    let isHomeAssistantProxy: Bool
    let manufacturer: String?
    let model: String?
    let hasPowerControl: Bool
    let powerState: Bool?
    let hasCoverControl: Bool
    let coverPosition: Int?
    let hasBrightnessControl: Bool
    let brightness: Double?
    let hasColorControl: Bool
    let hue: Double?
    let saturation: Double?
    let hasColorTemperatureControl: Bool
    let colorTemperature: Double?
    let colorTemperatureMinimum: Double?
    let colorTemperatureMaximum: Double?
    let details: [DeviceDetail]
    let services: [String]
}

@MainActor
final class ControlState: ObservableObject {
    @Published var pendingAccessoryIDs: Set<String> = []
    @Published var pendingHomeAssistantEntityIDs: Set<String> = []
    @Published var pendingSceneIDs: Set<String> = []
    @Published var pendingHueSceneIDs: Set<String> = []
}

@MainActor
final class HomeStore: NSObject, ObservableObject, @preconcurrency HMHomeManagerDelegate, @preconcurrency HMHomeDelegate, @preconcurrency HMAccessoryDelegate {
    private static let logger = Logger(
        subsystem: "dev.pavlo.AppleHomeCompanion",
        category: "HomeAssistantDashboard"
    )
    @Published private(set) var homes: [HomeSnapshot] = []
    @Published private(set) var homeAssistantDevices: [HomeAssistantDevice] = []
    /// HA records already represented by an ambiguous Apple Home multiset.
    /// These are presentation shadows only and never authorize cross-source
    /// control, rename, move or removal of an arbitrary Apple accessory.
    @Published private(set) var homeAssistantPresentationShadowDeviceIDs: Set<String> = []
    @Published private(set) var homeAssistantAreas: [HomeAssistantArea] = []
    @Published private(set) var homeAssistantInventoryReady = false
    @Published private(set) var homeAssistantInitialLoadSettled = false
    @Published private(set) var homeAssistantSnapshotFreshness = HomeAssistantSnapshotFreshness.unavailable
    var homeAssistantControlSnapshotFresh: Bool { homeAssistantSnapshotFreshness.mutation }
    var homeAssistantPresentationSnapshotFresh: Bool { homeAssistantSnapshotFreshness.presentation }
    @Published private(set) var homeAssistantBackedHomeID: String?
    @Published private(set) var hueScenes: [HueBridgeScene] = []
    @Published private(set) var hueBridgeConnectionState: HueBridgeConnectionState = .notConnected
    @Published private(set) var authorizationState = "starting"
    @Published private(set) var ready = false
    @Published private(set) var appleHomeAuthorizationDetermined = false
    @Published private(set) var appleHomeAuthorized = false
    @Published private(set) var appleHomeConnectionEnabled = false
    /// The dashboard presents this immediately as a dismissible error.  A
    /// command must never fail silently just because HomeKit or a local bridge
    /// rejected it after its optimistic UI animation started.
    @Published private(set) var actionError: String?
    /// Separate from `actionError`: a background HA snapshot may fail without
    /// any user command. Keep the last valid snapshot visible but make its
    /// freshness explicit and retry a bounded number of times.
    @Published private(set) var homeAssistantRefreshError: String?
    @Published private(set) var homeAssistantRecoveryAction: HomeAssistantRecoveryAction = .retry
    @Published private(set) var homeAssistantConfiguredEndpoint: String?
    @Published private(set) var homeAssistantConnectionVerified = false
    @Published private(set) var homeAssistantConfigurationInProgress = false
    @Published private(set) var homeAssistantConfigurationError: String?
    @Published private(set) var homeKitAlertSetupState = HomeKitAlertSetupState.idle
    @Published private(set) var hueBridgeHasStoredConfiguration = false
    @Published private(set) var credentialTransferState = CredentialTransferState.idle
    @Published private(set) var pendingManagementTargetKeys: Set<String> = []
    @Published private var pendingSceneCreationKeys: Set<SceneCreationKey> = []
    @Published private(set) var roomLightRetryRegistry = RoomLightRetryRegistry()
    @Published private(set) var deviceManagementRetryRegistry = DeviceManagementRetryRegistry()

    let controlState = ControlState()

    /// Creating `HMHomeManager` can present the system Home permission dialog.
    /// Keep it lazy so a fresh install first explains the integration and only
    /// asks macOS after the user presses Connect.
    private var homeManager: HMHomeManager?
    private let hueBridge = HueBridgeClient()
    private var powerStateRefreshGeneration = 0
    private var refreshWorkItem: DispatchWorkItem?
    private var accessoryStateSnapshotWorkItem: DispatchWorkItem?
    private var eventNotificationKeys: Set<String> = []
    private var pendingRefreshIncludesHomeAssistant = false
    private var isHomeAssistantRefreshInFlight = false
    private var isHomeAssistantRefreshQueued = false
    private var homeAssistantEventRefreshWorkItem: DispatchWorkItem?
    private var homeAssistantEventListenerStarted = false
    private var homeAssistantEventStreamStale = false
    private var homeAssistantEventStreamHealthKnown = false
    private var homeAssistantEventStreamID: String?
    private var homeAssistantConfigurationGeneration: String?
    private var homeAssistantRetryWorkItem: DispatchWorkItem?
    private var homeAssistantRetryAttempts = 0
    private var lastHomeAssistantEventRefreshAt = Date.distantPast
    private var isHueSceneRefreshInFlight = false
    private var isHueSceneRefreshQueued = false
    private var hueSceneRetryAttempts = 0
    private var hueSceneRetryWorkItem: DispatchWorkItem?
    private var hueRefreshGeneration = HueRefreshGeneration()
    private var huePairInFlight = false
    private var managementMutationGate = MutationTargetGate()
    private var sceneCreationGate = SceneCreationGate()
    /// Snapshot validity is independent of item count: an authenticated Hue
    /// bridge with zero scenes still has a verified, recoverable snapshot.
    private var hasVerifiedHueSceneSnapshot = false
    /// Presentation consumes this map directly. It must publish changes: a
    /// HomeKit snapshot can arrive before HA identity reconciliation finishes,
    /// and leaving the map unobserved strands SwiftUI on the pre-reconciliation
    /// card topology until some unrelated state happens to change.
    @Published private var homeAssistantLinkByAccessoryID: [String: DeviceLinkReconciler.Link] = [:]
    /// Exact-generation links may participate in provider matching/control.
    private var persistedVerifiedHomeAssistantLinkByAccessoryID: [String: String] = [:]
    /// Apple-Home-scoped physical identity is presentation-only and survives
    /// an HA outage without granting provider authority.
    @Published private var persistedPhysicalGroupByAccessoryID: [String: String] = [:]

    init(
        startAppleHome: Bool = true,
        startExternalIntegrations: Bool = true,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        let startup = IntegrationStartupPolicy.resolve(
            requestedAppleHome: startAppleHome,
            requestedExternalIntegrations: startExternalIntegrations,
            isAutomatedTest: AppRuntimeEnvironment.isAutomatedTest(environment: environment)
        )
        super.init()
        if startup.startExternalIntegrations {
            homeAssistantConfiguredEndpoint = HomeAssistantBridge.configuredEndpoint()
            homeAssistantConfigurationGeneration = HomeAssistantBridge.configuredGeneration()
            hueBridgeHasStoredConfiguration = HueBridgeClient.isConfigured
            Self.logger.info(
                "Integration startup: Home Assistant configured=\(HomeAssistantBridge.isConfigured, privacy: .public)"
            )
            if LocalNetworkPermissionRequestPolicy.shouldRequest(
                startsExternalIntegrations: true,
                homeAssistantConfigured: HomeAssistantBridge.isConfigured,
                hueConfigured: HueBridgeClient.isConfigured
            ) {
                LocalNetworkAuthorizationRequester.shared.request { [weak self] in
                    guard let self else { return }
                    if self.homeAssistantRecoveryAction == .openSystemSettings {
                        self.retryHomeAssistantRefresh()
                    }
                    if self.hueBridgeHasStoredConfiguration {
                        self.refreshHueScenes()
                    }
                }
            }
        }
        if startup.startAppleHome { startAppleHomeConnection() }
        guard startup.startAppleHome || startup.startExternalIntegrations else {
            ready = true
            appleHomeAuthorizationDetermined = true
            homeAssistantInitialLoadSettled = true
            return
        }
        let shouldStartAppleHome = startup.startAppleHome
        let shouldStartExternalIntegrations = startup.startExternalIntegrations
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if shouldStartAppleHome && shouldStartExternalIntegrations {
                self.refresh()
            } else if shouldStartAppleHome {
                self.refreshAppleHome()
            } else if shouldStartExternalIntegrations {
                self.refreshHomeAssistantDashboard()
            }
            if shouldStartExternalIntegrations {
                self.refreshHueScenes()
                self.startHomeAssistantEventListener()
            }
        }
    }

    /// The one entry point for Apple Home authorization. It is idempotent and
    /// shared by first-launch setup and the repeatable setup flow in Settings.
    func requestAppleHomeAccess() {
        startAppleHomeConnection()
        refreshAppleHome()
    }

    private func startAppleHomeConnection() {
        appleHomeConnectionEnabled = true
        guard homeManager == nil else { return }
        authorizationState = "requesting"
        let manager = HMHomeManager()
        homeManager = manager
        manager.delegate = self
    }

    func homeManagerDidUpdateHomes(_ manager: HMHomeManager) {
        ready = true
        observeHomeChanges()
        refreshAppleHome()
    }

    func homeManager(_ manager: HMHomeManager, didUpdate status: HMHomeManagerAuthorizationStatus) {
        appleHomeAuthorizationDetermined = status.contains(.determined)
        appleHomeAuthorized = status.contains(.authorized)
        observeHomeChanges()
        refreshAppleHome()
    }

    /// `HMHomeManagerDelegate` reports changes to the list of homes, but not
    /// individual accessories changing inside an existing home. Without the
    /// per-home delegate a card can outlive a removal made in Apple Home.
    private func observeHomeChanges() {
        guard let homeManager else { return }
        for home in homeManager.homes {
            home.delegate = self
            for accessory in home.accessories {
                accessory.delegate = self
                observeAccessoryStateChanges(accessory)
            }
        }
    }

    func accessoryDidUpdateReachability(_ accessory: HMAccessory) {
        scheduleAccessoryStateSnapshot()
    }

    func accessory(_ accessory: HMAccessory, service: HMService, didUpdateValueFor characteristic: HMCharacteristic) {
        guard Self.observedCharacteristicTypes.contains(characteristic.characteristicType) else { return }
        scheduleAccessoryStateSnapshot()
    }

    /// HomeKit updates a characteristic's cached value before calling the
    /// accessory delegate. Coalesce notifications into a cheap snapshot
    /// replacement instead of polling every device or querying Home Assistant.
    private func scheduleAccessoryStateSnapshot() {
        accessoryStateSnapshotWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard let homeManager = self.homeManager else { return }
            self.replaceHomesSnapshot(homeManager.homes.map(Self.snapshot))
        }
        accessoryStateSnapshotWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(80), execute: workItem)
    }

    private func observeAccessoryStateChanges(_ accessory: HMAccessory) {
        for characteristic in Self.observedStateCharacteristics(for: accessory)
        where characteristic.properties.contains(HMCharacteristicPropertySupportsEventNotification) {
            let key = "\(accessory.uniqueIdentifier.uuidString)-\(characteristic.uniqueIdentifier.uuidString)"
            guard eventNotificationKeys.insert(key).inserted else { continue }
            characteristic.enableNotification(true) { [weak self] error in
                guard error != nil else { return }
                DispatchQueue.main.async {
                    self?.eventNotificationKeys.remove(key)
                }
            }
        }
    }

    func home(_ home: HMHome, didAdd accessory: HMAccessory) {
        refreshAppleHome()
    }

    func home(_ home: HMHome, didRemove accessory: HMAccessory) {
        refreshAppleHome()
    }

    func home(_ home: HMHome, didUpdate room: HMRoom, for accessory: HMAccessory) {
        refreshAppleHome()
    }

    func home(_ home: HMHome, didAdd room: HMRoom) {
        refreshAppleHome()
    }

    func home(_ home: HMHome, didRemove room: HMRoom) {
        refreshAppleHome()
    }

    func home(_ home: HMHome, didUpdateNameFor room: HMRoom) {
        refreshAppleHome()
    }

    func home(_ home: HMHome, didAdd actionSet: HMActionSet) {
        refreshAppleHome()
    }

    func home(_ home: HMHome, didRemove actionSet: HMActionSet) {
        refreshAppleHome()
    }

    func home(_ home: HMHome, didUpdateNameFor actionSet: HMActionSet) {
        refreshAppleHome()
    }

    func home(_ home: HMHome, didUpdateActionsFor actionSet: HMActionSet) {
        refreshAppleHome()
    }

    func homeDidUpdateName(_ home: HMHome) {
        refreshAppleHome()
    }

    func accessoryDidUpdateName(_ accessory: HMAccessory) {
        refreshAppleHome()
    }

    func accessoryDidUpdateServices(_ accessory: HMAccessory) {
        refreshAppleHome()
    }

    func accessory(_ accessory: HMAccessory, didUpdateNameFor service: HMService) {
        refreshAppleHome()
    }

    func accessory(_ accessory: HMAccessory, didUpdateAssociatedServiceTypeFor service: HMService) {
        refreshAppleHome()
    }

    func refresh() {
        requestRefresh(includingHomeAssistant: true)
    }

    func refreshAppleHome() {
        requestRefresh(includingHomeAssistant: false)
    }

    func clearActionError() {
        actionError = nil
    }

    func retryHomeAssistantRefresh() {
        guard HomeAssistantBridge.isConfigured else {
            homeAssistantRefreshError = nil
            homeAssistantRecoveryAction = .reconfigure
            homeAssistantInitialLoadSettled = true
            return
        }
        homeAssistantRetryWorkItem?.cancel()
        homeAssistantRetryWorkItem = nil
        homeAssistantRetryAttempts = 0
        homeAssistantRefreshError = nil
        homeAssistantRecoveryAction = .retry
        HomeAssistantBridge.retryConnection()
        refreshHomeAssistantDashboard()
    }

    /// The candidate is authenticated before it replaces the active session.
    /// Failure leaves the prior Keychain value and cached dashboard intact;
    /// success keeps mutations disabled until the new snapshot is verified.
    func configureHomeAssistant(baseURL: String, token: String) {
        guard !homeAssistantConfigurationInProgress else { return }
        homeAssistantConfigurationInProgress = true
        homeAssistantConfigurationError = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try HomeAssistantBridge.configure(baseURL: baseURL, token: token) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.homeAssistantConfigurationInProgress = false
                switch result {
                case .success(let endpoint):
                    self.homeAssistantConfigurationDidChange(endpoint: endpoint)
                case .failure(let error):
                    self.homeAssistantConfigurationError = error.localizedDescription
                }
            }
        }
    }

    /// Makes an expiring copy of the application-owned integration records
    /// available to another signed Homeframe install through iCloud Keychain.
    /// The runtime records remain device-only and are never removed here.
    func prepareCredentialTransfer() {
        guard credentialTransferState != .preparing,
              credentialTransferState != .importing else { return }
        credentialTransferState = .preparing
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try CredentialTransferService.prepare() }
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let envelope):
                    self.credentialTransferState = .ready(
                        expiresAt: envelope.expiresAt,
                        providers: envelope.providers
                    )
                case .failure(let error):
                    self.credentialTransferState = .failed(error.localizedDescription)
                }
            }
        }
    }

    /// Imports each provider only after its own live verification succeeds.
    /// A provider that fails verification keeps its previous device-local
    /// record, while successful providers are reported explicitly.
    func importCredentialTransfer() {
        guard credentialTransferState != .preparing,
              credentialTransferState != .importing else { return }
        credentialTransferState = .importing
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try CredentialTransferService.importAvailable() }
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let report):
                    if let endpoint = report.homeAssistantEndpoint {
                        self.homeAssistantConfigurationDidChange(endpoint: endpoint)
                    }
                    if let snapshot = report.hueSnapshot {
                        self.importedHueSnapshotDidVerify(snapshot)
                    }
                    if let cleanupFailure = report.cleanupFailure {
                        self.credentialTransferState = .failed(
                            "Connections imported, but Homeframe could not remove the temporary transfer: \(cleanupFailure)"
                        )
                    } else if report.failures.isEmpty {
                        self.credentialTransferState = .imported(report.imported)
                    } else {
                        self.credentialTransferState = .partial(
                            imported: report.imported,
                            failed: Set(report.failures.keys)
                        )
                    }
                case .failure(let error):
                    self.credentialTransferState = .failed(error.localizedDescription)
                }
            }
        }
    }

    func configureAppleHomeAlerts() {
        guard homeKitAlertSetupState != .configuring else { return }
        guard homeAssistantConnectionVerified,
              let generation = homeAssistantConfigurationGeneration else {
            homeKitAlertSetupState = .failed(L10n.homeKitAlertsNeedsConnection)
            Self.logger.error("Apple Home alert export was not started because Home Assistant is not verified")
            return
        }
        homeKitAlertSetupState = .configuring
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result {
                try HomeAssistantBridge.configureAppleHomeAlerts(
                    expectedGeneration: generation
                )
            }
            DispatchQueue.main.async {
                guard let self else { return }
                guard self.homeAssistantConfigurationGeneration == generation else {
                    self.homeKitAlertSetupState = .idle
                    return
                }
                switch result {
                case .success(let report):
                    self.homeKitAlertSetupState = .ready(report)
                    Self.logger.notice(
                        "Apple Home alert export verified: alerts=\(report.alertEntityCount, privacy: .public), added=\(report.addedEntityCount, privacy: .public), total=\(report.totalExportedEntityCount, privacy: .public)"
                    )
                    self.refreshAppleHome()
                case .failure(let error):
                    self.homeKitAlertSetupState = .failed(error.localizedDescription)
                    Self.logger.error(
                        "Apple Home alert export failed: \(error.localizedDescription, privacy: .public)"
                    )
                }
            }
        }
    }

    /// Shared post-commit boundary for Settings and the signed legacy import
    /// path. Callers may only arrive here after copy/verify/switch completed.
    func homeAssistantConfigurationDidChange(endpoint: String) {
        homeAssistantConfiguredEndpoint = endpoint
        homeAssistantConnectionVerified = true
        homeAssistantConfigurationError = nil
        homeAssistantConfigurationGeneration = HomeAssistantBridge.configuredGeneration()
        homeAssistantSnapshotFreshness = .unavailable
        homeAssistantInventoryReady = false
        homeAssistantInitialLoadSettled = false
        homeAssistantEventStreamHealthKnown = false
        homeAssistantEventStreamStale = false
        homeAssistantEventStreamID = nil
        homeAssistantRefreshError = nil
        homeAssistantRecoveryAction = .retry
        homeKitAlertSetupState = .idle
        homeAssistantDevices = []
        homeAssistantAreas = []
        replaceLiveHomeAssistantPresentationLinks([:])
        homeAssistantPresentationShadowDeviceIDs = []
        reloadPersistedHomeAssistantTopology()
        homeAssistantEventRefreshWorkItem?.cancel()
        homeAssistantEventRefreshWorkItem = nil
        homeAssistantRetryWorkItem?.cancel()
        homeAssistantRetryWorkItem = nil
        homeAssistantRetryAttempts = 0
        startHomeAssistantEventListener()
        refreshHomeAssistantDashboard()
    }

    func importedHueSnapshotDidVerify(_ snapshot: HueSceneSnapshot) {
        applyVerifiedHueSnapshot(snapshot)
    }

    private func requestRefresh(includingHomeAssistant: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.scheduleRefresh(includingHomeAssistant: includingHomeAssistant)
        }
    }

    private func scheduleRefresh(includingHomeAssistant: Bool) {
        pendingRefreshIncludesHomeAssistant = pendingRefreshIncludesHomeAssistant || includingHomeAssistant
        refreshWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let includeHomeAssistant = self.pendingRefreshIncludesHomeAssistant
            self.pendingRefreshIncludesHomeAssistant = false
            self.performRefresh(includingHomeAssistant: includeHomeAssistant)
        }
        refreshWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(180), execute: workItem)
    }

    private func performRefresh(includingHomeAssistant: Bool) {
        if let homeManager {
            observeHomeChanges()
            let status = String(describing: homeManager.authorizationStatus)
            if authorizationState != status { authorizationState = status }
            let determined = homeManager.authorizationStatus.contains(.determined)
            if appleHomeAuthorizationDetermined != determined {
                appleHomeAuthorizationDetermined = determined
            }
            let authorized = homeManager.authorizationStatus.contains(.authorized)
            if appleHomeAuthorized != authorized { appleHomeAuthorized = authorized }
            replaceHomesSnapshot(homeManager.homes.map(Self.snapshot))
            refreshControlStates()
        }
        if includingHomeAssistant { refreshHomeAssistantDashboard() }
    }

    private func refreshControlStates() {
        guard let homeManager else { return }
        powerStateRefreshGeneration += 1
        let generation = powerStateRefreshGeneration
        let characteristics = homeManager.homes.flatMap(\.accessories).flatMap(Self.observedStateCharacteristics)
        guard !characteristics.isEmpty else { return }

        let group = DispatchGroup()
        for characteristic in characteristics {
            group.enter()
            characteristic.readValue { _ in
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self, self.powerStateRefreshGeneration == generation else { return }
            guard let homeManager = self.homeManager else { return }
            self.replaceHomesSnapshot(homeManager.homes.map(Self.snapshot))
        }
    }

    func homeAssistantDevice(for accessory: AccessorySnapshot) -> HomeAssistantDevice? {
        guard case .verified(let deviceID) = homeAssistantLinkByAccessoryID[accessory.id] else { return nil }
        return homeAssistantDevices.first(where: { $0.id == deviceID })
    }

    /// Shared observable mutation boundary for live provider identity. Keeping
    /// this guarded assignment out of individual refresh branches prevents one
    /// route from silently updating an unobserved cache and leaving SwiftUI on
    /// a stale physical-device projection.
    func replaceLiveHomeAssistantPresentationLinks(
        _ links: [String: DeviceLinkReconciler.Link]
    ) {
        guard homeAssistantLinkByAccessoryID != links else { return }
        homeAssistantLinkByAccessoryID = links
    }

    /// Shared observable mutation boundary for outage-safe physical identity.
    /// This record affects presentation only; it never grants HA control
    /// authority or manufactures a source badge.
    func replacePersistedPhysicalPresentationGroups(_ groups: [String: String]) {
        guard persistedPhysicalGroupByAccessoryID != groups else { return }
        persistedPhysicalGroupByAccessoryID = groups
    }

    /// Stable grouping survives a temporary HA outage, but control still uses
    /// `homeAssistantDevice(for:)` and therefore requires a live verified
    /// registry device.
    func physicalPresentationGroupID(for accessory: AccessorySnapshot) -> String? {
        let liveID: String?
        if case .verified(let deviceID) = homeAssistantLinkByAccessoryID[accessory.id] {
            liveID = deviceID
        } else {
            liveID = nil
        }
        return ProxyPresentationGroupResolver.resolve(
            isHomeAssistantProxy: accessory.isHomeAssistantProxy,
            liveHomeAssistantDeviceID: liveID,
            persistedPhysicalGroupID: persistedPhysicalGroupByAccessoryID[accessory.id]
        )
    }

    /// The single projection boundary for Apple Home fragments displayed as
    /// physical-device cards. Both ContentView and the live diagnostic bridge
    /// call this method; a green diagnostic can therefore no longer validate a
    /// second, merely similar implementation while the UI remains duplicated.
    func dashboardPhysicalGroups(in home: HomeSnapshot) -> [PhysicalDevicePresentationResolver.Group] {
        let visibleAccessories = home.accessories.filter { accessory in
            !AppleHomeAccessoryVisibility.isInfrastructure(
                isBridgeCategory: accessory.category == HMAccessoryCategoryTypeBridge,
                name: accessory.name,
                bridgeName: accessory.bridge,
                manufacturer: accessory.manufacturer,
                model: accessory.model
            )
        }
        return PhysicalDevicePresentationResolver.resolve(visibleAccessories.map { accessory in
            PhysicalDevicePresentationResolver.AppleFragment(
                id: accessory.id,
                isHomeAssistantProxy: accessory.isHomeAssistantProxy,
                liveHomeAssistantDeviceID: homeAssistantDevice(for: accessory)?.id,
                persistedPhysicalGroupID: physicalPresentationGroupID(for: accessory)
            )
        })
    }

    private func replaceHomesSnapshot(_ snapshot: [HomeSnapshot]) {
        guard homes != snapshot else { return }
        homes = snapshot
        reconcileIntegrationHomeScope()
        rebuildHomeAssistantMatchIndex()
    }

    /// Persist the chosen Apple Home UUID so an unordered HMHome array cannot
    /// move the HA namespace after relaunch. Unique bridge evidence may safely
    /// replace that choice; ambiguous evidence keeps the last valid scope.
    private func reconcileIntegrationHomeScope() {
        let defaultsKey = "homeframe.integrationHomeID"
        let persistedID = UserDefaults.standard.string(forKey: defaultsKey)
        let resolved = IntegrationHomeResolver.resolve(
            homes.map { home in
                IntegrationHomeCandidate(
                    id: home.id,
                    hasBridgeEvidence: home.accessories.contains(where: Self.hasHomeAssistantBridgeEvidence)
                )
            },
            persistedID: persistedID
        )
        if homeAssistantBackedHomeID != resolved {
            homeAssistantBackedHomeID = resolved
            reloadPersistedHomeAssistantTopology()
        }
        if let resolved, persistedID != resolved {
            UserDefaults.standard.set(resolved, forKey: defaultsKey)
        }
    }

    private var homeAssistantTopologyScope: TopologyOverrideStore.Scope? {
        guard let configurationGeneration = homeAssistantConfigurationGeneration,
              let appleHomeID = homeAssistantBackedHomeID else { return nil }
        return TopologyOverrideStore.Scope(
            configurationGeneration: configurationGeneration,
            appleHomeID: appleHomeID
        )
    }

    private func reloadPersistedHomeAssistantTopology() {
        let physicalGroups: [String: String]
        if let appleHomeID = homeAssistantBackedHomeID {
            physicalGroups = TopologyOverrideStore.physicalPresentationGroupIDs(
                appleHomeID: appleHomeID
            )
        } else {
            physicalGroups = [:]
        }
        replacePersistedPhysicalPresentationGroups(physicalGroups)
        if let scope = homeAssistantTopologyScope {
            persistedVerifiedHomeAssistantLinkByAccessoryID = TopologyOverrideStore.homeAssistantDeviceLinks(
                scope: scope
            )
        } else {
            persistedVerifiedHomeAssistantLinkByAccessoryID = [:]
        }
    }

    private func replaceHomeAssistantDevices(
        _ devices: [HomeAssistantDevice],
        forceIdentityRebuild: Bool = false
    ) {
        let changed = homeAssistantDevices != devices
        if changed { homeAssistantDevices = devices }
        guard changed || forceIdentityRebuild else { return }
        rebuildHomeAssistantMatchIndex()
    }

    private func replaceHomeAssistantAreas(_ areas: [HomeAssistantArea]) {
        guard homeAssistantAreas != areas else { return }
        homeAssistantAreas = areas.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private func rebuildHomeAssistantMatchIndex() {
        let scopedAccessories = homes.first(where: { $0.id == homeAssistantBackedHomeID })?.accessories ?? []
        let appleDevices: [DeviceLinkReconciler.AppleDevice] = scopedAccessories.map {
            DeviceLinkReconciler.AppleDevice(
                id: $0.id,
                name: $0.name,
                room: $0.room,
                manufacturer: $0.manufacturer,
                model: $0.model,
                isHomeAssistantProxy: $0.isHomeAssistantProxy,
                isPhilipsHueBridgeAccessory: $0.bridged && AppleHomeBridgeProvider.isPhilipsHue(
                    bridgeName: $0.bridge,
                    bridgeManufacturer: $0.bridgeManufacturer,
                    bridgeModel: $0.bridgeModel
                )
            )
        }
        let homeAssistantLinkDevices: [DeviceLinkReconciler.HomeAssistantDevice] = homeAssistantDevices.map {
            DeviceLinkReconciler.HomeAssistantDevice(
                id: $0.id,
                name: $0.name,
                area: $0.area,
                manufacturer: $0.manufacturer,
                model: $0.model,
                isPhilipsHueDevice: $0.providerDomains?.contains("hue") == true
            )
        }
        let links = DeviceLinkReconciler.resolve(
            appleDevices: appleDevices,
            homeAssistantDevices: homeAssistantLinkDevices,
            explicitLinks: persistedVerifiedHomeAssistantLinkByAccessoryID
        )
        replaceLiveHomeAssistantPresentationLinks(links)
        let newlyVerified = links.reduce(into: [String: String]()) { result, pair in
            guard case .verified(let deviceID) = pair.value else { return }
            result[pair.key] = deviceID
        }
        if let appleHomeID = homeAssistantBackedHomeID {
            let persistedGroups = TopologyOverrideStore.persistPhysicalPresentationGroups(
                newlyVerified,
                appleHomeID: appleHomeID
            )
            replacePersistedPhysicalPresentationGroups(persistedGroups)
        }
        if let scope = homeAssistantTopologyScope {
            persistedVerifiedHomeAssistantLinkByAccessoryID = TopologyOverrideStore.persistVerifiedLinks(
                newlyVerified,
                scope: scope
            )
        }
        let shadowed = DeviceLinkReconciler.presentationShadowedHomeAssistantDeviceIDs(
            appleDevices: appleDevices,
            homeAssistantDevices: homeAssistantLinkDevices,
            links: links
        )
        if homeAssistantPresentationShadowDeviceIDs != shadowed {
            homeAssistantPresentationShadowDeviceIDs = shadowed
        }
    }

    private func refreshHomeAssistantDashboard() {
        guard HomeAssistantBridge.isConfigured else {
            homeAssistantInitialLoadSettled = true
            homeAssistantSnapshotFreshness = .unavailable
            homeAssistantConnectionVerified = false
            homeAssistantRefreshError = nil
            homeAssistantRecoveryAction = .reconfigure
            return
        }
        guard HomeAssistantAutomaticRefreshPolicy.allows(
            hasVisibleFailure: homeAssistantRefreshError != nil,
            recoveryAction: homeAssistantRecoveryAction
        ) else {
            return
        }
        guard !isHomeAssistantRefreshInFlight else {
            isHomeAssistantRefreshQueued = true
            return
        }
        isHomeAssistantRefreshInFlight = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Result { try HomeAssistantBridge.fetchDashboard() }
            DispatchQueue.main.async {
                guard let self else { return }
                let discardResult = self.isHomeAssistantRefreshQueued
                self.isHomeAssistantRefreshInFlight = false
                if !discardResult {
                    switch result {
                    case .success(let dashboard):
                        guard let configurationGeneration = dashboard.configurationGeneration,
                              !configurationGeneration.isEmpty else {
                            self.homeAssistantSnapshotFreshness = .unavailable
                            self.homeAssistantRefreshError = L10n.homeAssistantDataStale
                            self.scheduleHomeAssistantRetry()
                            break
                        }
                        let streamAccepted = HomeAssistantSnapshotAuthority.accepts(
                            responseStreamID: dashboard.streamID,
                            currentStreamID: self.homeAssistantEventStreamID
                        )
                        guard streamAccepted else {
                            self.homeAssistantSnapshotFreshness = .unavailable
                            self.homeAssistantRefreshError = L10n.homeAssistantDataStale
                            // An older installed daemon may not include a
                            // dashboard stream ID. Never turn that protocol
                            // mismatch into a tight, unbounded inventory loop;
                            // retain the cache read-only and retry with the
                            // normal bounded backoff.
                            self.scheduleHomeAssistantRetry()
                            break
                        }
                        if self.homeAssistantEventStreamID == nil {
                            self.homeAssistantEventStreamID = dashboard.streamID
                        }
                        let generationChanged = self.homeAssistantConfigurationGeneration != configurationGeneration
                        if generationChanged {
                            self.homeAssistantConfigurationGeneration = configurationGeneration
                            self.replaceLiveHomeAssistantPresentationLinks([:])
                            self.homeAssistantPresentationShadowDeviceIDs = []
                            self.reloadPersistedHomeAssistantTopology()
                        }
                        self.replaceHomeAssistantDevices(
                            dashboard.presence.devices,
                            forceIdentityRebuild: generationChanged
                        )
                        self.replaceHomeAssistantAreas(dashboard.presence.areas)
                        self.homeAssistantInventoryReady = true
                        self.homeAssistantInitialLoadSettled = true
                        self.homeAssistantConnectionVerified = true
                        self.homeAssistantSnapshotFreshness = .acceptedSnapshot(
                            streamAccepted: streamAccepted,
                            eventHealthKnown: self.homeAssistantEventStreamHealthKnown,
                            eventStreamStale: self.homeAssistantEventStreamStale
                        )
                        self.homeAssistantRefreshError = self.homeAssistantEventStreamStale
                            ? L10n.homeAssistantDataStale
                            : nil
                        self.homeAssistantRecoveryAction = .retry
                        self.homeAssistantRetryAttempts = 0
                        self.homeAssistantRetryWorkItem?.cancel()
                        self.homeAssistantRetryWorkItem = nil
                        Self.logger.info(
                            "Dashboard refresh succeeded: devices=\(dashboard.presence.devices.count, privacy: .public), areas=\(dashboard.presence.areas.count, privacy: .public)"
                        )
                    case .failure(let error):
                        Self.logger.error(
                            "Dashboard refresh failed: \(error.localizedDescription, privacy: .public)"
                        )
                        self.homeAssistantInitialLoadSettled = true
                        self.homeAssistantSnapshotFreshness = .unavailable
                        self.homeAssistantConnectionVerified = false
                        let bridgeError = (error as? HomeAssistantBridge.BridgeError) ?? .connectionFailed
                        self.homeAssistantRefreshError = bridgeError.localizedDescription
                        self.homeAssistantRecoveryAction = bridgeError.recoveryAction
                        if bridgeError.recoveryAction == .retry {
                            self.scheduleHomeAssistantRetry()
                        } else {
                            self.homeAssistantRetryWorkItem?.cancel()
                            self.homeAssistantRetryWorkItem = nil
                            self.homeAssistantRetryAttempts = 0
                        }
                    }
                }
                if self.isHomeAssistantRefreshQueued {
                    self.isHomeAssistantRefreshQueued = false
                    self.refreshHomeAssistantDashboard()
                }
            }
        }
    }

    /// The native HA WebSocket stream is exposed to this store as a blocking
    /// revision wait. It is deliberately coalesced: one state burst produces
    /// one dashboard read instead of a refresh per bulb or sensor change.
    private func startHomeAssistantEventListener() {
        guard HomeAssistantBridge.isConfigured else { return }
        guard !homeAssistantEventListenerStarted else { return }
        homeAssistantEventListenerStarted = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var revision = 0
            var streamID: String?
            while self != nil {
                do {
                    let change = try HomeAssistantBridge.waitForStateChange(after: revision, streamID: streamID)
                    let didRestart = (streamID != nil
                        && change.streamID != nil
                        && streamID != change.streamID)
                        || (streamID == nil && change.streamID == nil && change.revision < revision)
                    if let changeStreamID = change.streamID {
                        streamID = changeStreamID
                    }
                    revision = didRestart ? change.revision : max(revision, change.revision)
                    let decision = HomeAssistantEventPolicy.decide(
                        connected: change.connected,
                        stale: change.stale,
                        timedOut: change.timedOut,
                        didRestart: didRestart
                    )
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        let healthWasKnown = self.homeAssistantEventStreamHealthKnown
                        self.homeAssistantEventStreamHealthKnown = true
                        if let changeStreamID = change.streamID {
                            self.homeAssistantEventStreamID = changeStreamID
                        }
                        let recovered = self.homeAssistantEventStreamStale && !decision.isStale
                        self.homeAssistantEventStreamStale = decision.isStale
                        self.homeAssistantSnapshotFreshness = self.homeAssistantSnapshotFreshness.applying(
                            event: decision,
                            didRestart: didRestart
                        )
                        if decision.isStale, self.homeAssistantRecoveryAction == .retry {
                            self.homeAssistantRefreshError = L10n.homeAssistantDataStale
                        }
                        // Do not clear a REST failure merely because the event
                        // socket is healthy. A confirmed dashboard refresh owns
                        // that transition back to a fresh state.
                        if decision.shouldRefreshDashboard || recovered || !healthWasKnown {
                            self.scheduleHomeAssistantEventRefresh()
                        }
                    }
                } catch {
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.homeAssistantEventStreamHealthKnown = true
                        self.homeAssistantEventStreamStale = true
                        self.homeAssistantSnapshotFreshness = .unavailable
                        if self.homeAssistantRecoveryAction == .retry {
                            self.homeAssistantRefreshError = L10n.homeAssistantDataStale
                            self.scheduleHomeAssistantRetry()
                        }
                    }
                    Thread.sleep(forTimeInterval: 1)
                }
            }
        }
    }

    private func scheduleHomeAssistantEventRefresh() {
        guard homeAssistantEventRefreshWorkItem == nil else { return }
        // A busy power meter can emit continuously. Coalescing a burst is not
        // enough on its own: cap complete dashboard reads to one per second.
        let elapsed = Date().timeIntervalSince(lastHomeAssistantEventRefreshAt)
        let delay = max(0.25, 1.0 - elapsed)
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.homeAssistantEventRefreshWorkItem = nil
            self.lastHomeAssistantEventRefreshAt = Date()
            self.refreshHomeAssistantDashboard()
        }
        homeAssistantEventRefreshWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func scheduleHomeAssistantRetry() {
        guard HomeAssistantBridge.isConfigured else { return }
        guard homeAssistantRetryWorkItem == nil, homeAssistantRetryAttempts < 3 else { return }
        let delays: [TimeInterval] = [1, 3, 8]
        let delay = delays[homeAssistantRetryAttempts]
        homeAssistantRetryAttempts += 1
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.homeAssistantRetryWorkItem = nil
            self.refreshHomeAssistantDashboard()
        }
        homeAssistantRetryWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    func bridgeResponse(for operation: String) -> [String: Any] {
        let common: [String: Any] = [
            "authorization_status": authorizationState,
            "ready": ready,
        ]
        switch operation {
        case "status":
            return common.merging([
                "homes_count": homes.count,
                "home_assistant_devices": homeAssistantDevices.count,
            ]) { _, new in new }
        case "inventory":
            let encoded = (try? JSONEncoder().encode(homes)) ?? Data("[]".utf8)
            let inventory = (try? JSONSerialization.jsonObject(with: encoded)) ?? []
            return common.merging(["homes": inventory]) { _, new in new }
        case "refresh_inventory":
            // The CLI may observe a HomeKit bridge reconfiguration before
            // HomeKit delivers every delegate callback. Rebuild once from the
            // authoritative HMHomeManager graph instead of returning a stale
            // cached snapshot or requiring an application relaunch.
            performRefresh(includingHomeAssistant: false)
            let encoded = (try? JSONEncoder().encode(homes)) ?? Data("[]".utf8)
            let inventory = (try? JSONSerialization.jsonObject(with: encoded)) ?? []
            return common.merging(["homes": inventory]) { _, new in new }
        case "presentation_inventory":
            let presentationHomes: [[String: Any]] = homes.map { home in
                let accessoriesByID = Dictionary(
                    home.accessories.map { ($0.id, $0) },
                    uniquingKeysWith: { first, _ in first }
                )
                let devices: [[String: Any]] = dashboardPhysicalGroups(in: home).map { group in
                    let accessories = group.appleAccessoryIDs.compactMap { accessoriesByID[$0] }
                    return [
                        "id": group.id,
                        "apple_accessory_ids": group.appleAccessoryIDs,
                        "apple_accessory_names": accessories.map(\.name),
                        "apple_room_ids": Array(Set(accessories.compactMap(\.roomID))).sorted(),
                        "live_home_assistant_device_id": group.liveHomeAssistantDeviceID ?? NSNull(),
                    ]
                }
                return [
                    "id": home.id,
                    "name": home.name,
                    "physical_device_count": devices.count,
                    "physical_devices": devices,
                ]
            }
            return common.merging(["homes": presentationHomes]) { _, new in new }
        default:
            return ["error": "unknown operation: \(operation)"]
        }
    }

    func assignAccessory(
        accessoryID: String,
        toRoomID roomID: String,
        inHomeID homeID: String,
        refreshOnSuccess: Bool = true,
        completion: @escaping ([String: Any]) -> Void
    ) {
        guard let homeManager,
              let home = homeManager.homes.first(where: { $0.uniqueIdentifier.uuidString == homeID }) else {
            completion(["error": "Apple Home not found"])
            return
        }
        guard let room = home.rooms.first(where: { $0.uniqueIdentifier.uuidString == roomID }) else {
            completion(["error": "Apple Home room not found"])
            return
        }
        guard let accessory = home.accessories.first(where: { $0.uniqueIdentifier.uuidString == accessoryID }) else {
            completion(["error": "Apple Home accessory not found"])
            return
        }
        let mutationKey = "apple:\(accessoryID)"
        guard beginManagementMutation(mutationKey) else {
            completion(["error": L10n.operationInProgress])
            return
        }

        home.assignAccessory(accessory, to: room) { [weak self] error in
            DispatchQueue.main.async {
                self?.endManagementMutation(mutationKey)
                if let error {
                    completion(["error": error.localizedDescription])
                    return
                }
                if refreshOnSuccess { self?.refreshAppleHome() }
                completion([
                    "accessory_id": accessoryID,
                    "room_id": roomID,
                    "assigned": true,
                ])
            }
        }
    }

    func removeEmptyRoom(
        roomID: String,
        inHomeID homeID: String,
        completion: @escaping ([String: Any]) -> Void
    ) {
        guard let homeManager,
              let home = homeManager.homes.first(where: { $0.uniqueIdentifier.uuidString == homeID }),
              let room = home.rooms.first(where: { $0.uniqueIdentifier.uuidString == roomID }) else {
            completion(["error": "Apple Home room not found"])
            return
        }
        guard room.accessories.isEmpty else {
            completion(["error": "Apple Home room is not empty"])
            return
        }
        home.removeRoom(room) { [weak self] error in
            DispatchQueue.main.async {
                if let error {
                    completion(["error": error.localizedDescription])
                    return
                }
                self?.refreshAppleHome()
                completion(["room_id": roomID, "removed": true])
            }
        }
    }

    func renameAccessory(
        accessoryID: String,
        name: String,
        inHomeID homeID: String,
        refreshOnSuccess: Bool = true,
        completion: @escaping ([String: Any]) -> Void
    ) {
        guard let homeManager,
              let home = homeManager.homes.first(where: { $0.uniqueIdentifier.uuidString == homeID }) else {
            completion(["error": "Apple Home not found"])
            return
        }
        guard let accessory = home.accessories.first(where: { $0.uniqueIdentifier.uuidString == accessoryID }) else {
            completion(["error": "Apple Home accessory not found"])
            return
        }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            completion(["error": "Apple Home accessory name is required"])
            return
        }
        let mutationKey = "apple:\(accessoryID)"
        guard beginManagementMutation(mutationKey) else {
            completion(["error": L10n.operationInProgress])
            return
        }

        accessory.updateName(cleanName) { [weak self] error in
            DispatchQueue.main.async {
                self?.endManagementMutation(mutationKey)
                if let error {
                    completion(["error": error.localizedDescription])
                    return
                }
                if refreshOnSuccess { self?.refreshAppleHome() }
                completion(["accessory_id": accessoryID, "name": cleanName, "renamed": true])
            }
        }
    }

    /// Removes an accessory from this Apple Home after the UI has obtained a
    /// separate destructive confirmation.  This does not attempt to remove a
    /// Home Assistant integration: one HA device can belong to a shared entry.
    func removeAccessory(
        accessoryID: String,
        inHomeID homeID: String,
        refreshOnSuccess: Bool = true,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard let homeManager,
              let home = homeManager.homes.first(where: { $0.uniqueIdentifier.uuidString == homeID }) else {
            completion(.failure(HomeStoreError.homeNotFound))
            return
        }
        guard let accessory = home.accessories.first(where: { $0.uniqueIdentifier.uuidString == accessoryID }) else {
            // Deletion is a desired-state operation. If a previous attempt
            // committed but its acknowledgement was lost, the target is
            // already absent and a retry is safely complete.
            completion(.success(()))
            return
        }
        let mutationKey = "apple:\(accessoryID)"
        guard beginManagementMutation(mutationKey) else {
            completion(.failure(HomeStoreError.operationInProgress))
            return
        }
        home.removeAccessory(accessory) { [weak self] error in
            DispatchQueue.main.async {
                self?.endManagementMutation(mutationKey)
                if let error {
                    completion(.failure(error))
                    return
                }
                if refreshOnSuccess { self?.refreshAppleHome() }
                completion(.success(()))
            }
        }
    }

    func renameHomeAssistantDevice(
        deviceID: String,
        name: String,
        refreshOnSuccess: Bool = true,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard homeAssistantControlSnapshotFresh else {
            completion(.failure(HomeStoreError.homeAssistantSnapshotStale))
            return
        }
        guard let expectedGeneration = homeAssistantConfigurationGeneration else {
            completion(.failure(HomeStoreError.homeAssistantSnapshotStale))
            return
        }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else {
            completion(.failure(HomeStoreError.nameRequired))
            return
        }
        let mutationKey = "ha:\(deviceID)"
        guard beginManagementMutation(mutationKey) else {
            completion(.failure(HomeStoreError.operationInProgress))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try HomeAssistantBridge.renameDevice(
                    id: deviceID,
                    name: cleanName,
                    expectedGeneration: expectedGeneration
                )
                DispatchQueue.main.async {
                    self?.endManagementMutation(mutationKey)
                    if refreshOnSuccess { self?.refresh() }
                    completion(.success(()))
                }
            } catch {
                DispatchQueue.main.async {
                    self?.endManagementMutation(mutationKey)
                    completion(.failure(error))
                }
            }
        }
    }

    func assignHomeAssistantDevice(
        deviceID: String,
        toAreaID areaID: String,
        refreshOnSuccess: Bool = true,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard homeAssistantControlSnapshotFresh else {
            completion(.failure(HomeStoreError.homeAssistantSnapshotStale))
            return
        }
        guard let expectedGeneration = homeAssistantConfigurationGeneration else {
            completion(.failure(HomeStoreError.homeAssistantSnapshotStale))
            return
        }
        let mutationKey = "ha:\(deviceID)"
        guard beginManagementMutation(mutationKey) else {
            completion(.failure(HomeStoreError.operationInProgress))
            return
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try HomeAssistantBridge.assignDevice(
                    id: deviceID,
                    toAreaID: areaID,
                    expectedGeneration: expectedGeneration
                )
                DispatchQueue.main.async {
                    self?.endManagementMutation(mutationKey)
                    if refreshOnSuccess { self?.refresh() }
                    completion(.success(()))
                }
            } catch {
                DispatchQueue.main.async {
                    self?.endManagementMutation(mutationKey)
                    completion(.failure(error))
                }
            }
        }
    }

    func isManagementMutationPending(
        appleAccessoryIDs: [String],
        homeAssistantDeviceID: String?
    ) -> Bool {
        let keys = Set(appleAccessoryIDs.map { "apple:\($0)" })
            .union(homeAssistantDeviceID.map { ["ha:\($0)"] } ?? [])
        return !pendingManagementTargetKeys.isDisjoint(with: keys)
    }

    func beginDeviceManagementRetry(
        scope: DeviceManagementRetryScope,
        actionKeys: [String],
        draft: DeviceManagementRetryDraft
    ) -> DeviceManagementAttempt? {
        deviceManagementRetryRegistry.begin(
            scope: scope,
            actionKeys: actionKeys,
            draft: draft
        )
    }

    @discardableResult
    func finishDeviceManagementRetry(
        scope: DeviceManagementRetryScope,
        attempt: DeviceManagementAttempt,
        succeededKeys: [String],
        failedKeys: [String]
    ) -> Bool {
        deviceManagementRetryRegistry.finish(
            scope: scope,
            attempt: attempt,
            succeededKeys: succeededKeys,
            failedKeys: failedKeys
        )
    }

    func deviceManagementRetryPlan(
        for scope: DeviceManagementRetryScope
    ) -> DeviceManagementRetryPlan? {
        deviceManagementRetryRegistry.plan(for: scope)
    }

    func resumableDeviceManagementRetryScope(
        matching candidate: DeviceManagementRetryScope
    ) -> DeviceManagementRetryScope? {
        deviceManagementRetryRegistry.resumableScope(matching: candidate)
    }

    func cancelDeviceManagementRetry(_ scope: DeviceManagementRetryScope) {
        deviceManagementRetryRegistry.cancel(scope)
    }

    private func beginManagementMutation(_ key: String) -> Bool {
        let acquired = managementMutationGate.begin(key)
        pendingManagementTargetKeys = managementMutationGate.pending
        return acquired
    }

    private func endManagementMutation(_ key: String) {
        managementMutationGate.end(key)
        pendingManagementTargetKeys = managementMutationGate.pending
    }

    func beginRoomLightCommand(
        key: RoomLightRetryKey,
        requestedValue: RoomLightRequestedValue
    ) -> RoomLightCommandToken? {
        let token = roomLightRetryRegistry.begin(key: key, requestedValue: requestedValue)
        if token == nil { actionError = L10n.operationInProgress }
        return token
    }

    @discardableResult
    func finishRoomLightCommand(
        key: RoomLightRetryKey,
        token: RoomLightCommandToken,
        requestedValue: RoomLightRequestedValue,
        result: BatchMutationResult
    ) -> Bool {
        roomLightRetryRegistry.finish(
            key: key,
            token: token,
            requestedValue: requestedValue,
            result: result
        )
    }

    func clearRoomLightRetry(_ key: RoomLightRetryKey) {
        roomLightRetryRegistry.clear(key)
    }

    func togglePower(accessoryID: String, inHomeID homeID: String) {
        guard !controlState.pendingAccessoryIDs.contains(accessoryID) else { return }
        guard let homeManager,
              let home = homeManager.homes.first(where: { $0.uniqueIdentifier.uuidString == homeID }),
              let accessory = home.accessories.first(where: { $0.uniqueIdentifier.uuidString == accessoryID }),
              accessory.isReachable,
              let characteristic = Self.powerCharacteristic(for: accessory) else {
            actionError = L10n.noPowerControl
            return
        }
        guard let currentValue = characteristic.value as? NSNumber else {
            actionError = L10n.powerStateUnavailable
            return
        }
        setPower(accessoryID: accessoryID, inHomeID: homeID, isOn: !currentValue.boolValue)
    }

    func setPower(
        accessoryID: String,
        inHomeID homeID: String,
        isOn: Bool,
        refreshOnSuccess: Bool = true,
        clearPreviousError: Bool = true,
        completion: ((Bool) -> Void)? = nil
    ) {
        guard !controlState.pendingAccessoryIDs.contains(accessoryID) else {
            completion?(false)
            return
        }
        guard let homeManager,
              let home = homeManager.homes.first(where: { $0.uniqueIdentifier.uuidString == homeID }),
              let accessory = home.accessories.first(where: { $0.uniqueIdentifier.uuidString == accessoryID }),
              accessory.isReachable,
              let characteristic = Self.powerCharacteristic(for: accessory) else {
            actionError = L10n.noPowerControl
            completion?(false)
            return
        }
        if clearPreviousError { actionError = nil }
        controlState.pendingAccessoryIDs.insert(accessoryID)
        let value: NSNumber
        if characteristic.characteristicType == HMCharacteristicTypeActive {
            value = NSNumber(value: isOn ? 1 : 0)
        } else {
            value = NSNumber(value: isOn)
        }
        characteristic.writeValue(value) { [weak self] error in
            DispatchQueue.main.async {
                self?.controlState.pendingAccessoryIDs.remove(accessoryID)
                if let error {
                    self?.actionError = error.localizedDescription
                    completion?(false)
                    return
                }
                if refreshOnSuccess { self?.refreshAppleHome() }
                completion?(true)
            }
        }
    }

    func setHomeAssistantPower(
        control: HomeAssistantControl,
        isOn: Bool,
        refreshOnSuccess: Bool = true,
        clearPreviousError: Bool = true,
        completion: ((Bool) -> Void)? = nil
    ) {
        guard !controlState.pendingHomeAssistantEntityIDs.contains(control.entityID) else {
            completion?(false)
            return
        }
        guard isAvailableHomeAssistantControl(control) else {
            actionError = L10n.unavailable
            completion?(false)
            return
        }
        guard let expectedGeneration = homeAssistantConfigurationGeneration else {
            actionError = L10n.homeAssistantDataStale
            completion?(false)
            return
        }
        if clearPreviousError { actionError = nil }
        controlState.pendingHomeAssistantEntityIDs.insert(control.entityID)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try HomeAssistantBridge.setPower(
                    control,
                    isOn: isOn,
                    expectedGeneration: expectedGeneration
                )
                DispatchQueue.main.async {
                    self?.controlState.pendingHomeAssistantEntityIDs.remove(control.entityID)
                    if refreshOnSuccess { self?.refresh() }
                    completion?(true)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.controlState.pendingHomeAssistantEntityIDs.remove(control.entityID)
                    self?.actionError = error.localizedDescription
                    completion?(false)
                }
            }
        }
    }

    func setHomeAssistantBrightness(
        _ control: HomeAssistantControl,
        value: Double,
        refreshOnSuccess: Bool = true,
        clearPreviousError: Bool = true,
        completion: ((Bool) -> Void)? = nil
    ) {
        guard !controlState.pendingHomeAssistantEntityIDs.contains(control.entityID) else {
            completion?(false)
            return
        }
        guard isAvailableHomeAssistantControl(control) else {
            actionError = L10n.unavailable
            completion?(false)
            return
        }
        guard let expectedGeneration = homeAssistantConfigurationGeneration else {
            actionError = L10n.homeAssistantDataStale
            completion?(false)
            return
        }
        if clearPreviousError { actionError = nil }
        controlState.pendingHomeAssistantEntityIDs.insert(control.entityID)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try HomeAssistantBridge.setBrightness(
                    control,
                    value: value,
                    expectedGeneration: expectedGeneration
                )
                DispatchQueue.main.async {
                    self?.controlState.pendingHomeAssistantEntityIDs.remove(control.entityID)
                    if refreshOnSuccess { self?.refresh() }
                    completion?(true)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.controlState.pendingHomeAssistantEntityIDs.remove(control.entityID)
                    self?.actionError = error.localizedDescription
                    completion?(false)
                }
            }
        }
    }

    func setHomeAssistantFanPercentage(
        _ control: HomeAssistantControl,
        value: Double,
        completion: ((Bool) -> Void)? = nil
    ) {
        runHomeAssistantFanMutation(control, completion: completion) { generation in
            try HomeAssistantBridge.setFanPercentage(
                control,
                value: value,
                expectedGeneration: generation
            )
        }
    }

    func setHomeAssistantFanPreset(
        _ control: HomeAssistantControl,
        value: String,
        completion: ((Bool) -> Void)? = nil
    ) {
        runHomeAssistantFanMutation(control, completion: completion) { generation in
            try HomeAssistantBridge.setFanPreset(
                control,
                value: value,
                expectedGeneration: generation
            )
        }
    }

    /// One mutation boundary owns every fan-mode write. It rechecks live HA
    /// authority immediately before sending the command and publishes success
    /// only after the requested percentage or preset is read back.
    private func runHomeAssistantFanMutation(
        _ control: HomeAssistantControl,
        completion: ((Bool) -> Void)?,
        mutation: @escaping (String) throws -> Void
    ) {
        guard control.domain == "fan",
              !controlState.pendingHomeAssistantEntityIDs.contains(control.entityID) else {
            completion?(false)
            return
        }
        guard isAvailableHomeAssistantControl(control) else {
            actionError = L10n.unavailable
            completion?(false)
            return
        }
        guard let expectedGeneration = homeAssistantConfigurationGeneration else {
            actionError = L10n.homeAssistantDataStale
            completion?(false)
            return
        }
        actionError = nil
        controlState.pendingHomeAssistantEntityIDs.insert(control.entityID)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try mutation(expectedGeneration)
                DispatchQueue.main.async {
                    self?.controlState.pendingHomeAssistantEntityIDs.remove(control.entityID)
                    self?.refresh()
                    completion?(true)
                }
            } catch {
                DispatchQueue.main.async {
                    self?.controlState.pendingHomeAssistantEntityIDs.remove(control.entityID)
                    self?.actionError = error.localizedDescription
                    completion?(false)
                }
            }
        }
    }

    /// Executes a whole-room power change as one logical command. Individual
    /// writes retain their pending affordance, while the costly HomeKit/HA
    /// snapshot refresh happens once after the batch settles.
    func setRoomPower(
        accessoryIDs: [String],
        homeAssistantControls: [HomeAssistantControl],
        inHomeID homeID: String,
        isOn: Bool,
        completion: @escaping (BatchMutationResult) -> Void = { _ in }
    ) {
        actionError = nil
        let targets = accessoryIDs.map { BatchMutationTarget(source: .appleHome, id: $0) }
            + homeAssistantControls.map { BatchMutationTarget(source: .homeAssistant, id: $0.entityID) }
        runRoomBatch(
            targets: targets,
            includesHomeAssistant: !homeAssistantControls.isEmpty,
            completion: completion
        ) { target, finish in
            switch target.source {
            case .appleHome:
                self.setPower(
                    accessoryID: target.id,
                    inHomeID: homeID,
                    isOn: isOn,
                    refreshOnSuccess: false,
                    clearPreviousError: false,
                    completion: finish
                )
            case .homeAssistant:
                guard let control = homeAssistantControls.first(where: { $0.entityID == target.id }) else {
                    finish(false)
                    return
                }
                self.setHomeAssistantPower(
                    control: control,
                    isOn: isOn,
                    refreshOnSuccess: false,
                    clearPreviousError: false,
                    completion: finish
                )
            }
        }
    }

    func setRoomBrightness(
        accessoryIDs: [String],
        homeAssistantControls: [HomeAssistantControl],
        inHomeID homeID: String,
        value: Double,
        completion: @escaping (BatchMutationResult) -> Void = { _ in }
    ) {
        actionError = nil
        let targets = accessoryIDs.map { BatchMutationTarget(source: .appleHome, id: $0) }
            + homeAssistantControls.map { BatchMutationTarget(source: .homeAssistant, id: $0.entityID) }
        runRoomBatch(
            targets: targets,
            includesHomeAssistant: !homeAssistantControls.isEmpty,
            completion: completion
        ) { target, finish in
            switch target.source {
            case .appleHome:
                self.writeLightValue(
                    accessoryID: target.id,
                    inHomeID: homeID,
                    characteristicType: HMCharacteristicTypeBrightness,
                    value: value,
                    refreshOnSuccess: false,
                    clearPreviousError: false,
                    completion: finish
                )
            case .homeAssistant:
                guard let control = homeAssistantControls.first(where: { $0.entityID == target.id }) else {
                    finish(false)
                    return
                }
                self.setHomeAssistantBrightness(
                    control,
                    value: value,
                    refreshOnSuccess: false,
                    clearPreviousError: false,
                    completion: finish
                )
            }
        }
    }

    private func runRoomBatch(
        targets: [BatchMutationTarget],
        includesHomeAssistant: Bool,
        completion: @escaping (BatchMutationResult) -> Void,
        _ start: (BatchMutationTarget, @escaping (Bool) -> Void) -> Void
    ) {
        guard !targets.isEmpty else {
            completion(BatchMutationResult(total: 0, succeeded: 0))
            return
        }
        var remaining = targets.count
        var acceptedTargets = Set<BatchMutationTarget>()
        for target in targets {
            start(target) { [weak self] didSucceed in
                if didSucceed { acceptedTargets.insert(target) }
                remaining -= 1
                guard remaining == 0 else { return }
                let finalize: (Set<BatchMutationTarget>) -> Void = { confirmedTargets in
                    let failedTargets = targets.filter { !confirmedTargets.contains($0) }
                    let result = BatchMutationResult(
                        total: targets.count,
                        succeeded: targets.count - failedTargets.count,
                        failedTargets: failedTargets
                    )
                    if !result.isCompleteSuccess {
                        self?.actionError = L10n.roomCommandPartial(succeeded: result.succeeded, total: result.total)
                    }
                    if includesHomeAssistant {
                        self?.refresh()
                    } else {
                        self?.refreshAppleHome()
                    }
                    completion(result)
                }
                finalize(acceptedTargets)
            }
        }
    }

    /// Availability is rechecked at the shared mutation boundary so a stale
    /// card cannot command an entity that went offline after it was rendered.
    private func isAvailableHomeAssistantControl(_ control: HomeAssistantControl) -> Bool {
        homeAssistantDevices.contains { device in
            device.controls.contains {
                $0.entityID == control.entityID
                    && HomeAssistantMutationAuthority.permits(
                        snapshotFresh: homeAssistantControlSnapshotFresh,
                        deviceAvailable: device.available,
                        controlAvailable: $0.available
                    )
            }
        }
    }

    func setCoverPosition(
        accessoryID: String,
        inHomeID homeID: String,
        position: Int,
        completion: ((Bool) -> Void)? = nil
    ) {
        guard !controlState.pendingAccessoryIDs.contains(accessoryID) else {
            completion?(false)
            return
        }
        guard let homeManager,
              let home = homeManager.homes.first(where: { $0.uniqueIdentifier.uuidString == homeID }),
              let accessory = home.accessories.first(where: { $0.uniqueIdentifier.uuidString == accessoryID }),
              accessory.isReachable,
              let characteristic = Self.coverTargetPositionCharacteristic(for: accessory) else {
            actionError = L10n.noCoverControl
            completion?(false)
            return
        }

        let metadata = characteristic.metadata
        let minimum = (metadata?.minimumValue as? NSNumber)?.intValue ?? 0
        let maximum = (metadata?.maximumValue as? NSNumber)?.intValue ?? 100
        let boundedPosition = min(max(position, minimum), maximum)
        actionError = nil
        controlState.pendingAccessoryIDs.insert(accessoryID)
        characteristic.writeValue(NSNumber(value: boundedPosition)) { [weak self] error in
            DispatchQueue.main.async {
                self?.controlState.pendingAccessoryIDs.remove(accessoryID)
                if let error {
                    self?.actionError = error.localizedDescription
                    completion?(false)
                    return
                }
                self?.refreshAppleHome()
                completion?(true)
            }
        }
    }

    func setBrightness(accessoryID: String, inHomeID homeID: String, value: Double) {
        writeLightValue(
            accessoryID: accessoryID,
            inHomeID: homeID,
            characteristicType: HMCharacteristicTypeBrightness,
            value: value
        )
    }

    func setColor(accessoryID: String, inHomeID homeID: String, hue: Double, saturation: Double) {
        guard !controlState.pendingAccessoryIDs.contains(accessoryID) else { return }
        guard let accessory = controllableAccessory(accessoryID, homeID: homeID), accessory.isReachable,
              let hueCharacteristic = Self.lightCharacteristic(for: accessory, type: HMCharacteristicTypeHue),
              let saturationCharacteristic = Self.lightCharacteristic(for: accessory, type: HMCharacteristicTypeSaturation) else {
            actionError = L10n.noColourControl
            return
        }
        controlState.pendingAccessoryIDs.insert(accessoryID)
        actionError = nil
        let group = DispatchGroup()
        let errorLock = NSLock()
        var writeError: Error?
        for (characteristic, value) in [(hueCharacteristic, hue), (saturationCharacteristic, saturation)] {
            group.enter()
            characteristic.writeValue(NSNumber(value: bounded(value, for: characteristic))) { error in
                if let error {
                    errorLock.lock()
                    if writeError == nil { writeError = error }
                    errorLock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            self?.controlState.pendingAccessoryIDs.remove(accessoryID)
            errorLock.lock()
            let error = writeError
            errorLock.unlock()
            if let error {
                self?.actionError = error.localizedDescription
            } else {
                self?.refreshAppleHome()
            }
        }
    }

    func setColorTemperature(accessoryID: String, inHomeID homeID: String, value: Double) {
        writeLightValue(
            accessoryID: accessoryID,
            inHomeID: homeID,
            characteristicType: HMCharacteristicTypeColorTemperature,
            value: value
        )
    }

    /// A saturation-only edit must not resend a cached hue. Scenes and other
    /// controllers may have changed hue while the details sheet was open.
    func setSaturation(accessoryID: String, inHomeID homeID: String, value: Double) {
        writeLightValue(
            accessoryID: accessoryID,
            inHomeID: homeID,
            characteristicType: HMCharacteristicTypeSaturation,
            value: value,
            missingControlError: L10n.noColourControl
        )
    }

    @discardableResult
    func runScene(
        sceneID: String,
        inHomeID homeID: String,
        completion: ((Bool) -> Void)? = nil
    ) -> Bool {
        guard let homeManager,
              !controlState.pendingSceneIDs.contains(sceneID),
              let home = homeManager.homes.first(where: { $0.uniqueIdentifier.uuidString == homeID }),
              let scene = home.actionSets.first(where: { $0.uniqueIdentifier.uuidString == sceneID }) else {
            return false
        }
        actionError = nil
        controlState.pendingSceneIDs.insert(sceneID)
        home.executeActionSet(scene) { [weak self] error in
            DispatchQueue.main.async {
                self?.controlState.pendingSceneIDs.remove(sceneID)
                if let error {
                    self?.actionError = error.localizedDescription
                    completion?(false)
                } else {
                    self?.confirmLightingSceneState()
                    completion?(true)
                }
            }
        }
        return true
    }

    @discardableResult
    func runHueScene(_ scene: HueBridgeScene, completion: ((Bool) -> Void)? = nil) -> Bool {
        guard !huePairInFlight, hueBridgeConnectionState != .discovering else {
            actionError = L10n.huePairingBusy
            completion?(false)
            return false
        }
        guard !controlState.pendingHueSceneIDs.contains(scene.id) else { return false }
        actionError = nil
        controlState.pendingHueSceneIDs.insert(scene.id)
        hueBridge.activate(scene) { [weak self] result in
            DispatchQueue.main.async {
                self?.controlState.pendingHueSceneIDs.remove(scene.id)
                switch result {
                case .success:
                    self?.refreshHueScenes()
                    self?.confirmLightingSceneState()
                    completion?(true)
                case .failure(let error):
                    self?.actionError = error.localizedDescription
                    completion?(false)
                }
            }
        }
        return true
    }

    /// Both HomeKit and Hue acknowledge a scene before every lamp has updated
    /// its cached characteristics. Refreshing immediately can therefore copy
    /// the old power state back into the dashboard. A single settled read keeps
    /// the cards truthful without starting a per-lamp refresh storm.
    private func confirmLightingSceneState() {
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(750)) { [weak self] in
            self?.refresh()
        }
    }

    func connectPhilipsHueBridge() {
        guard !huePairInFlight else { return }
        cancelHueSceneRetry(resetAttempts: true)
        let generation = hueRefreshGeneration.begin()
        huePairInFlight = true
        hueBridgeConnectionState = .discovering
        hueBridge.pair { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.hueRefreshGeneration.accepts(generation) else { return }
                self.huePairInFlight = false
                switch result {
                case .success(let snapshot):
                    self.applyVerifiedHueSnapshot(snapshot)
                case .failure(let error as HueBridgeError) where error == .linkButtonRequired:
                    self.hueBridgeConnectionState = .needsLinkButton
                case .failure(let error):
                    self.hueBridgeConnectionState = .failed(error.localizedDescription)
                }
                if self.isHueSceneRefreshQueued {
                    self.isHueSceneRefreshQueued = false
                    self.refreshHueScenes()
                }
            }
        }
    }

    func retryPhilipsHueBridgeRefresh() {
        guard !huePairInFlight, !isHueSceneRefreshInFlight else { return }
        cancelHueSceneRetry(resetAttempts: true)
        refreshHueScenes()
    }

    private func refreshHueScenes() {
        guard !huePairInFlight else {
            isHueSceneRefreshQueued = true
            return
        }
        guard !isHueSceneRefreshInFlight else {
            isHueSceneRefreshQueued = true
            return
        }
        hueSceneRetryWorkItem?.cancel()
        hueSceneRetryWorkItem = nil
        let generation = hueRefreshGeneration.begin()
        isHueSceneRefreshInFlight = true
        hueBridge.refresh { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isHueSceneRefreshInFlight = false
                if self.hueRefreshGeneration.accepts(generation) {
                    switch result {
                    case .success(let snapshot):
                        // An authenticated empty snapshot is authoritative: it
                        // clears deleted scenes instead of pretending that a
                        // valid empty library was a transport failure.
                        self.applyVerifiedHueSnapshot(snapshot)
                    case .failure(let error):
                        self.handleHueSceneRefreshFailure(HueBridgeError.from(error))
                    }
                }
                if self.isHueSceneRefreshQueued && !self.huePairInFlight {
                    self.isHueSceneRefreshQueued = false
                    self.refreshHueScenes()
                }
            }
        }
    }

    private func applyVerifiedHueSnapshot(_ snapshot: HueSceneSnapshot) {
        cancelHueSceneRetry(resetAttempts: true)
        hueScenes = snapshot.scenes
        hasVerifiedHueSceneSnapshot = true
        hueBridgeHasStoredConfiguration = true
        hueBridgeConnectionState = .ready
    }

    private func handleHueSceneRefreshFailure(_ error: HueBridgeError) {
        let message = error.localizedDescription
        switch HueRefreshPolicy.disposition(
            for: error,
            completedRetryAttempts: hueSceneRetryAttempts,
            hasVerifiedCache: hasVerifiedHueSceneSnapshot
        ) {
        case .failed:
            cancelHueSceneRetry(resetAttempts: true)
            hueBridgeConnectionState = .failed(message)
        case .stale:
            hueSceneRetryWorkItem?.cancel()
            hueSceneRetryWorkItem = nil
            hueBridgeConnectionState = .stale(message)
        case .retry(let attempt):
            hueSceneRetryAttempts = attempt
            hueBridgeConnectionState = .retrying(message, attempt: attempt)
            scheduleHueSceneRetry(afterGeneration: hueRefreshGeneration.current)
        }
    }

    private func scheduleHueSceneRetry(afterGeneration generation: Int) {
        guard hueSceneRetryWorkItem == nil else { return }
        let retry = DispatchWorkItem { [weak self] in
            guard let self,
                  self.hueRefreshGeneration.accepts(generation),
                  !self.huePairInFlight else { return }
            self.hueSceneRetryWorkItem = nil
            self.refreshHueScenes()
        }
        hueSceneRetryWorkItem = retry
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(3), execute: retry)
    }

    private func cancelHueSceneRetry(resetAttempts: Bool) {
        hueSceneRetryWorkItem?.cancel()
        hueSceneRetryWorkItem = nil
        if resetAttempts { hueSceneRetryAttempts = 0 }
    }

    func saveCurrentLightingScene(
        name: String,
        accessoryIDs: Set<String>,
        roomIDs: Set<String>,
        inHomeID homeID: String,
        completion: @escaping (Bool) -> Void
    ) {
        let cleanName = SceneCreationKey.cleanName(name)
        guard let creationKey = SceneCreationKey(
            homeID: homeID,
            sceneName: cleanName,
            targetAccessoryIDs: accessoryIDs
        ) else {
            actionError = cleanName.isEmpty ? L10n.sceneNameRequired : L10n.noSceneLights
            completion(false)
            return
        }
        guard let homeManager,
              !accessoryIDs.isEmpty,
              !roomIDs.isEmpty,
              let home = homeManager.homes.first(where: { $0.uniqueIdentifier.uuidString == homeID }) else {
            actionError = L10n.noSceneLights
            completion(false)
            return
        }
        guard let accessories = lightingAccessories(
            withIDs: accessoryIDs,
            in: roomIDs,
            home: home
        ) else {
            actionError = L10n.sceneTargetsChanged
            completion(false)
            return
        }
        guard canSaveCurrentLightingScene(accessories: accessories) else {
            actionError = L10n.noSceneLights
            completion(false)
            return
        }
        guard beginSceneCreation(creationKey) else {
            actionError = L10n.sceneCreationInProgress
            completion(false)
            return
        }

        actionError = nil
        home.addActionSet(withName: cleanName) { [weak self] actionSet, error in
            DispatchQueue.main.async {
                guard let self else {
                    completion(false)
                    return
                }

                if let error {
                    guard let actionSet else {
                        self.actionError = error.localizedDescription
                        self.endSceneCreation(creationKey)
                        completion(false)
                        return
                    }
                    self.discardIncompleteScene(
                        actionSet,
                        from: home,
                        originalError: error.localizedDescription
                    ) {
                        self.endSceneCreation(creationKey)
                        completion(false)
                    }
                    return
                }
                guard let actionSet else {
                    self.actionError = L10n.sceneCreationFailed
                    self.endSceneCreation(creationKey)
                    completion(false)
                    return
                }

                // HomeKit may have changed while addActionSet was in flight.
                // Resolve the immutable requested IDs again; never widen to all
                // lights in the room or silently keep only the survivors.
                guard let homeManager = self.homeManager,
                      let currentHome = homeManager.homes.first(where: {
                    $0.uniqueIdentifier.uuidString == homeID
                }) else {
                    self.discardIncompleteScene(
                        actionSet,
                        from: home,
                        originalError: L10n.sceneTargetsChanged
                    ) {
                        self.endSceneCreation(creationKey)
                        completion(false)
                    }
                    return
                }
                guard let currentAccessories = self.lightingAccessories(
                    withIDs: accessoryIDs,
                    in: roomIDs,
                    home: currentHome
                ) else {
                    self.discardIncompleteScene(
                        actionSet,
                        from: currentHome,
                        originalError: L10n.sceneTargetsChanged
                    ) {
                        self.endSceneCreation(creationKey)
                        completion(false)
                    }
                    return
                }
                guard self.canSaveCurrentLightingScene(accessories: currentAccessories) else {
                    self.discardIncompleteScene(
                        actionSet,
                        from: currentHome,
                        originalError: L10n.noSceneLights
                    ) {
                        self.endSceneCreation(creationKey)
                        completion(false)
                    }
                    return
                }
                let actions = currentAccessories.flatMap(Self.sceneActions(for:))
                guard !actions.isEmpty else {
                    self.discardIncompleteScene(
                        actionSet,
                        from: currentHome,
                        originalError: L10n.noSceneLights
                    ) {
                        self.endSceneCreation(creationKey)
                        completion(false)
                    }
                    return
                }
                self.add(actions: actions, to: actionSet, in: currentHome) { succeeded in
                    self.endSceneCreation(creationKey)
                    if succeeded {
                        self.refreshAppleHome()
                    }
                    completion(succeeded)
                }
            }
        }
    }

    func canSaveCurrentLightingScene(
        accessoryIDs: Set<String>,
        roomIDs: Set<String>,
        inHomeID homeID: String
    ) -> Bool {
        guard let homeManager,
              !isSceneCreationInProgress(homeID: homeID, targetAccessoryIDs: accessoryIDs),
              !accessoryIDs.isEmpty,
              !roomIDs.isEmpty,
              let home = homeManager.homes.first(where: { $0.uniqueIdentifier.uuidString == homeID }) else {
            return false
        }
        guard let accessories = lightingAccessories(
            withIDs: accessoryIDs,
            in: roomIDs,
            home: home
        ) else { return false }
        return canSaveCurrentLightingScene(accessories: accessories)
    }

    func isSceneCreationInProgress(homeID: String, targetAccessoryIDs: Set<String>) -> Bool {
        pendingSceneCreationKeys.contains {
            $0.targets(homeID: homeID, accessoryIDs: targetAccessoryIDs)
        }
    }

    private func beginSceneCreation(_ key: SceneCreationKey) -> Bool {
        let acquired = sceneCreationGate.begin(key)
        pendingSceneCreationKeys = sceneCreationGate.pending
        return acquired
    }

    private func endSceneCreation(_ key: SceneCreationKey) {
        sceneCreationGate.end(key)
        pendingSceneCreationKeys = sceneCreationGate.pending
    }

    private func lightingAccessories(
        withIDs accessoryIDs: Set<String>,
        in roomIDs: Set<String>,
        home: HMHome
    ) -> [HMAccessory]? {
        let rooms = home.rooms.filter { roomIDs.contains($0.uniqueIdentifier.uuidString) }
        let byID = Dictionary(
            rooms
                .flatMap(\.accessories)
                .filter { accessoryIDs.contains($0.uniqueIdentifier.uuidString) }
                .map { ($0.uniqueIdentifier.uuidString, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        guard SceneTargetRevalidation.accepts(
            requestedIDs: accessoryIDs,
            resolvedIDs: Set(byID.keys)
        ) else { return nil }
        return accessoryIDs.sorted().compactMap { byID[$0] }
    }

    private func canSaveCurrentLightingScene(accessories: [HMAccessory]) -> Bool {
        let powerStates = accessories.map { accessory -> Bool? in
            guard accessory.isReachable,
                  let power = Self.lightCharacteristic(for: accessory, type: HMCharacteristicTypePowerState),
                  let value = power.value as? NSNumber else { return nil }
            return value.boolValue
        }
        guard powerStates.allSatisfy({ $0 != nil }) else { return false }
        return SceneSavePresentation.canSaveCurrentLighting(powerStates: powerStates.compactMap { $0 })
    }

    private func discardIncompleteScene(
        _ actionSet: HMActionSet,
        from home: HMHome,
        originalError: String,
        completion: @escaping () -> Void
    ) {
        home.removeActionSet(actionSet) { [weak self] cleanupError in
            DispatchQueue.main.async {
                self?.actionError = cleanupError.map {
                    L10n.sceneCleanupFailed(original: originalError, cleanup: $0.localizedDescription)
                } ?? originalError
                self?.refreshAppleHome()
                completion()
            }
        }
    }

    private func add(actions: [HMAction], to actionSet: HMActionSet, in home: HMHome, completion: @escaping (Bool) -> Void) {
        guard let action = actions.first else {
            completion(true)
            return
        }
        actionSet.addAction(action) { [weak self] error in
            if let error {
                home.removeActionSet(actionSet) { cleanupError in
                    DispatchQueue.main.async {
                        self?.actionError = cleanupError.map {
                            L10n.sceneCleanupFailed(original: error.localizedDescription, cleanup: $0.localizedDescription)
                        } ?? error.localizedDescription
                        self?.refreshAppleHome()
                        completion(false)
                    }
                }
                return
            }
            DispatchQueue.main.async {
                self?.add(actions: Array(actions.dropFirst()), to: actionSet, in: home, completion: completion)
            }
        }
    }

    private func writeLightValue(
        accessoryID: String,
        inHomeID homeID: String,
        characteristicType: String,
        value: Double,
        refreshOnSuccess: Bool = true,
        clearPreviousError: Bool = true,
        missingControlError: String = L10n.noBrightnessControl,
        completion: ((Bool) -> Void)? = nil
    ) {
        guard !controlState.pendingAccessoryIDs.contains(accessoryID) else {
            completion?(false)
            return
        }
        guard let accessory = controllableAccessory(accessoryID, homeID: homeID), accessory.isReachable,
              let characteristic = Self.lightCharacteristic(for: accessory, type: characteristicType) else {
            actionError = missingControlError
            completion?(false)
            return
        }
        controlState.pendingAccessoryIDs.insert(accessoryID)
        if clearPreviousError { actionError = nil }
        characteristic.writeValue(NSNumber(value: bounded(value, for: characteristic))) { [weak self] error in
            DispatchQueue.main.async {
                self?.controlState.pendingAccessoryIDs.remove(accessoryID)
                if let error {
                    self?.actionError = error.localizedDescription
                    completion?(false)
                } else {
                    if refreshOnSuccess { self?.refreshAppleHome() }
                    completion?(true)
                }
            }
        }
    }

    private func controllableAccessory(_ accessoryID: String, homeID: String) -> HMAccessory? {
        homeManager?.homes.first(where: { $0.uniqueIdentifier.uuidString == homeID })?
            .accessories.first(where: { $0.uniqueIdentifier.uuidString == accessoryID })
    }

    private func bounded(_ value: Double, for characteristic: HMCharacteristic) -> Double {
        let minimum = (characteristic.metadata?.minimumValue as? NSNumber)?.doubleValue ?? 0
        let maximum = (characteristic.metadata?.maximumValue as? NSNumber)?.doubleValue ?? 100
        return min(max(value, minimum), maximum)
    }

    private static func powerCharacteristic(for accessory: HMAccessory) -> HMCharacteristic? {
        let supportedServices = [HMServiceTypeLightbulb, HMServiceTypeSwitch, HMServiceTypeOutlet, HMServiceTypeFan]
        if let characteristic = accessory.services
            .first(where: { supportedServices.contains($0.serviceType) })?
            .characteristics
            .first(where: {
                $0.characteristicType == HMCharacteristicTypePowerState
                    && $0.properties.contains(HMCharacteristicPropertyWritable)
            }) {
            return characteristic
        }

        return accessory.services
            .first(where: { $0.serviceType == HMServiceTypeAirPurifier })?
            .characteristics
            .first(where: {
                $0.characteristicType == HMCharacteristicTypeActive
                    && $0.properties.contains(HMCharacteristicPropertyWritable)
            })
    }

    private static func coverTargetPositionCharacteristic(for accessory: HMAccessory) -> HMCharacteristic? {
        accessory.services
            .first(where: { $0.serviceType == HMServiceTypeWindowCovering })?
            .characteristics
            .first(where: {
                $0.characteristicType == HMCharacteristicTypeTargetPosition
                    && $0.properties.contains(HMCharacteristicPropertyWritable)
            })
    }

    private static func coverCurrentPositionCharacteristic(for accessory: HMAccessory) -> HMCharacteristic? {
        accessory.services
            .first(where: { $0.serviceType == HMServiceTypeWindowCovering })?
            .characteristics
            .first(where: { $0.characteristicType == HMCharacteristicTypeCurrentPosition })
    }

    private static func lightCharacteristic(for accessory: HMAccessory, type: String) -> HMCharacteristic? {
        accessory.services
            .first(where: { $0.serviceType == HMServiceTypeLightbulb })?
            .characteristics
            .first(where: {
                $0.characteristicType == type && $0.properties.contains(HMCharacteristicPropertyWritable)
            })
    }

    private static let observedCharacteristicTypes: Set<String> = [
        HMCharacteristicTypePowerState,
        HMCharacteristicTypeActive,
        HMCharacteristicTypeCurrentPosition,
        HMCharacteristicTypeBrightness,
        HMCharacteristicTypeHue,
        HMCharacteristicTypeSaturation,
        HMCharacteristicTypeColorTemperature,
        HMCharacteristicTypeSmokeDetected,
        HMCharacteristicTypeCarbonMonoxideDetected,
        HMCharacteristicTypeContactState,
        HMCharacteristicTypeLeakDetected,
        HMCharacteristicTypeMotionDetected,
        HMCharacteristicTypeOccupancyDetected,
        HMCharacteristicTypeStatusTampered,
        HMCharacteristicTypeStatusLowBattery,
        HMCharacteristicTypeCurrentTemperature,
        HMCharacteristicTypeCurrentRelativeHumidity,
        HMCharacteristicTypeAirQuality,
        HMCharacteristicTypePM2_5Density,
        HMCharacteristicTypeFilterLifeLevel,
        HMCharacteristicTypeCurrentAirPurifierState,
        HMCharacteristicTypeTargetAirPurifierState,
        HMCharacteristicTypeRotationSpeed,
    ]

    private static func observedStateCharacteristics(for accessory: HMAccessory) -> [HMCharacteristic] {
        var seen = Set<UUID>()
        return accessory.services
            .flatMap(\.characteristics)
            .filter { observedCharacteristicTypes.contains($0.characteristicType) }
            .filter { seen.insert($0.uniqueIdentifier).inserted }
    }

    private enum SensorValueKind {
        case binary
        case measurement(unit: String)
        case airQuality
    }

    private struct SensorDetailDescriptor {
        let name: String
        let deviceClass: String
        let valueKind: SensorValueKind
    }

    private static func sensorDetails(for accessory: HMAccessory) -> [DeviceDetail] {
        let identity = [accessory.name, accessory.model]
            .compactMap { $0 }
            .joined(separator: " ")
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            .lowercased()
        let carbonMonoxideClass = identity.contains("gas") ? "gas" : "carbon_monoxide"
        let carbonMonoxideName = identity.contains("gas") ? L10n.gas : L10n.carbonMonoxide

        let descriptors: [String: SensorDetailDescriptor] = [
            HMCharacteristicTypeSmokeDetected: .init(name: L10n.smoke, deviceClass: "smoke", valueKind: .binary),
            HMCharacteristicTypeCarbonMonoxideDetected: .init(name: carbonMonoxideName, deviceClass: carbonMonoxideClass, valueKind: .binary),
            HMCharacteristicTypeContactState: .init(name: L10n.contact, deviceClass: "contact", valueKind: .binary),
            HMCharacteristicTypeLeakDetected: .init(name: L10n.leak, deviceClass: "moisture", valueKind: .binary),
            HMCharacteristicTypeMotionDetected: .init(name: L10n.motion, deviceClass: "motion", valueKind: .binary),
            HMCharacteristicTypeOccupancyDetected: .init(name: L10n.occupancy, deviceClass: "occupancy", valueKind: .binary),
            HMCharacteristicTypeStatusTampered: .init(name: L10n.tamper, deviceClass: "tamper", valueKind: .binary),
            HMCharacteristicTypeStatusLowBattery: .init(name: L10n.battery, deviceClass: "battery", valueKind: .binary),
            HMCharacteristicTypeCurrentTemperature: .init(name: L10n.temperature, deviceClass: "temperature", valueKind: .measurement(unit: "°C")),
            HMCharacteristicTypeCurrentRelativeHumidity: .init(name: L10n.humidity, deviceClass: "humidity", valueKind: .measurement(unit: "%")),
            HMCharacteristicTypeAirQuality: .init(name: L10n.airQualityLabel, deviceClass: "air_quality", valueKind: .airQuality),
            HMCharacteristicTypePM2_5Density: .init(name: "PM2.5", deviceClass: "pm25", valueKind: .measurement(unit: "μg/m³")),
            HMCharacteristicTypeFilterLifeLevel: .init(name: L10n.filterLifetime, deviceClass: "filter_lifetime", valueKind: .measurement(unit: "%")),
        ]

        let details = accessory.services.flatMap(\.characteristics).compactMap { characteristic -> DeviceDetail? in
            guard let descriptor = descriptors[characteristic.characteristicType],
                  let rawValue = (characteristic.value as? NSNumber)?.doubleValue else { return nil }
            switch descriptor.valueKind {
            case .binary:
                guard let state = AppleHomeSensorStateNormalizer.binaryState(rawValue: rawValue) else { return nil }
                return DeviceDetail(name: descriptor.name, state: state, unit: "", deviceClass: descriptor.deviceClass)
            case .measurement(let unit):
                guard let value = AppleHomeSensorStateNormalizer.measurement(rawValue: rawValue) else { return nil }
                let state = value.formatted(.number.precision(.fractionLength(0...1)))
                return DeviceDetail(name: descriptor.name, state: state, unit: unit, deviceClass: descriptor.deviceClass)
            case .airQuality:
                guard let state = AppleHomeSensorStateNormalizer.airQuality(rawValue: rawValue) else { return nil }
                return DeviceDetail(name: descriptor.name, state: state, unit: "", deviceClass: descriptor.deviceClass)
            }
        }
        return DeviceDetailReconciler.merge(authoritative: [], fallback: details)
    }

    private static func sceneActions(for accessory: HMAccessory) -> [HMAction] {
        guard accessory.isReachable else { return [] }
        let types = [
            HMCharacteristicTypePowerState,
            HMCharacteristicTypeBrightness,
        ]
        var actions = types.compactMap { type -> HMAction? in
            guard let characteristic = lightCharacteristic(for: accessory, type: type),
                  let value = characteristic.value as? NSNumber else { return nil }
            return HMCharacteristicWriteAction(characteristic: characteristic, targetValue: value)
        }

        let hue = lightCharacteristic(for: accessory, type: HMCharacteristicTypeHue)
        let saturation = lightCharacteristic(for: accessory, type: HMCharacteristicTypeSaturation)
        let saturationValue = (saturation?.value as? NSNumber)?.doubleValue ?? 0
        if saturationValue > 0.05,
           let hue,
           let saturation,
           let hueValue = hue.value as? NSNumber,
           let saturationValue = saturation.value as? NSNumber {
            actions.append(HMCharacteristicWriteAction(characteristic: hue, targetValue: hueValue))
            actions.append(HMCharacteristicWriteAction(characteristic: saturation, targetValue: saturationValue))
        } else if let temperature = lightCharacteristic(for: accessory, type: HMCharacteristicTypeColorTemperature),
                  let value = temperature.value as? NSNumber {
            actions.append(HMCharacteristicWriteAction(characteristic: temperature, targetValue: value))
        }
        return actions
    }

    private static func sceneSnapshot(_ scene: HMActionSet, in home: HMHome) -> SceneSnapshot {
        let writes = scene.actions.compactMap { $0 as? HMCharacteristicWriteAction<NSNumber> }
        let accessoryIDs = Set(scene.actions.compactMap { action -> UUID? in
            (action as? HMCharacteristicWriteAction<NSNumber>)?.characteristic.service?.accessory?.uniqueIdentifier
        })
        let sceneRooms = home.rooms.filter { room in
            room.accessories.contains { accessoryIDs.contains($0.uniqueIdentifier) }
        }
        let accentGroups = Dictionary(grouping: writes) { write in
            write.characteristic.service?.accessory?.uniqueIdentifier.uuidString ?? ""
        }
        let accents = accentGroups.keys.sorted().compactMap { accessoryID -> SceneAccent? in
            let accessoryWrites = accentGroups[accessoryID, default: []]
            let hue = accessoryWrites.first(where: { $0.characteristic.characteristicType == HMCharacteristicTypeHue })?.targetValue.doubleValue
            let saturation = accessoryWrites.first(where: { $0.characteristic.characteristicType == HMCharacteristicTypeSaturation })?.targetValue.doubleValue
            let colorTemperature = accessoryWrites.first(where: { $0.characteristic.characteristicType == HMCharacteristicTypeColorTemperature })?.targetValue.doubleValue
            return SceneAccent.apple(hue: hue, saturation: saturation, colorTemperature: colorTemperature)
        }
        return SceneSnapshot(
            id: scene.uniqueIdentifier.uuidString,
            name: scene.name,
            roomID: sceneRooms.count == 1 ? sceneRooms[0].uniqueIdentifier.uuidString : nil,
            roomIDs: sceneRooms.map { $0.uniqueIdentifier.uuidString }.sorted(),
            actionCount: scene.actions.count,
            isExecuting: scene.isExecuting,
            accents: accents
        )
    }

    private static func snapshot(home: HMHome) -> HomeSnapshot {
        struct BridgeInfo {
            let id: String
            let name: String
            let manufacturer: String?
            let model: String?
            let isHomeAssistant: Bool
        }
        var bridgeInfo: [UUID: BridgeInfo] = [:]
        for bridge in home.accessories {
            let identity = [bridge.manufacturer, bridge.model]
                .compactMap { $0 }
                .joined(separator: " ")
                .lowercased()
            let isHomeAssistant = identity.contains("home assistant")
                || (identity.isEmpty && bridge.name.localizedCaseInsensitiveContains("home assistant"))
            for accessory in bridge.bridgedAccessories {
                bridgeInfo[accessory.uniqueIdentifier] = BridgeInfo(
                    id: bridge.uniqueIdentifier.uuidString,
                    name: bridge.name,
                    manufacturer: bridge.manufacturer,
                    model: bridge.model,
                    isHomeAssistant: isHomeAssistant
                )
            }
        }
        return HomeSnapshot(
            id: home.uniqueIdentifier.uuidString,
            name: home.name,
            rooms: home.rooms.map { RoomSnapshot(id: $0.uniqueIdentifier.uuidString, name: $0.name) },
            accessories: home.accessories.map {
                let powerCharacteristic = powerCharacteristic(for: $0)
                let power = powerCharacteristic?.value as? NSNumber
                let coverTargetPosition = coverTargetPositionCharacteristic(for: $0)
                let coverCurrentPosition = coverCurrentPositionCharacteristic(for: $0)?.value as? NSNumber
                let brightnessCharacteristic = lightCharacteristic(for: $0, type: HMCharacteristicTypeBrightness)
                let hueCharacteristic = lightCharacteristic(for: $0, type: HMCharacteristicTypeHue)
                let saturationCharacteristic = lightCharacteristic(for: $0, type: HMCharacteristicTypeSaturation)
                let colorTemperatureCharacteristic = lightCharacteristic(for: $0, type: HMCharacteristicTypeColorTemperature)
                let bridge = bridgeInfo[$0.uniqueIdentifier]
                return AccessorySnapshot(
                    id: $0.uniqueIdentifier.uuidString,
                    name: $0.name,
                    roomID: $0.room?.uniqueIdentifier.uuidString,
                    room: $0.room?.name,
                    category: $0.category.categoryType,
                    reachable: $0.isReachable,
                    bridged: $0.isBridged,
                    bridge: bridge?.name,
                    bridgeID: bridge?.id,
                    bridgeManufacturer: bridge?.manufacturer,
                    bridgeModel: bridge?.model,
                    isHomeAssistantProxy: bridge?.isHomeAssistant == true,
                    manufacturer: $0.manufacturer,
                    model: $0.model,
                    hasPowerControl: powerCharacteristic != nil,
                    powerState: power?.boolValue,
                    hasCoverControl: coverTargetPosition != nil,
                    coverPosition: coverCurrentPosition?.intValue,
                    hasBrightnessControl: brightnessCharacteristic != nil,
                    brightness: (brightnessCharacteristic?.value as? NSNumber)?.doubleValue,
                    hasColorControl: hueCharacteristic != nil && saturationCharacteristic != nil,
                    hue: (hueCharacteristic?.value as? NSNumber)?.doubleValue,
                    saturation: (saturationCharacteristic?.value as? NSNumber)?.doubleValue,
                    hasColorTemperatureControl: colorTemperatureCharacteristic != nil,
                    colorTemperature: (colorTemperatureCharacteristic?.value as? NSNumber)?.doubleValue,
                    colorTemperatureMinimum: (colorTemperatureCharacteristic?.metadata?.minimumValue as? NSNumber)?.doubleValue,
                    colorTemperatureMaximum: (colorTemperatureCharacteristic?.metadata?.maximumValue as? NSNumber)?.doubleValue,
                    details: sensorDetails(for: $0),
                    services: $0.services.map(\.serviceType)
                )
            },
            scenes: home.actionSets
                .filter { $0.actionSetType == HMActionSetTypeUserDefined && !$0.actions.isEmpty }
                .map { sceneSnapshot($0, in: home) }
        )
    }

    private static func hasHomeAssistantBridgeEvidence(_ accessory: AccessorySnapshot) -> Bool {
        if accessory.isHomeAssistantProxy { return true }
        let identity = [accessory.manufacturer, accessory.model]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()
        return identity.contains("home assistant")
    }
}

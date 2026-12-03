import Foundation

/// Central runtime boundary for side-effectful integrations. Xcode launches
/// the application host while loading its XCTest bundle, so the app process
/// must identify that mode before reading Keychain, creating HMHomeManager or
/// starting local-network clients.
enum AppRuntimeEnvironment {
    static func isAutomatedTest(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        environment["HOMEFRAME_AUTOMATED_TESTS"] == "1"
            || environment["XCTestConfigurationFilePath"] != nil
            || environment["XCTestBundlePath"] != nil
    }
}

enum HomeKitAlertSupportLaunchPolicy {
    static let argument = "--configure-apple-home-alerts"

    static func shouldRun(arguments: [String], isAutomatedTest: Bool) -> Bool {
        !isAutomatedTest && arguments.contains(argument)
    }
}

struct IntegrationStartupPolicy: Equatable {
    let startAppleHome: Bool
    let startExternalIntegrations: Bool

    static func resolve(
        requestedAppleHome: Bool,
        requestedExternalIntegrations: Bool,
        isAutomatedTest: Bool
    ) -> Self {
        guard !isAutomatedTest else {
            return Self(startAppleHome: false, startExternalIntegrations: false)
        }
        return Self(
            startAppleHome: requestedAppleHome,
            startExternalIntegrations: requestedExternalIntegrations
        )
    }
}

enum HomeAssistantRecoveryAction: Equatable {
    case retry
    case openSystemSettings
    case reconfigure
}

/// Permission and configuration failures require a user action. HomeKit
/// callbacks, scene refreshes and other automatic dashboard triggers must not
/// keep probing Home Assistant while either failure is visible.
enum HomeAssistantAutomaticRefreshPolicy {
    static func allows(
        hasVisibleFailure: Bool,
        recoveryAction: HomeAssistantRecoveryAction
    ) -> Bool {
        !hasVisibleFailure || recoveryAction == .retry
    }
}

enum LocalNetworkPermissionRequestPolicy {
    static func shouldRequest(
        startsExternalIntegrations: Bool,
        homeAssistantConfigured: Bool,
        hueConfigured: Bool
    ) -> Bool {
        startsExternalIntegrations && (homeAssistantConfigured || hueConfigured)
    }
}

enum HomeAssistantConnectionWaitPolicy {
    static func shouldWait(
        connected: Bool,
        localNetworkPermissionDenied: Bool,
        beforeDeadline: Bool
    ) -> Bool {
        !connected && !localNetworkPermissionDenied && beforeDeadline
    }
}

/// Home Assistant requires every command identifier to be unique for the
/// lifetime of a WebSocket connection. Homeframe can own several sockets at
/// once (the event stream plus short-lived registry requests), so identifiers
/// come from one process-wide, locked sequence instead of each caller starting
/// again at `1`. This also makes overlapping refreshes harmless.
final class HomeAssistantMessageIDAllocator {
    private let lock = NSLock()
    private var nextValue: Int

    init(seed: Int = Int.random(in: 1...1_000_000_000)) {
        precondition(seed > 0 && seed < Int.max)
        nextValue = seed
    }

    func take() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let value = nextValue
        nextValue = nextValue == Int.max - 1 ? 1 : nextValue + 1
        return value
    }
}

/// Provider-neutral detail shown in a device sheet. Both Home Assistant and
/// Apple Home can report the same physical sensor; provenance is resolved
/// before presentation rather than encoded in this value type.
struct DeviceDetail: Codable, Hashable {
    let name: String
    let state: String
    let unit: String
    let deviceClass: String

    enum CodingKeys: String, CodingKey {
        case name, state, unit
        case deviceClass = "device_class"
    }
}

/// Fresh Home Assistant details are authoritative. Apple Home characteristics
/// are a fallback for missing classes and keep a safety sensor informative
/// while the direct HA inventory is loading or reconnecting.
enum DeviceDetailReconciler {
    static func merge(
        authoritative: [DeviceDetail],
        fallback: [DeviceDetail]
    ) -> [DeviceDetail] {
        var seen = Set<String>()
        return (authoritative + fallback).filter { detail in
            seen.insert(identity(for: detail)).inserted
        }
    }

    private static func identity(for detail: DeviceDetail) -> String {
        let deviceClass = normalized(detail.deviceClass)
        if !deviceClass.isEmpty { return "class:\(deviceClass)" }
        return "name:\(normalized(detail.name))"
    }

    private static func normalized(_ value: String) -> String {
        value.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        .components(separatedBy: CharacterSet.alphanumerics.inverted)
        .filter { !$0.isEmpty }
        .joined(separator: " ")
    }
}

/// HomeKit safety characteristics are small integer enums, not arbitrary
/// truthy values. Rejecting unexpected values prevents a malformed or future
/// enum case from being displayed as a false alarm or a false all-clear.
enum AppleHomeSensorStateNormalizer {
    static func binaryState(rawValue: Double?) -> String? {
        guard let rawValue, rawValue.isFinite else { return nil }
        switch rawValue {
        case 0: return "off"
        case 1: return "on"
        default: return nil
        }
    }

    static func measurement(rawValue: Double?) -> Double? {
        guard let rawValue, rawValue.isFinite else { return nil }
        return rawValue
    }

    static func airQuality(rawValue: Double?) -> String? {
        guard let rawValue, rawValue.isFinite else { return nil }
        switch rawValue {
        case 1: return "excellent"
        case 2: return "good"
        case 3: return "moderate"
        case 4: return "inferior"
        case 5: return "poor"
        default: return nil
        }
    }
}

/// Decides whether values may be described as live. Cached provider telemetry
/// remains useful in diagnostics, but never wins the compact card unless the
/// same provider snapshot is fresh, available and actually contains a value.
enum LiveTelemetryAuthority {
    static func usesAuthoritativeProvider(
        snapshotFresh: Bool,
        deviceAvailable: Bool,
        hasValues: Bool
    ) -> Bool {
        snapshotFresh && deviceAvailable && hasValues
    }
}

/// Result of one logical command that fans out to several concrete targets.
/// Callers may animate optimistically, but must reconcile against this result
/// and never infer success merely because every callback arrived.
struct BatchMutationTarget: Hashable {
    enum Source: Hashable {
        case appleHome
        case homeAssistant
    }

    let source: Source
    let id: String
}

struct BatchMutationResult: Equatable {
    let total: Int
    let succeeded: Int
    let failedTargets: [BatchMutationTarget]

    init(total: Int, succeeded: Int, failedTargets: [BatchMutationTarget] = []) {
        self.total = total
        self.succeeded = succeeded
        self.failedTargets = failedTargets
    }

    var failed: Int { max(total - succeeded, 0) }
    var isCompleteSuccess: Bool { total > 0 && succeeded == total }

    func failedTargetIDs(for source: BatchMutationTarget.Source) -> Set<String> {
        Set(failedTargets.compactMap { $0.source == source ? $0.id : nil })
    }
}

enum BatchRetryScope {
    static func currentTargetIDs(failedIDs: [String], currentIDs: Set<String>) -> [String] {
        failedIDs.filter(currentIDs.contains)
    }
}

enum RoomLightCommandKind: Hashable {
    case power
    case brightness
}

struct RoomLightRetryKey: Hashable {
    let homeID: String
    let displayRoomID: String
    let kind: RoomLightCommandKind
}

enum RoomLightRequestedValue: Equatable {
    case power(Bool)
    case brightness(Double)
}

struct RoomLightRetryTransaction: Equatable {
    let requestedValue: RoomLightRequestedValue
    let failedAppleAccessoryIDs: [String]
    let failedHomeAssistantEntityIDs: [String]

    var isEmpty: Bool {
        failedAppleAccessoryIDs.isEmpty && failedHomeAssistantEntityIDs.isEmpty
    }
}

struct RoomLightCommandToken: Hashable {
    fileprivate let id: UUID
}

/// An optimistic preview may advance only after the shared mutation boundary
/// grants a command token. A rejected click from another window must not make
/// the callback of the real in-flight command look stale.
struct CommandAttemptGeneration: Equatable {
    private(set) var current = 0

    mutating func accept<Token>(_ token: Token?) -> (token: Token, generation: Int)? {
        guard let token else { return nil }
        current += 1
        return (token, current)
    }

    func isCurrent(_ generation: Int) -> Bool {
        generation == current
    }
}

/// Retry ownership belongs to the store rather than to either room view. A
/// logical room command has at most one writer across every app window; its
/// token also makes callbacks harmless after an explicit cancellation.
struct RoomLightRetryRegistry: Equatable {
    private(set) var transactions: [RoomLightRetryKey: RoomLightRetryTransaction] = [:]
    private var activeTokens: [RoomLightRetryKey: RoomLightCommandToken] = [:]

    mutating func begin(
        key: RoomLightRetryKey,
        requestedValue: RoomLightRequestedValue
    ) -> RoomLightCommandToken? {
        guard activeTokens[key] == nil else { return nil }
        let token = RoomLightCommandToken(id: UUID())
        activeTokens[key] = token
        transactions.removeValue(forKey: key)
        return token
    }

    @discardableResult
    mutating func finish(
        key: RoomLightRetryKey,
        token: RoomLightCommandToken,
        requestedValue: RoomLightRequestedValue,
        result: BatchMutationResult
    ) -> Bool {
        guard activeTokens[key] == token else { return false }
        activeTokens.removeValue(forKey: key)
        let transaction = RoomLightRetryTransaction(
            requestedValue: requestedValue,
            failedAppleAccessoryIDs: result.failedTargetIDs(for: .appleHome).sorted(),
            failedHomeAssistantEntityIDs: result.failedTargetIDs(for: .homeAssistant).sorted()
        )
        if result.isCompleteSuccess || transaction.isEmpty {
            transactions.removeValue(forKey: key)
        } else {
            transactions[key] = transaction
        }
        return true
    }

    mutating func clear(_ key: RoomLightRetryKey) {
        activeTokens.removeValue(forKey: key)
        transactions.removeValue(forKey: key)
    }
}

/// Tracks the concrete targets that committed during a partially successful
/// operation. A retry is the same operation only when its key also contains
/// the requested replacement value; a changed name or room is a new action.
struct MutationRetryLedger: Equatable {
    private(set) var succeededKeys: Set<String> = []

    mutating func recordSuccess(_ key: String) {
        succeededKeys.insert(key)
    }

    mutating func recordSuccesses<S: Sequence>(_ keys: S) where S.Element == String {
        succeededKeys.formUnion(keys)
    }

    mutating func clear<S: Sequence>(_ keys: S) where S.Element == String {
        succeededKeys.subtract(keys)
    }

    func pendingKeys(from keys: [String]) -> [String] {
        keys.filter { !succeededKeys.contains($0) }
    }
}

struct DeviceManagementRetryScope: Hashable {
    enum Kind: Hashable {
        case rename
        case moveAppleHome
        case moveHomeAssistant
        case removeAppleHome
    }

    let kind: Kind
    let homeID: String?
    let appleAccessoryIDs: [String]
    let homeAssistantDeviceID: String?

    init(
        kind: Kind,
        homeID: String?,
        appleAccessoryIDs: [String],
        homeAssistantDeviceID: String?
    ) {
        self.kind = kind
        self.homeID = homeID
        self.appleAccessoryIDs = Array(Set(appleAccessoryIDs)).sorted()
        self.homeAssistantDeviceID = homeAssistantDeviceID
    }
}

enum DeviceManagementRetryDraft: Equatable {
    case name(String)
    case destinationID(String)
    case none
}

struct DeviceManagementRetryPlan: Equatable {
    let actionKeys: [String]
    let draft: DeviceManagementRetryDraft
}

struct DeviceManagementAttempt: Equatable {
    fileprivate let token: UUID
    let pendingKeys: [String]
}

/// Stores both the desired replacement and the per-source commit ledger. A
/// recreated sheet can therefore rebuild the exact operation instead of
/// guessing from a display name that may already reflect only one source.
struct DeviceManagementRetryRegistry: Equatable {
    private(set) var ledger = MutationRetryLedger()
    private(set) var plans: [DeviceManagementRetryScope: DeviceManagementRetryPlan] = [:]
    private var activeTokens: [DeviceManagementRetryScope: UUID] = [:]

    mutating func begin(
        scope: DeviceManagementRetryScope,
        actionKeys: [String],
        draft: DeviceManagementRetryDraft
    ) -> DeviceManagementAttempt? {
        guard activeTokens[scope] == nil else { return nil }
        let canonicalKeys = Array(Set(actionKeys)).sorted()
        let replacement = DeviceManagementRetryPlan(actionKeys: canonicalKeys, draft: draft)
        if let previous = plans[scope] {
            let isRetrySubset = previous.draft == draft
                && Set(canonicalKeys).isSubset(of: Set(previous.actionKeys))
            if !isRetrySubset && previous != replacement {
                ledger.clear(previous.actionKeys)
                plans[scope] = replacement
            }
        } else {
            plans[scope] = replacement
        }
        let token = UUID()
        activeTokens[scope] = token
        return DeviceManagementAttempt(
            token: token,
            pendingKeys: ledger.pendingKeys(from: canonicalKeys)
        )
    }

    @discardableResult
    mutating func finish(
        scope: DeviceManagementRetryScope,
        attempt: DeviceManagementAttempt,
        succeededKeys: [String],
        failedKeys: [String]
    ) -> Bool {
        guard activeTokens[scope] == attempt.token,
              let plan = plans[scope] else { return false }
        activeTokens.removeValue(forKey: scope)
        ledger.recordSuccesses(succeededKeys.filter { plan.actionKeys.contains($0) })
        let remainingKeys = ledger.pendingKeys(from: plan.actionKeys)
        if failedKeys.isEmpty && remainingKeys.isEmpty {
            ledger.clear(plan.actionKeys)
            plans.removeValue(forKey: scope)
        }
        return true
    }

    mutating func cancel(_ scope: DeviceManagementRetryScope) {
        activeTokens.removeValue(forKey: scope)
        if let plan = plans.removeValue(forKey: scope) {
            ledger.clear(plan.actionKeys)
        }
    }

    func plan(for scope: DeviceManagementRetryScope) -> DeviceManagementRetryPlan? {
        plans[scope]
    }

    /// An automatic card split may present only one of the original concrete
    /// sources. Resume the unique operation whose target set contains that
    /// source; ambiguity is deliberately rejected.
    func resumableScope(matching candidate: DeviceManagementRetryScope) -> DeviceManagementRetryScope? {
        let matches = plans.keys.filter { existing in
            guard existing.kind == candidate.kind,
                  existing.homeID == candidate.homeID else { return false }
            let candidateApple = Set(candidate.appleAccessoryIDs)
            let existingApple = Set(existing.appleAccessoryIDs)
            let appleMatches = !candidateApple.isEmpty
                && candidateApple.isSubset(of: existingApple)
            let homeAssistantMatches = candidate.homeAssistantDeviceID != nil
                && candidate.homeAssistantDeviceID == existing.homeAssistantDeviceID
            return appleMatches || homeAssistantMatches
        }
        return matches.count == 1 ? matches[0] : nil
    }
}

/// A stable source target may have only one management mutation in flight.
/// The view can disappear and be recreated without releasing this gate.
struct MutationTargetGate: Equatable {
    private(set) var pending: Set<String> = []

    mutating func begin(_ key: String) -> Bool {
        guard !pending.contains(key) else { return false }
        pending.insert(key)
        return true
    }

    mutating func end(_ key: String) {
        pending.remove(key)
    }
}

/// Home Assistant's device registry also contains integrations, add-ons and
/// coordinator services. Those records may expose switches or diagnostics,
/// but they are infrastructure rather than household devices and must never
/// become dashboard cards. A normal device without an area remains visible so
/// the user can assign it to a room.
enum HomeAssistantRegistryDeviceVisibility {
    static func isInfrastructure(
        entryType: String?,
        manufacturer: String?,
        model: String?
    ) -> Bool {
        if normalize(entryType) == "service" { return true }

        let normalizedManufacturer = normalize(manufacturer)
        let normalizedModel = normalize(model)
        return (normalizedManufacturer == "zigbee2mqtt" && normalizedModel == "bridge")
            || (normalizedManufacturer == "signify netherlands b v" && normalizedModel == "hue bridge")
    }

    private static func normalize(_ value: String?) -> String {
        (value ?? "")
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

/// HomeKit Bridge alarm export is an explicit entity allowlist. The resolver
/// accepts only primary alarm/contact classes and groups equivalent contact
/// classes by stable HA device identity so one physical sensor cannot be
/// exported twice under `door` and `opening` aliases.
struct HomeAssistantAlertEntityDescriptor: Equatable {
    let entityID: String
    let deviceID: String?
    let deviceClass: String?
    let disabled: Bool
    let diagnostic: Bool
}

struct HomeKitBridgeEntitySelection: Equatable {
    let mode: String
    let includeExcludeMode: String
    let domains: [String]
    let entities: [String]
}

struct HomeKitAlertSelectionPlan: Equatable {
    let previous: HomeKitBridgeEntitySelection
    let alertEntityIDs: [String]
    let targetEntityIDs: [String]

    var addedCount: Int {
        Set(targetEntityIDs).subtracting(previous.entities).count
    }
}

struct HomeKitAlertConfigurationReport: Equatable {
    let alertEntityCount: Int
    let addedEntityCount: Int
    let totalExportedEntityCount: Int

    var changed: Bool { addedEntityCount > 0 }
}

enum HomeKitAlertSetupState: Equatable {
    case idle
    case configuring
    case ready(HomeKitAlertConfigurationReport)
    case failed(String)
}

enum HomeKitAlertSelectionError: Error, Equatable {
    case unsupportedBridgeMode
    case broadDomainSelection
    case noAlertEntities
    case invalidEntityID(String)
    case duplicateEntityID(String)
    case ambiguousPhysicalSensor([String])
}

enum HomeKitAlertSelectionPlanner {
    private enum Family: String {
        case contact
        case leak
        case smoke
        case gas
        case carbonMonoxide
    }

    static func makePlan(
        current: HomeKitBridgeEntitySelection,
        descriptors: [HomeAssistantAlertEntityDescriptor]
    ) -> Result<HomeKitAlertSelectionPlan, HomeKitAlertSelectionError> {
        guard current.mode == "bridge", current.includeExcludeMode == "include" else {
            return .failure(.unsupportedBridgeMode)
        }

        var currentEntities = Set<String>()
        for entityID in current.entities {
            guard isValidEntityID(entityID) else { return .failure(.invalidEntityID(entityID)) }
            guard currentEntities.insert(entityID).inserted else {
                return .failure(.duplicateEntityID(entityID))
            }
        }
        let explicitDomains = Set(currentEntities.compactMap(domain))
        guard Set(current.domains) == explicitDomains else {
            // A domain without an explicit entity from that domain means the
            // HA options form currently exports the whole domain. Replacing it
            // automatically could silently remove unrelated accessories.
            return .failure(.broadDomainSelection)
        }

        var groups: [String: [String]] = [:]
        var seen = Set<String>()
        for descriptor in descriptors where !descriptor.disabled && !descriptor.diagnostic {
            guard isValidEntityID(descriptor.entityID) else {
                return .failure(.invalidEntityID(descriptor.entityID))
            }
            guard seen.insert(descriptor.entityID).inserted else {
                return .failure(.duplicateEntityID(descriptor.entityID))
            }
            guard let family = family(for: descriptor) else { continue }
            let identity = descriptor.deviceID.map { "device:\($0)" }
                ?? "entity:\(descriptor.entityID)"
            groups["\(identity)|\(family.rawValue)", default: []].append(descriptor.entityID)
        }

        if let ambiguous = groups.values
            .map({ $0.sorted() })
            .filter({ $0.count > 1 })
            .sorted(by: { $0.joined(separator: "\u{0}") < $1.joined(separator: "\u{0}") })
            .first {
            return .failure(.ambiguousPhysicalSensor(ambiguous))
        }

        let alerts = groups.values.compactMap(\.first).sorted()
        guard !alerts.isEmpty else { return .failure(.noAlertEntities) }
        let target = currentEntities.union(alerts).sorted()
        return .success(HomeKitAlertSelectionPlan(
            previous: HomeKitBridgeEntitySelection(
                mode: current.mode,
                includeExcludeMode: current.includeExcludeMode,
                domains: explicitDomains.sorted(),
                entities: currentEntities.sorted()
            ),
            alertEntityIDs: alerts,
            targetEntityIDs: target
        ))
    }

    static func domains(for entityIDs: [String]) -> [String] {
        Set(entityIDs.compactMap(domain)).sorted()
    }

    private static func family(for descriptor: HomeAssistantAlertEntityDescriptor) -> Family? {
        guard let entityDomain = domain(descriptor.entityID),
              let deviceClass = descriptor.deviceClass?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased() else { return nil }
        if entityDomain == "binary_sensor" {
            switch deviceClass {
            case "door", "opening", "window", "garage_door": return .contact
            case "moisture": return .leak
            case "smoke": return .smoke
            case "gas": return .gas
            default: return nil
            }
        }
        if entityDomain == "sensor", deviceClass == "carbon_monoxide" {
            return .carbonMonoxide
        }
        return nil
    }

    private static func domain(_ entityID: String) -> String? {
        entityID.split(separator: ".", maxSplits: 1).first.map(String.init)
    }

    private static func isValidEntityID(_ entityID: String) -> Bool {
        entityID.range(
            of: "^[a-z_]{1,64}\\.[a-z0-9_]{1,255}$",
            options: .regularExpression
        ) != nil
    }
}

/// Bridges are transport infrastructure, not household controls. Filtering is
/// based on HomeKit's category identity before any card is built; bridged
/// lights and sensors retain their own categories and remain visible.
enum AppleHomeAccessoryVisibility {
    static func isInfrastructure(
        isBridgeCategory: Bool,
        name: String,
        bridgeName: String?,
        manufacturer: String?,
        model: String?
    ) -> Bool {
        if isBridgeCategory { return true }
        let identity = [name, bridgeName, manufacturer, model]
            .compactMap { $0 }
            .joined(separator: " ")
            .lowercased()
        return identity.contains("iphone") || identity.contains("kiosk mode")
    }
}

/// Identifies the bridge transport from bridge metadata only. Accessory names
/// are user-editable and must never be used to claim provider topology.
enum AppleHomeBridgeProvider {
    static func isPhilipsHue(
        bridgeName: String?,
        bridgeManufacturer: String?,
        bridgeModel: String?
    ) -> Bool {
        let name = normalize(bridgeName)
        let manufacturer = normalize(bridgeManufacturer)
        let model = normalize(bridgeModel)
        return name.contains("philips hue")
            || (manufacturer.contains("signify") && model.contains("hue bridge"))
            || (manufacturer.contains("philips") && model.contains("hue bridge"))
    }

    private static func normalize(_ value: String?) -> String {
        (value ?? "")
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

/// Scene capture follows the same per-device source authority as live light
/// controls. A Home Assistant-exported HomeKit proxy is a fallback only when
/// that logical device has neither a direct Apple light nor an HA device.
struct SceneLightCandidate: Equatable {
    let id: String
    let isHomeAssistantProxy: Bool
    let isReachable: Bool
    let isLighting: Bool
}

struct SceneLightDeviceCandidates: Equatable {
    let hasHomeAssistantDevice: Bool
    let accessories: [SceneLightCandidate]
}

enum SceneLightTargetAuthority {
    static func accessoryIDs(in devices: [SceneLightDeviceCandidates]) -> Set<String> {
        Set(devices.flatMap { device -> [String] in
            let direct = device.accessories.filter {
                !$0.isHomeAssistantProxy && $0.isReachable && $0.isLighting
            }
            if !direct.isEmpty { return direct.map(\.id) }
            guard !device.hasHomeAssistantDevice else { return [] }
            return device.accessories.filter {
                $0.isHomeAssistantProxy && $0.isReachable && $0.isLighting
            }.map(\.id)
        })
    }
}

/// A stale scene sheet may only proceed when every originally selected stable
/// accessory ID still resolves. Saving a convenient subset would silently
/// create a different scene from the one the user requested.
enum SceneTargetRevalidation {
    static func accepts(requestedIDs: Set<String>, resolvedIDs: Set<String>) -> Bool {
        !requestedIDs.isEmpty && resolvedIDs == requestedIDs
    }
}

/// Concurrent duplicate creation is scoped by the exact logical request.
/// Target IDs are sorted and the name is case/diacritic/width insensitive with
/// whitespace collapsed, while HomeKit still receives the user's clean name.
struct SceneCreationKey: Hashable {
    let homeID: String
    let normalizedSceneName: String
    let targetAccessoryIDs: [String]

    init?(homeID: String, sceneName: String, targetAccessoryIDs: Set<String>) {
        let cleanName = Self.cleanName(sceneName)
        let cleanHomeID = homeID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHomeID.isEmpty, !cleanName.isEmpty, !targetAccessoryIDs.isEmpty else { return nil }
        self.homeID = cleanHomeID
        self.normalizedSceneName = cleanName
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            .lowercased()
        self.targetAccessoryIDs = targetAccessoryIDs.sorted()
    }

    static func cleanName(_ name: String) -> String {
        name
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    func targets(homeID: String, accessoryIDs: Set<String>) -> Bool {
        self.homeID == homeID && targetAccessoryIDs == accessoryIDs.sorted()
    }
}

struct SceneCreationGate: Equatable {
    private(set) var pending: Set<SceneCreationKey> = []

    mutating func begin(_ key: SceneCreationKey) -> Bool {
        guard !pending.contains(key) else { return false }
        pending.insert(key)
        return true
    }

    mutating func end(_ key: SceneCreationKey) {
        pending.remove(key)
    }

    func isPending(homeID: String, targetAccessoryIDs: Set<String>) -> Bool {
        pending.contains { $0.targets(homeID: homeID, accessoryIDs: targetAccessoryIDs) }
    }
}

enum DashboardRootPresentation: Equatable {
    case loading
    case dashboard
    case permissionDenied
    case empty

    static func resolve(
        appleInventoryReady: Bool,
        appleAuthorizationDetermined: Bool,
        appleAuthorized: Bool,
        appleConnectionEnabled: Bool = true,
        homeAssistantInitialLoadSettled: Bool,
        visibleAppleDeviceCount: Int,
        visibleHomeAssistantDeviceCount: Int
    ) -> Self {
        if visibleAppleDeviceCount > 0 || visibleHomeAssistantDeviceCount > 0 { return .dashboard }
        guard homeAssistantInitialLoadSettled else { return .loading }
        // Skipping Apple Home is an explicit setup choice, not a permission
        // failure. An empty dashboard must remain usable so the user can open
        // Settings and connect it later.
        guard appleConnectionEnabled else { return .empty }
        guard appleAuthorizationDetermined else { return .loading }
        guard appleAuthorized else { return .permissionDenied }
        guard appleInventoryReady else { return .loading }
        return .empty
    }
}

enum AppleHomeSetupPreference: String, Equatable {
    case undecided
    case enabled
    case skipped
}

/// A provider is only `connected` after the current app session has verified
/// it. Persisted credentials without a successful read are intentionally a
/// separate state so Settings never promises a working integration from stale
/// configuration alone.
enum IntegrationConnectionStatus: Equatable {
    case notConnected
    case connecting
    case connected
    case configuredUnavailable
    case permissionDenied
}

/// Transport-specific Hue errors are projected into this small domain phase
/// before Settings resolves user-visible connection status. Keeping the pure
/// logic target independent from `HueBridge.swift` preserves its standalone
/// regression suite.
enum HueIntegrationConnectionPhase: Equatable {
    case notConnected
    case connecting
    case ready
    case stale
    case failed
}

enum IntegrationConnectionStatusResolver {
    static func appleHome(
        connectionEnabled: Bool,
        authorizationDetermined: Bool,
        authorized: Bool
    ) -> IntegrationConnectionStatus {
        if authorized { return .connected }
        if authorizationDetermined { return .permissionDenied }
        if connectionEnabled { return .connecting }
        return .notConnected
    }

    static func homeAssistant(
        hasConfiguration: Bool,
        verified: Bool,
        configurationInProgress: Bool
    ) -> IntegrationConnectionStatus {
        if verified { return .connected }
        if configurationInProgress { return .connecting }
        if hasConfiguration { return .configuredUnavailable }
        return .notConnected
    }

    static func philipsHue(
        phase: HueIntegrationConnectionPhase,
        hasStoredConfiguration: Bool
    ) -> IntegrationConnectionStatus {
        switch phase {
        case .ready:
            return .connected
        case .connecting:
            return .connecting
        case .stale:
            return .configuredUnavailable
        case .failed, .notConnected:
            return hasStoredConfiguration ? .configuredUnavailable : .notConnected
        }
    }
}

enum IntegrationSetupSummaryStatus: Equatable {
    case connected
    case saved
    case failed
    case pending
    case skipped
}

enum IntegrationSetupSummaryResolver {
    static func resolve(
        connectionStatus: IntegrationConnectionStatus,
        attemptFailed: Bool = false
    ) -> IntegrationSetupSummaryStatus {
        switch connectionStatus {
        case .connected: return .connected
        case .configuredUnavailable: return .saved
        case .permissionDenied: return .failed
        case .connecting: return .pending
        case .notConnected: return attemptFailed ? .failed : .skipped
        }
    }
}

struct OnboardingLegacyEvidence: Equatable {
    let hasHomeframePreferences: Bool
    let hasHomeAssistantConfiguration: Bool
    let hasPhilipsHueConfiguration: Bool

    var exists: Bool {
        hasHomeframePreferences || hasHomeAssistantConfiguration || hasPhilipsHueConfiguration
    }
}

enum OnboardingLaunchDecision: Equatable {
    case present
    case continueNormally
    case migrateLegacyInstall
}

/// Versioned first-launch policy. The installation marker is written before
/// the first setup screen is shown, so quitting halfway resumes setup rather
/// than misclassifying the partial install as a legacy user on the next run.
enum OnboardingPolicy {
    static let currentVersion = 1

    static func launchDecision(
        completedVersion: Int,
        hasInstallationMarker: Bool,
        legacyEvidence: OnboardingLegacyEvidence
    ) -> OnboardingLaunchDecision {
        if completedVersion >= currentVersion { return .continueNormally }
        if hasInstallationMarker { return .present }
        return legacyEvidence.exists ? .migrateLegacyInstall : .present
    }

    /// A fresh or interrupted setup must not start unconfigured providers in
    /// the background. Doing so turns the untouched Hue step into a false
    /// "Connection failed" state before the user has attempted pairing.
    static func startsExternalIntegrations(for decision: OnboardingLaunchDecision) -> Bool {
        decision != .present
    }
}

struct IntegrationHomeCandidate: Equatable {
    let id: String
    let hasBridgeEvidence: Bool
}

/// HA and Hue are one local integration namespace. They may be merged into an
/// Apple Home only when that home is unambiguous. If more than one Apple Home
/// contains bridge evidence, keeping HA separate is safer than guessing and
/// exposing controls for the wrong physical home.
enum IntegrationHomeResolver {
    static func resolve(
        _ candidates: [IntegrationHomeCandidate],
        persistedID: String?
    ) -> String? {
        let evidenced = candidates.filter(\.hasBridgeEvidence)
        if evidenced.count == 1 { return evidenced[0].id }
        if evidenced.count > 1 {
            return evidenced.contains(where: { $0.id == persistedID }) ? persistedID : nil
        }
        if candidates.contains(where: { $0.id == persistedID }) { return persistedID }
        return candidates.count == 1 ? candidates[0].id : nil
    }
}

/// Some platform-owned accessories, notably HomePod, are not exposed through
/// `HMHome.accessories` on Mac Catalyst even though they are native Apple Home
/// devices. Classify those by product identity instead of a household-specific
/// registry ID so a clean installation preserves the correct provenance.
enum SourceProvenanceClassifier {
    static func isNativeAppleHomeDevice(
        name: String,
        manufacturer: String?,
        model: String?
    ) -> Bool {
        let productIdentity = [name, model]
            .compactMap { $0 }
            .joined(separator: " ")
        let maker = manufacturer ?? ""
        return normalized(productIdentity).contains("homepod")
            && normalized(maker).split(whereSeparator: { !$0.isLetter }).contains("apple")
    }

    /// Source badges describe where an accessory is installed, not whether a
    /// provider's latest dashboard snapshot is currently available. A HomeKit
    /// accessory exported by Home Assistant Bridge therefore retains its HA
    /// provenance even while the direct HA inventory is loading or retrying.
    /// Native Apple products such as HomePod remain Apple-only when a separate
    /// HA integration happens to discover them.
    static func hasHomeAssistantProvenance(
        hasLinkedDevice: Bool,
        hasHomeAssistantProxyAccessory: Bool,
        isNativeAppleHomeDevice: Bool
    ) -> Bool {
        guard !isNativeAppleHomeDevice else { return false }
        return hasLinkedDevice || hasHomeAssistantProxyAccessory
    }

    private static func normalized(_ value: String) -> String {
        value.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        ).lowercased()
    }
}

/// Exceptional device links are user-owned local topology, not source code.
/// Values come from UserDefaults and are validated before they can influence
/// the shared identity resolver. Empty defaults preserve the fail-closed
/// automatic matcher on a clean installation.
enum TopologyOverrideStore {
    static let homeAssistantLinksKey = "homeframe.appleHomeAssistantDeviceLinks"
    static let scopedRecordKey = "homeframe.verifiedPhysicalDeviceTopology.v1"
    static let presentationRecordsKey = "homeframe.physicalPresentationTopology.v1"

    struct Scope: Equatable {
        let configurationGeneration: String
        let appleHomeID: String

        fileprivate var isValid: Bool {
            Self.isStableScopeComponent(configurationGeneration)
                && Self.isStableScopeComponent(appleHomeID)
        }

        private static func isStableScopeComponent(_ value: String) -> Bool {
            !value.isEmpty && value.utf8.count <= 128
        }
    }

    static func homeAssistantDeviceLinks(
        defaults: UserDefaults = .standard
    ) -> [String: String] {
        validatedLinks(defaults.dictionary(forKey: homeAssistantLinksKey) ?? [:])
    }

    /// Verified topology is valid only for the exact Apple Home and Home
    /// Assistant configuration that produced it. This prevents a reconnect,
    /// account change, or different HA server from inheriting stale physical
    /// device identity. The legacy unscoped dictionary is accepted only until
    /// the first verified scoped record is copied and read back successfully.
    static func homeAssistantDeviceLinks(
        scope: Scope,
        defaults: UserDefaults = .standard
    ) -> [String: String] {
        guard scope.isValid else { return [:] }
        if let record = defaults.dictionary(forKey: scopedRecordKey) {
            guard record["version"] as? Int == 1,
                  record["configuration_generation"] as? String == scope.configurationGeneration,
                  record["apple_home_id"] as? String == scope.appleHomeID,
                  let rawLinks = record["links"] as? [String: Any] else { return [:] }
            return validatedLinks(rawLinks)
        }
        return homeAssistantDeviceLinks(defaults: defaults)
    }

    /// Physical presentation identity is scoped to Apple Home, not to the
    /// current HA session. It is deliberately separate from verified provider
    /// authority: a temporary HA outage must not split one physical accessory
    /// into service-fragment cards, while these values must never authorize a
    /// mutation or manufacture a live provider badge.
    static func physicalPresentationGroupIDs(
        appleHomeID: String,
        defaults: UserDefaults = .standard
    ) -> [String: String] {
        guard isStableScopeComponent(appleHomeID) else { return [:] }
        if let records = defaults.dictionary(forKey: presentationRecordsKey),
           let record = records[appleHomeID] as? [String: Any] {
            guard record["version"] as? Int == 1,
                  record["apple_home_id"] as? String == appleHomeID,
                  let rawGroups = record["groups"] as? [String: Any] else { return [:] }
            return validatedLinks(rawGroups)
        }

        // One-time compatibility source. Accessory UUIDs are globally stable,
        // so entries from another Home cannot match its inventory. The first
        // successful write below copies these groups into the Apple-Home-
        // scoped record before the legacy mapping can be retired.
        return homeAssistantDeviceLinks(defaults: defaults)
    }

    static func validatedLinks(_ raw: [String: Any]) -> [String: String] {
        var validated: [String: String] = [:]
        var conflictedAppleIDs: Set<String> = []
        for (appleID, value) in raw {
            guard let appleUUID = UUID(uuidString: appleID),
                  let homeAssistantID = value as? String,
                  isStableHomeAssistantID(homeAssistantID) else { continue }
            let canonicalAppleID = appleUUID.uuidString
            guard !conflictedAppleIDs.contains(canonicalAppleID) else { continue }
            guard validated[canonicalAppleID] == nil else {
                validated.removeValue(forKey: canonicalAppleID)
                conflictedAppleIDs.insert(canonicalAppleID)
                continue
            }
            validated[canonicalAppleID] = homeAssistantID
        }
        return validated
    }

    /// Fresh, uniquely verified discovery may replace a stale persisted link.
    /// Missing discovery never deletes the last verified topology: that local
    /// evidence is what keeps provider service fragments grouped offline.
    static func mergingVerifiedLinks(
        existing: [String: String],
        verified: [String: String]
    ) -> [String: String] {
        var merged = validatedLinks(existing.reduce(into: [String: Any]()) { result, pair in
            result[pair.key] = pair.value
        })
        let validVerified = validatedLinks(verified.reduce(into: [String: Any]()) { result, pair in
            result[pair.key] = pair.value
        })

        // When one fragment from a previously verified physical device gets a
        // replacement HA registry ID, migrate every sibling fragment with it.
        // Conflicting replacements deliberately fail closed and update only
        // the individually verified fragments.
        var replacementsByOldID: [String: Set<String>] = [:]
        for (appleID, newID) in validVerified {
            guard let oldID = merged[appleID], oldID != newID else { continue }
            replacementsByOldID[oldID, default: []].insert(newID)
        }
        for (oldID, replacements) in replacementsByOldID where replacements.count == 1 {
            guard let replacement = replacements.first else { continue }
            for (appleID, linkedID) in merged where linkedID == oldID {
                merged[appleID] = replacement
            }
        }
        for (appleID, homeAssistantID) in validVerified {
            merged[appleID] = homeAssistantID
        }
        return merged
    }

    @discardableResult
    static func persistVerifiedLinks(
        _ verified: [String: String],
        defaults: UserDefaults = .standard
    ) -> [String: String] {
        let existing = homeAssistantDeviceLinks(defaults: defaults)
        let merged = mergingVerifiedLinks(existing: existing, verified: verified)
        if merged != existing {
            defaults.set(merged, forKey: homeAssistantLinksKey)
        }
        return merged
    }

    /// Copy, read back, then remove the legacy record. A failed UserDefaults
    /// write keeps the prior recoverable topology rather than claiming that a
    /// migration succeeded.
    @discardableResult
    static func persistVerifiedLinks(
        _ verified: [String: String],
        scope: Scope,
        defaults: UserDefaults = .standard
    ) -> [String: String] {
        guard scope.isValid else { return [:] }
        let existing = homeAssistantDeviceLinks(scope: scope, defaults: defaults)
        let merged = mergingVerifiedLinks(existing: existing, verified: verified)
        let record: [String: Any] = [
            "version": 1,
            "configuration_generation": scope.configurationGeneration,
            "apple_home_id": scope.appleHomeID,
            "links": merged,
        ]
        let previousRecord = defaults.object(forKey: scopedRecordKey)
        defaults.set(record, forKey: scopedRecordKey)
        guard homeAssistantDeviceLinks(scope: scope, defaults: defaults) == merged else {
            if let previousRecord {
                defaults.set(previousRecord, forKey: scopedRecordKey)
            } else {
                defaults.removeObject(forKey: scopedRecordKey)
            }
            return existing
        }
        defaults.removeObject(forKey: homeAssistantLinksKey)
        return merged
    }

    /// Copy/verify/switch persistence for presentation-only physical groups.
    /// The same merge rule as verified links preserves sibling fragments when
    /// a provider replaces its registry ID, but the stored result is consumed
    /// only by the UI canonicalizer.
    @discardableResult
    static func persistPhysicalPresentationGroups(
        _ verified: [String: String],
        appleHomeID: String,
        defaults: UserDefaults = .standard
    ) -> [String: String] {
        guard isStableScopeComponent(appleHomeID) else { return [:] }
        let existing = physicalPresentationGroupIDs(
            appleHomeID: appleHomeID,
            defaults: defaults
        )
        let merged = mergingVerifiedLinks(existing: existing, verified: verified)
        let previousRecords = defaults.object(forKey: presentationRecordsKey)
        var records = defaults.dictionary(forKey: presentationRecordsKey) ?? [:]
        records[appleHomeID] = [
            "version": 1,
            "apple_home_id": appleHomeID,
            "groups": merged,
        ]
        defaults.set(records, forKey: presentationRecordsKey)
        guard physicalPresentationGroupIDs(
            appleHomeID: appleHomeID,
            defaults: defaults
        ) == merged else {
            if let previousRecords {
                defaults.set(previousRecords, forKey: presentationRecordsKey)
            } else {
                defaults.removeObject(forKey: presentationRecordsKey)
            }
            return existing
        }
        return merged
    }

    private static func isStableHomeAssistantID(_ value: String) -> Bool {
        guard (1...128).contains(value.count) else { return false }
        return value.utf8.allSatisfy { byte in
            (48...57).contains(byte)
                || (65...90).contains(byte)
                || (97...122).contains(byte)
                || byte == 45
                || byte == 95
        }
    }

    private static func isStableScopeComponent(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 128
    }
}

/// A persisted HA identity is presentation-only while the live HA device is
/// absent. It may group known HomeKit proxy fragments, but must never make a
/// direct Apple accessory look HA-owned or authorize control.
enum ProxyPresentationGroupResolver {
    static func resolve(
        isHomeAssistantProxy: Bool,
        liveHomeAssistantDeviceID: String?,
        persistedPhysicalGroupID: String?
    ) -> String? {
        if let liveHomeAssistantDeviceID { return liveHomeAssistantDeviceID }
        guard isHomeAssistantProxy else { return nil }
        return persistedPhysicalGroupID
    }
}

/// A details sheet follows the physical-device identity across a fresh
/// topology projection. Two absent HA identifiers are not a match; otherwise
/// every Apple-only card would become a candidate after regrouping.
enum PhysicalDeviceSelectionResolver {
    static func matches(
        selectedAppleIDs: Set<String>,
        selectedHomeAssistantID: String?,
        currentAppleIDs: Set<String>,
        currentHomeAssistantID: String?
    ) -> Bool {
        let matchesApple = !selectedAppleIDs.isDisjoint(with: currentAppleIDs)
        let matchesHomeAssistant = selectedHomeAssistantID.map {
            $0 == currentHomeAssistantID
        } ?? false
        return matchesApple || matchesHomeAssistant
    }
}

/// The same card can have a direct HomeKit accessory, an HA entity, and a
/// HomeKit proxy exported by HA. The order is a domain rule, not a view detail.
enum DeviceControlAuthority: Equatable {
    case appleAccessory(id: String)
    case homeAssistant(entityID: String, available: Bool)
    case unavailable

    static func resolve(
        independentAppleAccessoryIDs: [String],
        reachableIndependentAppleAccessoryIDs: Set<String>,
        homeAssistantEntityID: String?,
        homeAssistantAvailable: Bool?,
        homeAssistantHealthRequired: Bool,
        fallbackProxyAccessoryIDs: [String],
        reachableProxyAccessoryIDs: Set<String>
    ) -> Self {
        if let id = independentAppleAccessoryIDs.first(where: reachableIndependentAppleAccessoryIDs.contains) {
            return .appleAccessory(id: id)
        }
        if let entityID = homeAssistantEntityID {
            return .homeAssistant(entityID: entityID, available: homeAssistantAvailable == true)
        }
        if homeAssistantHealthRequired { return .unavailable }
        if let id = fallbackProxyAccessoryIDs.first(where: reachableProxyAccessoryIDs.contains) {
            return .appleAccessory(id: id)
        }
        return .unavailable
    }
}

/// Some HA-exported HomeKit accessories expose richer characteristics than
/// the native HA card UI. HA remains the exact entity health authority; the
/// HomeKit proxy is only the transport after that health check succeeds.
enum SecondaryAppleTransportAuthority {
    static func resolve(
        reachableIndependentIDs: [String],
        hasHomeAssistantDevice: Bool,
        homeAssistantHealthRequired: Bool,
        homeAssistantControlAvailable: Bool?,
        reachableProxyIDs: [String]
    ) -> String? {
        if let direct = reachableIndependentIDs.first { return direct }
        if (hasHomeAssistantDevice || homeAssistantHealthRequired), homeAssistantControlAvailable != true { return nil }
        return reachableProxyIDs.first
    }
}

/// Presentation and mutation authority have different lifetimes. A normal HA
/// event can temporarily suspend writes while a confirming snapshot is read,
/// but it must not remove already-confirmed cover position or light metadata
/// from the dashboard. The selected transport therefore follows presentation
/// health, while `mutationAllowed` follows the stricter event-stream health.
struct SecondaryAppleTransportProjection: Equatable {
    let accessoryID: String
    let mutationAllowed: Bool

    static func resolve(
        reachableIndependentIDs: [String],
        hasHomeAssistantDevice: Bool,
        homeAssistantHealthRequired: Bool,
        homeAssistantPresentationAvailable: Bool?,
        homeAssistantMutationAvailable: Bool?,
        reachableProxyIDs: [String]
    ) -> Self? {
        guard let presentationID = SecondaryAppleTransportAuthority.resolve(
            reachableIndependentIDs: reachableIndependentIDs,
            hasHomeAssistantDevice: hasHomeAssistantDevice,
            homeAssistantHealthRequired: homeAssistantHealthRequired,
            homeAssistantControlAvailable: homeAssistantPresentationAvailable,
            reachableProxyIDs: reachableProxyIDs
        ) else { return nil }

        let mutationID = SecondaryAppleTransportAuthority.resolve(
            reachableIndependentIDs: reachableIndependentIDs,
            hasHomeAssistantDevice: hasHomeAssistantDevice,
            homeAssistantHealthRequired: homeAssistantHealthRequired,
            homeAssistantControlAvailable: homeAssistantMutationAvailable,
            reachableProxyIDs: reachableProxyIDs
        )
        return Self(
            accessoryID: presentationID,
            mutationAllowed: mutationID == presentationID
        )
    }
}

/// A device-level control cannot silently choose one channel from a
/// multi-channel relay, light or cover. Callers that do not present explicit
/// per-channel labels may act only when the compatible target is unique.
enum UnambiguousControlResolver {
    static func resolve<T>(_ controls: [T]) -> T? {
        controls.count == 1 ? controls[0] : nil
    }
}

enum HomeAssistantRoomPlacement {
    static func isUnassigned(areaID: String?, resolvedAreaIDs: Set<String>) -> Bool {
        guard let areaID else { return true }
        return !resolvedAreaIDs.contains(areaID)
    }
}

enum DeviceSelectionPersistence {
    static func remainsAvailable(
        selectedAppleIDs: Set<String>,
        selectedHomeAssistantID: String?,
        currentAppleIDs: Set<String>,
        currentHomeAssistantIDs: Set<String>
    ) -> Bool {
        !selectedAppleIDs.isDisjoint(with: currentAppleIDs)
            || selectedHomeAssistantID.map(currentHomeAssistantIDs.contains) == true
    }
}

/// Separates event-stream health from the decision to perform an expensive
/// dashboard read. A long-poll timeout carries authoritative health even when
/// it does not carry a state-change event.
struct HomeAssistantEventDecision: Equatable {
    let isStale: Bool
    let shouldRefreshDashboard: Bool
}

/// Home Assistant is a push event source. Silence is a valid healthy state,
/// so application code must never impose an event deadline. URLSession still
/// completes the receive with an error after a real transport failure, and
/// explicit cancellation wakes it during credential changes.
enum HomeAssistantEventReceivePolicy {
    static let applicationTimeout: TimeInterval? = nil
}

enum HomeAssistantEventPolicy {
    static func decide(
        connected: Bool?,
        stale: Bool?,
        timedOut: Bool,
        didRestart: Bool
    ) -> HomeAssistantEventDecision {
        HomeAssistantEventDecision(
            isStale: stale == true || connected == false,
            shouldRefreshDashboard: didRestart || !timedOut
        )
    }
}

enum HomeAssistantSnapshotAuthority {
    static func accepts(responseStreamID: String?, currentStreamID: String?) -> Bool {
        guard let currentStreamID else { return true }
        return responseStreamID == currentStreamID
    }

    static func invalidatesCurrentSnapshot(
        decision: HomeAssistantEventDecision,
        didRestart: Bool
    ) -> Bool {
        didRestart || decision.isStale || decision.shouldRefreshDashboard
    }

    /// An ordinary state-change event makes cached controls read-only until
    /// the matching REST refresh finishes, but it is proof that the provider
    /// is alive, not that every HA device went offline. Presentation is
    /// invalidated only when the stream itself is stale or has restarted.
    static func invalidatesPresentation(
        decision: HomeAssistantEventDecision,
        didRestart: Bool
    ) -> Bool {
        didRestart || decision.isStale
    }

    /// A REST snapshot is usable for display as soon as its stream generation
    /// matches, but it may authorize mutations only after the durable event
    /// stream has reported healthy for that same generation. This prevents a
    /// successful poll from turning stale cached controls back on while the
    /// event stream is disconnected.
    static func isFreshForMutation(
        streamAccepted: Bool,
        eventHealthKnown: Bool,
        eventStreamStale: Bool
    ) -> Bool {
        streamAccepted && eventHealthKnown && !eventStreamStale
    }
}

/// Presentation health and mutation authority intentionally have separate
/// lifetimes. Conflating them makes every HA event flash all sensor cards
/// offline while the event-triggered REST refresh is in flight.
struct HomeAssistantSnapshotFreshness: Equatable {
    let presentation: Bool
    let mutation: Bool

    static let unavailable = Self(presentation: false, mutation: false)

    static func acceptedSnapshot(
        streamAccepted: Bool,
        eventHealthKnown: Bool,
        eventStreamStale: Bool
    ) -> Self {
        Self(
            presentation: streamAccepted,
            mutation: HomeAssistantSnapshotAuthority.isFreshForMutation(
                streamAccepted: streamAccepted,
                eventHealthKnown: eventHealthKnown,
                eventStreamStale: eventStreamStale
            )
        )
    }

    func applying(
        event decision: HomeAssistantEventDecision,
        didRestart: Bool
    ) -> Self {
        Self(
            presentation: presentation && !HomeAssistantSnapshotAuthority.invalidatesPresentation(
                decision: decision,
                didRestart: didRestart
            ),
            mutation: mutation && !HomeAssistantSnapshotAuthority.invalidatesCurrentSnapshot(
                decision: decision,
                didRestart: didRestart
            )
        )
    }
}

enum HomeAssistantMutationAuthority {
    static func permits(
        snapshotFresh: Bool,
        deviceAvailable: Bool,
        controlAvailable: Bool
    ) -> Bool {
        snapshotFresh && deviceAvailable && controlAvailable
    }
}

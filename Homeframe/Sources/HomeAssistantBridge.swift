import Foundation
import OSLog

struct HomeAssistantPresence: Codable {
    let areas: [HomeAssistantArea]
    let devices: [HomeAssistantDevice]
}

struct HomeAssistantArea: Codable, Identifiable, Equatable {
    let id: String
    let name: String
}

struct HomeAssistantDashboard: Codable {
    let streamID: String?
    let configurationGeneration: String?
    let presence: HomeAssistantPresence

    init(streamID: String? = nil, configurationGeneration: String? = nil, presence: HomeAssistantPresence) {
        self.streamID = streamID
        self.configurationGeneration = configurationGeneration
        self.presence = presence
    }

    enum CodingKeys: String, CodingKey {
        case streamID = "stream_id"
        case configurationGeneration = "configuration_generation"
        case presence
    }
}

struct HomeAssistantControlState: Codable, Equatable {
    let entityID: String
    let domain: String
    let state: String
    let available: Bool
    let configurationGeneration: String
    let brightness: Double?
    let position: Double?
    let percentage: Double?
    let presetMode: String?

    enum CodingKeys: String, CodingKey {
        case entityID = "entity_id"
        case domain, state, available, position, percentage
        case presetMode = "preset_mode"
        case configurationGeneration = "configuration_generation"
        case brightness = "brightness_pct"
    }
}

struct HomeAssistantReading: Codable, Hashable {
    let kind: String
    let value: String
    let unit: String
}

struct HomeAssistantControl: Codable, Hashable, Identifiable {
    let entityID: String
    let domain: String
    let state: String
    let brightness: Double?
    let position: Double?
    let percentage: Double?
    let percentageStep: Double?
    let presetMode: String?
    let presetModes: [String]?

    init(
        entityID: String,
        domain: String,
        state: String,
        brightness: Double?,
        position: Double? = nil,
        percentage: Double? = nil,
        percentageStep: Double? = nil,
        presetMode: String? = nil,
        presetModes: [String]? = nil
    ) {
        self.entityID = entityID
        self.domain = domain
        self.state = state
        self.brightness = brightness
        self.position = position
        self.percentage = percentage
        self.percentageStep = percentageStep
        self.presetMode = presetMode
        self.presetModes = presetModes
    }

    var id: String { entityID }
    var available: Bool { !["unavailable", "unknown"].contains(state.lowercased()) }

    enum CodingKeys: String, CodingKey {
        case domain, state, brightness, position, percentage
        case percentageStep = "percentage_step"
        case presetMode = "preset_mode"
        case presetModes = "preset_modes"
        case entityID = "entity_id"
    }
}

/// Fan mutations are provider-neutral value plans. The UI never invents a
/// preset and the transport never sends an unbounded percentage received from
/// a stale or malformed provider snapshot.
struct HomeAssistantFanCommandPlan: Equatable {
    let service: String
    let percentage: Int?
    let presetMode: String?

    static func percentage(_ value: Double) -> Self? {
        guard value.isFinite else { return nil }
        let bounded = Int(min(max(value.rounded(), 0), 100))
        return Self(service: "set_percentage", percentage: bounded, presetMode: nil)
    }

    static func preset(_ value: String, allowed: [String]) -> Self? {
        guard let exact = allowed.first(where: {
            $0.localizedCaseInsensitiveCompare(value) == .orderedSame
        }) else { return nil }
        return Self(service: "set_preset_mode", percentage: nil, presetMode: exact)
    }
}

struct HomeAssistantDevice: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let areaID: String?
    let area: String?
    let matchTerms: [String]
    let weakTerms: [String]
    let capabilities: [String]
    let readings: [HomeAssistantReading]
    let details: [DeviceDetail]
    let controls: [HomeAssistantControl]
    let available: Bool
    let manufacturer: String?
    let model: String?
    /// Stable integration namespaces from the HA device registry, for example
    /// `hue`. Optional so older cached/test envelopes remain decodable.
    let providerDomains: [String]?

    enum CodingKeys: String, CodingKey {
        case id, name, area, capabilities, readings, details, controls, available, manufacturer, model
        case areaID = "area_id"
        case matchTerms = "match_terms"
        case weakTerms = "weak_terms"
        case providerDomains = "provider_domains"
    }
}

struct HomeAssistantStateChange: Codable, Equatable {
    let streamID: String?
    let revision: Int
    let timedOut: Bool
    let connected: Bool?
    let stale: Bool?

    enum CodingKeys: String, CodingKey {
        case streamID = "stream_id"
        case revision
        case timedOut = "timed_out"
        case connected, stale
    }
}

struct HomeAssistantServiceMutationResult: Codable, Equatable {
    let outcome: String
    let confirmed: Bool
    let entityID: String
    let requestedService: String
    let effectiveService: String
    let configurationGeneration: String

    enum CodingKeys: String, CodingKey {
        case outcome, confirmed
        case entityID = "entity_id"
        case requestedService = "requested_service"
        case effectiveService = "effective_service"
        case configurationGeneration = "configuration_generation"
    }

    func confirms(entityID: String, service: String, generation: String) -> Bool {
        self.entityID == entityID
            && requestedService == service
            && effectiveService == service
            && configurationGeneration == generation
            && confirmed
            && outcome == "confirmed"
    }
}

enum HomeAssistantHomeKitAlertEntityParser {
    static func parse(
        registryEntities: [[String: Any]],
        states: [[String: Any]]
    ) throws -> [HomeAssistantAlertEntityDescriptor] {
        var stateClassByEntityID: [String: String] = [:]
        for state in states {
            guard let entityID = state["entity_id"] as? String else { continue }
            guard relevantDomain(entityID) else { continue }
            guard validEntityID(entityID), stateClassByEntityID[entityID] == nil else {
                throw NativeIntegrationError.invalidResponse(
                    "Home Assistant returned duplicate or invalid alert entity state data."
                )
            }
            let attributes = state["attributes"] as? [String: Any]
            if let deviceClass = attributes?["device_class"] as? String {
                stateClassByEntityID[entityID] = deviceClass
            } else {
                // Presence in this map is also the proof that the entity still
                // exists even when optional class metadata is malformed.
                stateClassByEntityID[entityID] = ""
            }
        }

        var seen = Set<String>()
        var descriptors: [HomeAssistantAlertEntityDescriptor] = []
        for entity in registryEntities {
            guard let entityID = entity["entity_id"] as? String,
                  relevantDomain(entityID) else { continue }
            guard validEntityID(entityID), seen.insert(entityID).inserted else {
                throw NativeIntegrationError.invalidResponse(
                    "Home Assistant returned duplicate or invalid alert entity registry data."
                )
            }
            guard let stateClass = stateClassByEntityID[entityID] else {
                // A stale registry row must not be exported into HomeKit.
                continue
            }
            let originalClass = entity["original_device_class"] as? String
            let deviceClass = (originalClass?.isEmpty == false ? originalClass : nil)
                ?? (stateClass.isEmpty ? nil : stateClass)
            descriptors.append(HomeAssistantAlertEntityDescriptor(
                entityID: entityID,
                deviceID: entity["device_id"] as? String,
                deviceClass: deviceClass,
                disabled: hasValue(entity["disabled_by"]),
                diagnostic: hasValue(entity["entity_category"])
            ))
        }
        return descriptors.sorted { $0.entityID < $1.entityID }
    }

    private static func relevantDomain(_ entityID: String) -> Bool {
        entityID.hasPrefix("binary_sensor.") || entityID.hasPrefix("sensor.")
    }

    private static func validEntityID(_ entityID: String) -> Bool {
        entityID.range(
            of: "^[a-z_]{1,64}\\.[a-z0-9_]{1,255}$",
            options: .regularExpression
        ) != nil
    }

    private static func hasValue(_ value: Any?) -> Bool {
        value != nil && !(value is NSNull)
    }
}

struct HomeAssistantLightCommandPlan: Equatable {
    let service: String
    let brightness: Int?

    static func brightness(_ value: Double) -> Self {
        let expected = Int(min(max(value.rounded(), 0), 100))
        return expected == 0
            ? Self(service: "turn_off", brightness: nil)
            : Self(service: "turn_on", brightness: expected)
    }
}

enum HomeAssistantCommandExpectation: Equatable {
    case power(Bool)
    case brightness(Int)
    case fanPercentage(Int)
    case fanPreset(String)

    func matches(_ state: HomeAssistantControlState) -> Bool {
        switch self {
        case .power(let isOn):
            return state.state.lowercased() == (isOn ? "on" : "off")
        case .brightness(let expected):
            return state.state.lowercased() == "on"
                && state.brightness.map { abs($0 - Double(expected)) <= 1 } == true
        case .fanPercentage(let expected):
            let expectedState = expected == 0 ? "off" : "on"
            return state.state.lowercased() == expectedState
                && state.percentage.map { abs($0 - Double(expected)) <= 1 } == true
        case .fanPreset(let expected):
            return state.state.lowercased() == "on"
                && state.presetMode?.localizedCaseInsensitiveCompare(expected) == .orderedSame
        }
    }
}

private final class NativeHomeAssistantSocket {
    /// Shared by all native HA sockets. Although command IDs are scoped by the
    /// HA protocol to one connection, process-wide uniqueness also protects us
    /// from connection reuse/proxy behaviour and prevents callers from ever
    /// accidentally starting a second sequence at `1`.
    private static let messageIDs = HomeAssistantMessageIDAllocator()
    private let socket: BlockingWebSocket

    init(configuration: NativeHomeAssistantConfiguration) throws {
        socket = BlockingWebSocket(url: configuration.websocketURL)
        guard try socket.receive()["type"] as? String == "auth_required" else {
            throw NativeIntegrationError.invalidResponse("Home Assistant did not request WebSocket authentication.")
        }
        try socket.send(["type": "auth", "access_token": configuration.token])
        guard try socket.receive()["type"] as? String == "auth_ok" else {
            throw NativeIntegrationError.rejected("Home Assistant rejected the stored access token.")
        }
    }

    func send(_ object: [String: Any]) throws { try socket.send(object) }
    func receive(timeout: TimeInterval = 30) throws -> [String: Any] { try socket.receive(timeout: timeout) }
    func receiveEvent() throws -> [String: Any] {
        try socket.receive(timeout: HomeAssistantEventReceivePolicy.applicationTimeout)
    }
    func cancel() { socket.cancel() }

    @discardableResult
    func sendCommand(type: String, payload: [String: Any] = [:]) throws -> Int {
        let id = Self.messageIDs.take()
        try send(["id": id, "type": type].merging(payload) { _, value in value })
        return id
    }

    func command(type: String, payload: [String: Any]) throws -> Any {
        let id = try sendCommand(type: type, payload: payload)
        while true {
            let response = try receive()
            guard response["type"] as? String == "result", response["id"] as? Int == id else { continue }
            guard response["success"] as? Bool == true else {
                throw NativeIntegrationError.rejected("Home Assistant rejected the requested change.")
            }
            return response["result"] ?? NSNull()
        }
    }
}

private final class NativeHomeAssistantEventStream {
    static let shared = NativeHomeAssistantEventStream()
    private static let logger = Logger(
        subsystem: "dev.pavlo.AppleHomeCompanion",
        category: "HomeAssistantEventStream"
    )

    struct Snapshot: Equatable {
        let streamID: String
        let revision: Int
        let connected: Bool
        let configurationGeneration: String?
    }

    private let condition = NSCondition()
    private var started = false
    private var streamID = NativeHomeAssistantEventStream.makeID()
    private var revision = 0
    private var connected = false
    private var localNetworkPermissionDenied = false
    private var configurationGeneration: String?
    private var expectedConfigurationGeneration: String?
    private var configurationEpoch = 0
    private var activeSocket: NativeHomeAssistantSocket?

    func start() {
        condition.lock()
        guard !started else { condition.unlock(); return }
        started = true
        condition.unlock()
        DispatchQueue.global(qos: .utility).async { [weak self] in self?.run() }
    }

    func awaitConnected(timeout: TimeInterval) throws -> Snapshot {
        start()
        let deadline = Date().addingTimeInterval(timeout)
        condition.lock()
        defer { condition.unlock() }
        while HomeAssistantConnectionWaitPolicy.shouldWait(
            connected: connected,
            localNetworkPermissionDenied: localNetworkPermissionDenied,
            beforeDeadline: Date() < deadline
        ) {
            condition.wait(until: deadline)
        }
        if localNetworkPermissionDenied {
            throw NativeIntegrationError.localNetworkPermissionRequired(
                "Homeframe cannot reach the local network. Check System Settings → Privacy & Security → Local Network and allow Homeframe."
            )
        }
        guard connected else {
            throw NativeIntegrationError.transport("Home Assistant is unavailable on the local network.")
        }
        return snapshotLocked()
    }

    func currentSnapshot() -> Snapshot {
        condition.lock()
        defer { condition.unlock() }
        return snapshotLocked()
    }

    /// Switches the event source atomically after a validated configuration
    /// has been committed. Any socket authenticated with the previous token is
    /// cancelled and cannot publish a fresh-looking state afterward.
    func configurationDidChange(to generation: String) {
        condition.lock()
        configurationEpoch += 1
        expectedConfigurationGeneration = generation
        activeSocket?.cancel()
        activeSocket = nil
        connected = false
        localNetworkPermissionDenied = false
        configurationGeneration = nil
        streamID = Self.makeID()
        revision = 0
        condition.broadcast()
        condition.unlock()
    }

    /// Resumes a stream that was deliberately suspended after macOS denied
    /// local-network access. Only an explicit user retry reaches this path;
    /// a denied permission must never cause an endless background loop.
    func retryConnection() {
        condition.lock()
        configurationEpoch += 1
        activeSocket?.cancel()
        activeSocket = nil
        connected = false
        localNetworkPermissionDenied = false
        configurationGeneration = nil
        streamID = Self.makeID()
        revision = 0
        condition.broadcast()
        condition.unlock()
    }

    func wait(after revision: Int, streamID expectedStreamID: String?, timeout: TimeInterval) -> HomeAssistantStateChange {
        start()
        let deadline = Date().addingTimeInterval(timeout)
        condition.lock()
        defer { condition.unlock() }
        while self.revision <= revision,
              expectedStreamID == nil || expectedStreamID == streamID,
              Date() < deadline {
            condition.wait(until: deadline)
        }
        let changed = self.revision > revision || (expectedStreamID != nil && expectedStreamID != streamID)
        return HomeAssistantStateChange(
            streamID: streamID,
            revision: self.revision,
            timedOut: !changed,
            connected: connected,
            stale: !connected
        )
    }

    private func run() {
        var delay: TimeInterval = 1
        while true {
            let attemptEpoch = currentConfigurationEpoch()
            do {
                let configuration = try NativeHomeAssistantConfiguration.load()
                let socket = try NativeHomeAssistantSocket(configuration: configuration)
                guard register(socket, generation: configuration.generation, epoch: attemptEpoch) else {
                    socket.cancel()
                    continue
                }
                defer { unregister(socket) }
                let eventTypes = [
                    "state_changed",
                    "area_registry_updated",
                    "device_registry_updated",
                    "entity_registry_updated",
                ]
                var pending = Set<Int>()
                for eventType in eventTypes {
                    pending.insert(try socket.sendCommand(
                        type: "subscribe_events",
                        payload: ["event_type": eventType]
                    ))
                }
                var setupChanged = false
                while !pending.isEmpty {
                    let frame = try socket.receive()
                    if frame["type"] as? String == "result",
                       let id = frame["id"] as? Int,
                       pending.contains(id) {
                        guard frame["success"] as? Bool == true else {
                            throw NativeIntegrationError.rejected("Home Assistant rejected an event subscription.")
                        }
                        pending.remove(id)
                    } else if frame["type"] as? String == "event" {
                        setupChanged = true
                    }
                }
                guard markConnected(generation: configuration.generation, epoch: attemptEpoch) else {
                    socket.cancel()
                    continue
                }
                if setupChanged { markChanged() }
                delay = 1
                while true {
                    if try socket.receiveEvent()["type"] as? String == "event" { markChanged() }
                }
            } catch {
                Self.logger.error(
                    "Event stream attempt failed: \(error.localizedDescription, privacy: .public)"
                )
                markDisconnected()
                if case NativeIntegrationError.localNetworkPermissionRequired = error {
                    markLocalNetworkPermissionDenied()
                    waitForExplicitRetry(unlessEpochChangesFrom: attemptEpoch)
                    delay = 1
                } else {
                    let configurationChanged = waitBeforeRetry(delay, unlessEpochChangesFrom: attemptEpoch)
                    delay = configurationChanged ? 1 : min(delay * 2, 30)
                }
            }
        }
    }

    private func markConnected(generation: String, epoch: Int) -> Bool {
        condition.lock()
        defer { condition.unlock() }
        guard configurationEpoch == epoch,
              expectedConfigurationGeneration == nil || expectedConfigurationGeneration == generation else {
            return false
        }
        connected = true
        localNetworkPermissionDenied = false
        configurationGeneration = generation
        streamID = Self.makeID()
        revision = 1
        condition.broadcast()
        return true
    }

    private func markChanged() {
        condition.lock()
        if connected { revision += 1; condition.broadcast() }
        condition.unlock()
    }

    private func markDisconnected() {
        condition.lock()
        if connected {
            connected = false
            configurationGeneration = nil
            streamID = Self.makeID()
            revision = 0
            condition.broadcast()
        }
        condition.unlock()
    }

    private func markLocalNetworkPermissionDenied() {
        condition.lock()
        localNetworkPermissionDenied = true
        condition.broadcast()
        condition.unlock()
    }

    private func currentConfigurationEpoch() -> Int {
        condition.lock()
        defer { condition.unlock() }
        return configurationEpoch
    }

    private func register(_ socket: NativeHomeAssistantSocket, generation: String, epoch: Int) -> Bool {
        condition.lock()
        defer { condition.unlock() }
        guard configurationEpoch == epoch,
              expectedConfigurationGeneration == nil || expectedConfigurationGeneration == generation else {
            return false
        }
        activeSocket = socket
        return true
    }

    private func unregister(_ socket: NativeHomeAssistantSocket) {
        condition.lock()
        if activeSocket === socket { activeSocket = nil }
        condition.unlock()
    }

    private func waitBeforeRetry(_ delay: TimeInterval, unlessEpochChangesFrom epoch: Int) -> Bool {
        condition.lock()
        if configurationEpoch == epoch {
            condition.wait(until: Date().addingTimeInterval(delay))
        }
        let changed = configurationEpoch != epoch
        condition.unlock()
        return changed
    }

    private func waitForExplicitRetry(unlessEpochChangesFrom epoch: Int) {
        condition.lock()
        while configurationEpoch == epoch { condition.wait() }
        condition.unlock()
    }

    private func snapshotLocked() -> Snapshot {
        Snapshot(
            streamID: streamID,
            revision: revision,
            connected: connected,
            configurationGeneration: configurationGeneration
        )
    }

    private static func makeID() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }
}

private enum NativeHomeAssistantTransport {
    static func dashboard() throws -> HomeAssistantDashboard {
        let configuration = try NativeHomeAssistantConfiguration.load()
        let stream = NativeHomeAssistantEventStream.shared
        let before = try stream.awaitConnected(timeout: 10)
        guard before.configurationGeneration == configuration.generation else {
            throw NativeIntegrationError.staleSession
        }
        let inventory = try registries(configuration: configuration)
        let states = try stateList(configuration: configuration)
        let after = stream.currentSnapshot()
        guard after.connected,
              after.streamID == before.streamID,
              after.configurationGeneration == before.configurationGeneration else {
            throw NativeIntegrationError.staleSession
        }
        return HomeAssistantDashboard(
            streamID: before.streamID,
            configurationGeneration: configuration.generation,
            presence: try HomeAssistantSnapshotBuilder.build(inventory: inventory, states: states)
        )
    }

    static func controlState(entityID: String) throws -> HomeAssistantControlState {
        try validateEntityID(entityID)
        let configuration = try NativeHomeAssistantConfiguration.load()
        let object = try getObject("api/states/\(entityID)", configuration: configuration)
        guard let state = object["state"] as? String else {
            throw NativeIntegrationError.invalidResponse("Home Assistant returned an invalid entity state.")
        }
        let attributes = object["attributes"] as? [String: Any] ?? [:]
        return HomeAssistantControlState(
            entityID: entityID,
            domain: String(entityID.prefix { $0 != "." }),
            state: state,
            available: !["unavailable", "unknown"].contains(state.lowercased()),
            configurationGeneration: configuration.generation,
            brightness: number(attributes["brightness"]).map { $0 * 100 / 255 },
            position: number(attributes["current_position"]),
            percentage: number(attributes["percentage"]),
            presetMode: attributes["preset_mode"] as? String
        )
    }

    static func validate(configuration: NativeHomeAssistantConfiguration) throws {
        let socket = try NativeHomeAssistantSocket(configuration: configuration)
        socket.cancel()
        _ = try getObject("api/", configuration: configuration)
    }

    static func callService(
        domain: String,
        service: String,
        entityID: String,
        extra: [String: Any],
        expectedGeneration: String,
        expectation: HomeAssistantCommandExpectation
    ) throws {
        let configuration = try verifiedConfiguration(expectedGeneration)
        try validateEntityID(entityID)
        guard entityID.hasPrefix(domain + ".") else {
            throw NativeIntegrationError.invalidConfiguration("The Home Assistant entity does not match its service domain.")
        }
        _ = try post(
            "api/services/\(domain)/\(service)",
            body: ["entity_id": entityID].merging(extra) { _, value in value },
            configuration: configuration
        )
        let deadline = Date().addingTimeInterval(2.5)
        repeat {
            let state = try controlState(entityID: entityID)
            guard state.configurationGeneration == expectedGeneration else { throw NativeIntegrationError.staleSession }
            if expectation.matches(state) { return }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < deadline
        throw HomeAssistantBridge.BridgeError.commandNotConfirmed
    }

    static func updateDevice(id: String, values: [String: Any], expectedGeneration: String) throws {
        guard id.range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil else {
            throw NativeIntegrationError.invalidConfiguration("Home Assistant device ID is invalid.")
        }
        let configuration = try verifiedConfiguration(expectedGeneration)
        let socket = try NativeHomeAssistantSocket(configuration: configuration)
        let result = try socket.command(
            type: "config/device_registry/update",
            payload: ["device_id": id].merging(values) { _, value in value }
        )
        guard result is [String: Any] else {
            throw NativeIntegrationError.invalidResponse("Home Assistant returned invalid device data.")
        }
    }

    static func configureAppleHomeAlerts(
        expectedGeneration: String
    ) throws -> HomeKitAlertConfigurationReport {
        let configuration = try verifiedConfiguration(expectedGeneration)
        let inventory = try registries(configuration: configuration)
        let states = try stateList(configuration: configuration)
        let descriptors = try HomeAssistantHomeKitAlertEntityParser.parse(
            registryEntities: inventory["entities"] ?? [],
            states: states
        )
        let previous = try homeKitEntitySelection(configuration: configuration)
        let plan: HomeKitAlertSelectionPlan
        switch HomeKitAlertSelectionPlanner.makePlan(
            current: previous,
            descriptors: descriptors
        ) {
        case .success(let value):
            plan = value
        case .failure(let error):
            throw NativeIntegrationError.invalidConfiguration(alertSelectionErrorMessage(error))
        }

        guard plan.addedCount > 0 else {
            try requireLoadedHomeKitEntry(configuration: configuration)
            return HomeKitAlertConfigurationReport(
                alertEntityCount: plan.alertEntityIDs.count,
                addedEntityCount: 0,
                totalExportedEntityCount: plan.targetEntityIDs.count
            )
        }

        do {
            try commitHomeKitEntitySelection(
                entityIDs: plan.targetEntityIDs,
                configuration: configuration
            )
            let verified = try homeKitEntitySelection(configuration: configuration)
            guard verified.mode == "bridge",
                  verified.includeExcludeMode == "include",
                  Set(verified.domains) == Set(HomeKitAlertSelectionPlanner.domains(
                      for: plan.targetEntityIDs
                  )),
                  Set(verified.entities) == Set(plan.targetEntityIDs) else {
                throw NativeIntegrationError.invalidResponse(
                    "Home Assistant did not preserve the requested HomeKit alert allowlist."
                )
            }
            try reloadHomeKit(configuration: configuration)
        } catch {
            do {
                try commitHomeKitEntitySelection(
                    entityIDs: plan.previous.entities,
                    configuration: configuration
                )
                let restored = try homeKitEntitySelection(configuration: configuration)
                guard restored == plan.previous else {
                    throw NativeIntegrationError.invalidResponse(
                        "Home Assistant did not restore the previous HomeKit allowlist."
                    )
                }
                try reloadHomeKit(configuration: configuration)
            } catch let rollbackError {
                throw NativeIntegrationError.invalidResponse(
                    "HomeKit alert configuration failed and its rollback could not be verified: "
                        + rollbackError.localizedDescription
                )
            }
            throw NativeIntegrationError.invalidResponse(
                "HomeKit alert configuration failed. The previous allowlist was restored. "
                    + error.localizedDescription
            )
        }

        return HomeKitAlertConfigurationReport(
            alertEntityCount: plan.alertEntityIDs.count,
            addedEntityCount: plan.addedCount,
            totalExportedEntityCount: plan.targetEntityIDs.count
        )
    }

    private static func verifiedConfiguration(_ expectedGeneration: String) throws -> NativeHomeAssistantConfiguration {
        guard !expectedGeneration.isEmpty else { throw NativeIntegrationError.staleSession }
        let configuration = try NativeHomeAssistantConfiguration.load()
        let stream = NativeHomeAssistantEventStream.shared.currentSnapshot()
        guard configuration.generation == expectedGeneration,
              stream.connected,
              stream.configurationGeneration == expectedGeneration else {
            throw NativeIntegrationError.staleSession
        }
        return configuration
    }

    private static func registries(configuration: NativeHomeAssistantConfiguration) throws -> [String: [[String: Any]]] {
        let socket = try NativeHomeAssistantSocket(configuration: configuration)
        let commandTypes = [
            "config/area_registry/list",
            "config/device_registry/list",
            "config/entity_registry/list",
        ]
        var commands: [Int: String] = [:]
        for type in commandTypes {
            commands[try socket.sendCommand(type: type)] = type
        }
        var responses: [Int: [[String: Any]]] = [:]
        while responses.count < commands.count {
            let response = try socket.receive()
            guard response["type"] as? String == "result",
                  let id = response["id"] as? Int,
                  let command = commands[id] else { continue }
            guard response["success"] as? Bool == true else {
                let code = (response["error"] as? [String: Any])?["code"] as? String ?? "unknown"
                throw NativeIntegrationError.rejected(
                    "Home Assistant rejected \(command) (\(code))."
                )
            }
            guard let result = response["result"] as? [[String: Any]] else {
                throw NativeIntegrationError.invalidResponse(
                    "Home Assistant returned invalid data for \(command)."
                )
            }
            responses[id] = result
        }
        var responseByCommand: [String: [[String: Any]]] = [:]
        for (id, command) in commands {
            guard let response = responses[id] else {
                throw NativeIntegrationError.invalidResponse(
                    "Home Assistant omitted data for \(command)."
                )
            }
            responseByCommand[command] = response
        }
        return [
            "areas": responseByCommand["config/area_registry/list"]!,
            "devices": responseByCommand["config/device_registry/list"]!,
            "entities": responseByCommand["config/entity_registry/list"]!,
        ]
    }

    private static func stateList(configuration: NativeHomeAssistantConfiguration) throws -> [[String: Any]] {
        let request = try authorizedRequest("api/states", method: "GET", body: nil, configuration: configuration)
        let (data, response) = try BlockingNetwork.data(for: request)
        try HomeAssistantHTTPResponsePolicy.validate(statusCode: response.statusCode, operation: .read)
        return try NativeJSON.array(data, context: "Home Assistant")
    }

    private static func configEntries(
        domain: String,
        configuration: NativeHomeAssistantConfiguration
    ) throws -> [[String: Any]] {
        let request = try authorizedRequest(
            "api/config/config_entries/entry",
            method: "GET",
            body: nil,
            queryItems: [URLQueryItem(name: "domain", value: domain)],
            configuration: configuration
        )
        let (data, response) = try BlockingNetwork.data(for: request)
        try HomeAssistantHTTPResponsePolicy.validate(statusCode: response.statusCode, operation: .read)
        return try NativeJSON.array(data, context: "Home Assistant config entries")
    }

    private static func homeKitEntry(
        configuration: NativeHomeAssistantConfiguration
    ) throws -> [String: Any] {
        let entries = try configEntries(domain: "homekit", configuration: configuration)
        guard entries.count == 1,
              let entryID = entries[0]["entry_id"] as? String,
              !entryID.isEmpty else {
            throw NativeIntegrationError.invalidConfiguration(
                "Home Assistant must contain exactly one HomeKit Bridge entry."
            )
        }
        return entries[0]
    }

    private static func homeKitEntitySelection(
        configuration: NativeHomeAssistantConfiguration
    ) throws -> HomeKitBridgeEntitySelection {
        let entry = try homeKitEntry(configuration: configuration)
        guard let entryID = entry["entry_id"] as? String, !entryID.isEmpty else {
            throw NativeIntegrationError.invalidResponse(
                "Home Assistant omitted the HomeKit config entry identity."
            )
        }
        let first = try postObject(
            "api/config/config_entries/options/flow",
            body: ["handler": entryID],
            configuration: configuration
        )
        guard first["step_id"] as? String == "init",
              let flowID = first["flow_id"] as? String,
              let schema = first["data_schema"] as? [[String: Any]] else {
            throw NativeIntegrationError.invalidResponse(
                "Home Assistant returned an invalid HomeKit options form."
            )
        }
        let mode = defaultString(named: "mode", in: schema)
        let includeExcludeMode = defaultString(named: "include_exclude_mode", in: schema)
        let domains = defaultStrings(named: "domains", in: schema) ?? []
        guard let mode, let includeExcludeMode else {
            throw NativeIntegrationError.invalidResponse(
                "Home Assistant omitted the HomeKit bridge selection mode."
            )
        }
        let second = try postObject(
            "api/config/config_entries/options/flow/\(flowID)",
            body: [
                "mode": mode,
                "include_exclude_mode": includeExcludeMode,
                "domains": domains,
            ],
            configuration: configuration
        )
        guard second["step_id"] as? String == "include",
              let secondSchema = second["data_schema"] as? [[String: Any]] else {
            throw NativeIntegrationError.invalidResponse(
                "Home Assistant omitted the HomeKit entity selection form."
            )
        }
        return HomeKitBridgeEntitySelection(
            mode: mode,
            includeExcludeMode: includeExcludeMode,
            domains: domains.sorted(),
            entities: (defaultStrings(named: "entities", in: secondSchema) ?? []).sorted()
        )
    }

    private static func commitHomeKitEntitySelection(
        entityIDs: [String],
        configuration: NativeHomeAssistantConfiguration
    ) throws {
        let entry = try homeKitEntry(configuration: configuration)
        guard let entryID = entry["entry_id"] as? String, !entryID.isEmpty else {
            throw NativeIntegrationError.invalidResponse(
                "Home Assistant omitted the HomeKit config entry identity."
            )
        }
        var response = try postObject(
            "api/config/config_entries/options/flow",
            body: ["handler": entryID],
            configuration: configuration
        )
        guard response["step_id"] as? String == "init",
              let flowID = response["flow_id"] as? String else {
            throw NativeIntegrationError.invalidResponse(
                "Home Assistant could not start the HomeKit options transaction."
            )
        }
        response = try postObject(
            "api/config/config_entries/options/flow/\(flowID)",
            body: [
                "mode": "bridge",
                "include_exclude_mode": "include",
                "domains": HomeKitAlertSelectionPlanner.domains(for: entityIDs),
            ],
            configuration: configuration
        )
        guard response["step_id"] as? String == "include" else {
            throw NativeIntegrationError.invalidResponse(
                "Home Assistant did not accept the HomeKit include mode."
            )
        }
        response = try postObject(
            "api/config/config_entries/options/flow/\(flowID)",
            body: ["entities": entityIDs],
            configuration: configuration
        )
        for _ in 0..<8 {
            if response["type"] as? String == "create_entry" { return }
            guard response["type"] as? String == "form",
                  let schema = response["data_schema"] as? [[String: Any]] else {
                throw NativeIntegrationError.invalidResponse(
                    "Home Assistant returned an unexpected HomeKit options step."
                )
            }
            var defaults: [String: Any] = [:]
            for field in schema {
                guard let name = field["name"] as? String else { continue }
                if let value = field["default"], !(value is NSNull) {
                    defaults[name] = value
                } else if field["required"] as? Bool == true {
                    throw NativeIntegrationError.invalidConfiguration(
                        "Home Assistant requires an unsupported HomeKit option: \(name)."
                    )
                }
            }
            response = try postObject(
                "api/config/config_entries/options/flow/\(flowID)",
                body: defaults,
                configuration: configuration
            )
        }
        throw NativeIntegrationError.invalidResponse(
            "Home Assistant exceeded the bounded HomeKit options step count."
        )
    }

    private static func reloadHomeKit(
        configuration: NativeHomeAssistantConfiguration
    ) throws {
        _ = try post(
            "api/services/homekit/reload",
            body: [:],
            configuration: configuration
        )
        let deadline = Date().addingTimeInterval(12)
        repeat {
            if (try? requireLoadedHomeKitEntry(configuration: configuration)) != nil { return }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
        throw NativeIntegrationError.invalidResponse(
            "Home Assistant did not reload HomeKit Bridge."
        )
    }

    private static func requireLoadedHomeKitEntry(
        configuration: NativeHomeAssistantConfiguration
    ) throws {
        let entry = try homeKitEntry(configuration: configuration)
        guard entry["state"] as? String == "loaded" else {
            throw NativeIntegrationError.transport(
                "HomeKit Bridge is configured but is not currently loaded."
            )
        }
    }

    private static func postObject(
        _ path: String,
        body: [String: Any],
        configuration: NativeHomeAssistantConfiguration
    ) throws -> [String: Any] {
        guard let object = try post(path, body: body, configuration: configuration) as? [String: Any] else {
            throw NativeIntegrationError.invalidResponse(
                "Home Assistant returned an invalid configuration response."
            )
        }
        return object
    }

    private static func defaultString(
        named name: String,
        in schema: [[String: Any]]
    ) -> String? {
        schema.first(where: { $0["name"] as? String == name })?["default"] as? String
    }

    private static func defaultStrings(
        named name: String,
        in schema: [[String: Any]]
    ) -> [String]? {
        guard let values = schema.first(where: {
            $0["name"] as? String == name
        })?["default"] as? [Any],
        values.allSatisfy({ $0 is String }) else { return nil }
        return values.compactMap { $0 as? String }
    }

    private static func alertSelectionErrorMessage(
        _ error: HomeKitAlertSelectionError
    ) -> String {
        switch error {
        case .unsupportedBridgeMode:
            return "HomeKit Bridge must use Bridge mode with an explicit include selection."
        case .broadDomainSelection:
            return "HomeKit Bridge currently exports a whole domain. Review it manually before replacing the allowlist."
        case .noAlertEntities:
            return "Home Assistant exposes no supported primary alarm or contact sensors."
        case .invalidEntityID:
            return "Home Assistant returned an invalid alert entity ID."
        case .duplicateEntityID:
            return "Home Assistant returned a duplicate alert entity ID."
        case .ambiguousPhysicalSensor:
            return "Home Assistant exposes more than one primary alert entity for the same physical sensor."
        }
    }

    private static func getObject(_ path: String, configuration: NativeHomeAssistantConfiguration) throws -> [String: Any] {
        let request = try authorizedRequest(path, method: "GET", body: nil, configuration: configuration)
        let (data, response) = try BlockingNetwork.data(for: request)
        try HomeAssistantHTTPResponsePolicy.validate(statusCode: response.statusCode, operation: .read)
        return try NativeJSON.object(data, context: "Home Assistant")
    }

    private static func post(
        _ path: String,
        body: [String: Any],
        configuration: NativeHomeAssistantConfiguration
    ) throws -> Any {
        let request = try authorizedRequest(path, method: "POST", body: body, configuration: configuration)
        let (data, response) = try BlockingNetwork.data(for: request)
        try HomeAssistantHTTPResponsePolicy.validate(statusCode: response.statusCode, operation: .command)
        return data.isEmpty ? NSNull() : try JSONSerialization.jsonObject(with: data)
    }

    private static func authorizedRequest(
        _ path: String,
        method: String,
        body: [String: Any]?,
        queryItems: [URLQueryItem] = [],
        configuration: NativeHomeAssistantConfiguration
    ) throws -> URLRequest {
        let base = try HomeAssistantRequestURL.build(baseURL: configuration.baseURL, path: path)
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw NativeIntegrationError.invalidConfiguration(
                "The Home Assistant request URL is invalid."
            )
        }
        components.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components.url else {
            throw NativeIntegrationError.invalidConfiguration(
                "The Home Assistant request query is invalid."
            )
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 12
        request.setValue("Bearer \(configuration.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        return request
    }

    private static func validateEntityID(_ id: String) throws {
        guard id.range(of: "^[a-z_]{1,64}\\.[a-z0-9_]{1,255}$", options: .regularExpression) != nil else {
            throw NativeIntegrationError.invalidConfiguration("Home Assistant entity ID is invalid.")
        }
    }

    private static func number(_ value: Any?) -> Double? {
        guard !(value is Bool), let value = value as? NSNumber else { return nil }
        return value.doubleValue
    }
}

enum HomeAssistantSnapshotBuilder {
    static func build(
        inventory: [String: [[String: Any]]],
        states: [[String: Any]]
    ) throws -> HomeAssistantPresence {
        guard let areas = inventory["areas"],
              let devices = inventory["devices"],
              let entities = inventory["entities"] else {
            throw NativeIntegrationError.invalidResponse("Home Assistant returned incomplete registry data.")
        }
        var areaNames: [String: String] = [:]
        for area in areas {
            guard let id = string(area["area_id"]), valid(id, pattern: "^[a-z0-9_]{1,255}$"),
                  let name = string(area["name"]), !name.isEmpty, areaNames[id] == nil else {
                throw NativeIntegrationError.invalidResponse("Home Assistant returned invalid area data.")
            }
            areaNames[id] = name
        }

        var deviceByID: [String: [String: Any]] = [:]
        for device in devices {
            guard let id = string(device["id"]), valid(id, pattern: "^[a-f0-9]{32}$"), deviceByID[id] == nil else {
                throw NativeIntegrationError.invalidResponse("Home Assistant returned invalid device data.")
            }
            if let rawAreaID = device["area_id"], !(rawAreaID is NSNull) {
                guard let areaID = rawAreaID as? String,
                      valid(areaID, pattern: "^[a-z0-9_]{1,255}$"),
                      areaNames[areaID] != nil else {
                    throw NativeIntegrationError.invalidResponse("A Home Assistant device references an unknown area.")
                }
            }
            guard optionalStringsAreValid(
                device,
                keys: ["name", "name_by_user", "manufacturer", "model", "entry_type"]
            ) else {
                throw NativeIntegrationError.invalidResponse("Home Assistant returned invalid device data.")
            }
            deviceByID[id] = device
        }

        var entitiesByDevice: [String: [[String: Any]]] = [:]
        var entityIDs = Set<String>()
        for entity in entities {
            guard let entityID = string(entity["entity_id"]),
                  valid(entityID, pattern: "^[a-z_]{1,64}\\.[a-z0-9_]{1,255}$"),
                  entityIDs.insert(entityID).inserted,
                  entity.keys.contains("device_id") else {
                throw NativeIntegrationError.invalidResponse("Home Assistant returned invalid entity data.")
            }
            if let rawDeviceID = entity["device_id"], !(rawDeviceID is NSNull) {
                guard let deviceID = rawDeviceID as? String,
                      valid(deviceID, pattern: "^[a-f0-9]{32}$"),
                      deviceByID[deviceID] != nil else {
                    throw NativeIntegrationError.invalidResponse("A Home Assistant entity references an unknown device.")
                }
                entitiesByDevice[deviceID, default: []].append(entity)
            }
            if let rawAreaID = entity["area_id"], !(rawAreaID is NSNull) {
                guard let areaID = rawAreaID as? String,
                      valid(areaID, pattern: "^[a-z0-9_]{1,255}$"),
                      areaNames[areaID] != nil else {
                    throw NativeIntegrationError.invalidResponse("A Home Assistant entity references an unknown area.")
                }
            }
            guard optionalStringsAreValid(
                entity,
                keys: ["name", "original_name", "original_device_class", "disabled_by", "entity_category"]
            ) else {
                throw NativeIntegrationError.invalidResponse("Home Assistant returned invalid entity data.")
            }
        }

        var statesByEntity: [String: [String: Any]] = [:]
        for state in states {
            guard let entityID = string(state["entity_id"]),
                  valid(entityID, pattern: "^[a-z_]{1,64}\\.[a-z0-9_]{1,255}$"),
                  let value = string(state["state"]), !value.isEmpty,
                  state["attributes"] is [String: Any],
                  statesByEntity[entityID] == nil else {
                throw NativeIntegrationError.invalidResponse("Home Assistant returned invalid or duplicate entity states.")
            }
            // Optional descriptive metadata is best-effort. Some integrations
            // return null or non-string values for these fields; that must only
            // hide the affected label or unit, not reject the whole dashboard.
            // Identity and actuator values below remain fail-closed because
            // they participate in mutations.
            // Optional actuator metadata is validated at the individual
            // control boundary below. A single integration returning an
            // out-of-range or wrongly typed value must disable only that
            // optional control, never reject every device in the home.
            statesByEntity[entityID] = state
        }

        let mappedDevices = deviceByID.keys.sorted().compactMap { deviceID -> HomeAssistantDevice? in
            let device = deviceByID[deviceID]!
            guard !HomeAssistantRegistryDeviceVisibility.isInfrastructure(
                entryType: string(device["entry_type"]),
                manufacturer: string(device["manufacturer"]),
                model: string(device["model"])
            ) else { return nil }
            let names = [string(device["name_by_user"]), string(device["name"])].compactMap { $0 }.filter { !$0.isEmpty }
            var terms = names
            var weakTerms: [String] = []
            var capabilities: [String] = []
            var readings: [HomeAssistantReading] = []
            var details: [DeviceDetail] = []
            var controls: [HomeAssistantControl] = []
            var reportedStates: [String] = []
            var controlStates: [String] = []

            for entity in entitiesByDevice[deviceID, default: []] {
                guard let entityID = string(entity["entity_id"]) else { continue }
                let domain = String(entityID.prefix { $0 != "." })
                let state = statesByEntity[entityID]
                let attributes = state?["attributes"] as? [String: Any] ?? [:]
                let entityName = string(entity["name"])
                    ?? string(entity["original_name"])
                    ?? domain.replacingOccurrences(of: "_", with: " ").capitalized
                weakTerms.append(entityName)
                terms.append(contentsOf: names.map { "\($0) \(entityName)" })
                let primary = string(entity["disabled_by"]) == nil && string(entity["entity_category"]) == nil
                let stateValue = string(state?["state"])
                if primary {
                    reportedStates.append(stateValue ?? "unavailable")
                    if ["cover", "fan", "humidifier", "light", "switch"].contains(domain) {
                        let controlState = stateValue ?? "unavailable"
                        controlStates.append(controlState)
                        let fanPresetModes = domain == "fan" ? stringArray(attributes["preset_modes"]) : nil
                        let fanPresetMode = domain == "fan"
                            ? validatedPresetMode(attributes["preset_mode"], allowed: fanPresetModes)
                            : nil
                        controls.append(HomeAssistantControl(
                            entityID: entityID,
                            domain: domain,
                            state: controlState,
                            brightness: domain == "light"
                                ? boundedNumber(attributes["brightness"], range: 0...255).map { round($0 * 100 / 255) }
                                : nil,
                            position: domain == "cover"
                                ? boundedNumber(attributes["current_position"], range: 0...100).map(round)
                                : nil,
                            percentage: domain == "fan"
                                ? boundedNumber(attributes["percentage"], range: 0...100).map(round)
                                : nil,
                            percentageStep: domain == "fan"
                                ? boundedNumber(attributes["percentage_step"], range: Double.leastNonzeroMagnitude...100)
                                : nil,
                            presetMode: fanPresetMode,
                            presetModes: fanPresetModes
                        ))
                    }
                }

                let deviceClass = string(attributes["device_class"]) ?? string(entity["original_device_class"])
                let normalizedName = entityName.lowercased()
                if primary,
                   (["temperature", "humidity", "pm25"].contains(deviceClass ?? "") || normalizedName == "air quality"),
                   let value = stateValue,
                   !["unknown", "unavailable"].contains(value) {
                    readings.append(HomeAssistantReading(
                        kind: deviceClass ?? normalizedName.replacingOccurrences(of: " ", with: "_"),
                        value: value,
                        unit: string(attributes["unit_of_measurement"]) ?? ""
                    ))
                }
                if string(entity["disabled_by"]) == nil,
                   ["sensor", "binary_sensor"].contains(domain),
                   normalizedName != "linkquality",
                   let value = stateValue {
                    details.append(DeviceDetail(
                        name: entityName,
                        state: value,
                        unit: string(attributes["unit_of_measurement"]) ?? "",
                        deviceClass: deviceClass ?? ""
                    ))
                }
                if string(entity["disabled_by"]) == nil,
                   ["sensor", "binary_sensor"].contains(domain),
                   !["battery", "linkquality"].contains(normalizedName) {
                    capabilities.append(entityName)
                }
            }

            let availability = controlStates.isEmpty ? reportedStates : controlStates
            let areaID = string(device["area_id"])
            return HomeAssistantDevice(
                id: deviceID,
                name: names.first ?? "Без имени",
                areaID: areaID,
                area: areaID.flatMap { areaNames[$0] },
                matchTerms: unique(terms),
                weakTerms: unique(weakTerms),
                capabilities: unique(capabilities),
                readings: readings,
                details: details,
                controls: controls,
                available: availability.isEmpty || availability.contains { !["unavailable", "unknown"].contains($0.lowercased()) },
                manufacturer: string(device["manufacturer"]),
                model: string(device["model"]),
                providerDomains: providerDomains(device["identifiers"])
            )
        }
        let mappedAreas = areaNames.map { HomeAssistantArea(id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return HomeAssistantPresence(areas: mappedAreas, devices: mappedDevices)
    }

    private static func string(_ value: Any?) -> String? {
        guard !(value is NSNull) else { return nil }
        return value as? String
    }

    /// Registry identifiers are optional presentation identity. A malformed
    /// tuple disables only provider-specific reconciliation; it must not reject
    /// the complete dashboard or create mutation authority.
    private static func providerDomains(_ value: Any?) -> [String] {
        guard let identifiers = value as? [Any] else { return [] }
        return unique(identifiers.compactMap { rawIdentifier -> String? in
            guard let pair = rawIdentifier as? [Any], pair.count == 2,
                  let domain = pair[0] as? String,
                  !domain.isEmpty,
                  domain.utf8.count <= 64,
                  valid(domain, pattern: "^[A-Za-z0-9_-]{1,64}$") else { return nil }
            return domain.lowercased()
        })
    }

    private static func number(_ value: Any?) -> Double? {
        guard !(value is Bool), let value = value as? NSNumber else { return nil }
        let result = value.doubleValue
        return result.isFinite ? result : nil
    }

    private static func boundedNumber(_ value: Any?, range: ClosedRange<Double>) -> Double? {
        guard let value = number(value), range.contains(value) else { return nil }
        return value
    }

    private static func validatedPresetMode(_ value: Any?, allowed: [String]?) -> String? {
        guard let value = string(value),
              !value.isEmpty,
              value.utf8.count <= 128,
              let allowed,
              allowed.contains(value) else { return nil }
        return value
    }

    private static func stringArray(_ value: Any?) -> [String]? {
        guard let values = value as? [Any], values.count <= 64 else { return nil }
        var seen = Set<String>()
        var result: [String] = []
        for value in values {
            guard let item = value as? String,
                  !item.isEmpty,
                  item.utf8.count <= 128,
                  seen.insert(item).inserted else { return nil }
            result.append(item)
        }
        return result
    }

    private static func valid(_ value: String, pattern: String) -> Bool {
        value.range(of: pattern, options: .regularExpression) != nil
    }

    private static func optionalStringsAreValid(_ object: [String: Any], keys: [String]) -> Bool {
        keys.allSatisfy { key in
            guard let value = object[key], !(value is NSNull) else { return true }
            return value is String
        }
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}

enum HomeAssistantBridge {
    static var hasApplicationConfiguration: Bool {
        NativeHomeAssistantConfiguration.hasApplicationConfiguration
    }

    static var isConfigured: Bool {
        hasApplicationConfiguration
    }

    static func configuredEndpoint() -> String? {
        NativeHomeAssistantConfiguration.applicationEndpoint()
    }

    static func configuredGeneration() -> String? {
        try? NativeHomeAssistantConfiguration.load().generation
    }

    /// Validates both HTTP and WebSocket authentication before switching the
    /// application's source of truth. A failed candidate leaves the currently
    /// working configuration untouched and recoverable.
    @discardableResult
    static func configure(baseURL: String, token: String) throws -> String {
        do {
            return try HomeAssistantConfigurationLease.withLock {
                let candidate = try NativeHomeAssistantConfiguration.candidate(
                    baseURL: baseURL,
                    token: token
                )
                try NativeHomeAssistantTransport.validate(configuration: candidate)
                try candidate.persist()
                NativeHomeAssistantEventStream.shared.configurationDidChange(to: candidate.generation)
                return candidate.baseURL.absoluteString
            }
        } catch {
            throw mapped(error)
        }
    }

    /// Imports only Homeframe's typed credential record. The transferred
    /// generation is intentionally discarded: this device owns a new session
    /// identity, and the candidate must authenticate before replacing its
    /// current device-local Keychain record.
    @discardableResult
    static func importCredentialData(_ encoded: Data) throws -> String {
        do {
            return try HomeAssistantConfigurationLease.withLock {
                let candidate = try NativeHomeAssistantConfiguration.importedCandidate(encoded)
                try NativeHomeAssistantTransport.validate(configuration: candidate)
                try candidate.persist()
                NativeHomeAssistantEventStream.shared.configurationDidChange(to: candidate.generation)
                return candidate.baseURL.absoluteString
            }
        } catch {
            throw mapped(error)
        }
    }

    static func fetchDashboard() throws -> HomeAssistantDashboard {
        do { return try HomeAssistantConfigurationLease.withLock { try NativeHomeAssistantTransport.dashboard() } }
        catch { throw mapped(error) }
    }

    static func fetchControlState(entityID: String) throws -> HomeAssistantControlState {
        do {
            return try HomeAssistantConfigurationLease.withLock {
                try NativeHomeAssistantTransport.controlState(entityID: entityID)
            }
        }
        catch { throw mapped(error) }
    }

    static func waitForStateChange(after revision: Int, streamID: String?) throws -> HomeAssistantStateChange {
        NativeHomeAssistantEventStream.shared.wait(after: revision, streamID: streamID, timeout: 25)
    }

    static func retryConnection() {
        NativeHomeAssistantEventStream.shared.retryConnection()
    }

    static func setPower(_ control: HomeAssistantControl, isOn: Bool, expectedGeneration: String) throws {
        guard ["fan", "humidifier", "light", "switch"].contains(control.domain) else {
            throw BridgeError.serverError("Unsupported Home Assistant control")
        }
        do {
            try HomeAssistantConfigurationLease.withLock {
                try NativeHomeAssistantTransport.callService(
                    domain: control.domain,
                    service: isOn ? "turn_on" : "turn_off",
                    entityID: control.entityID,
                    extra: [:],
                    expectedGeneration: expectedGeneration,
                    expectation: .power(isOn)
                )
            }
        } catch { throw mapped(error) }
    }

    static func setBrightness(_ control: HomeAssistantControl, value: Double, expectedGeneration: String) throws {
        guard control.domain == "light" else { throw BridgeError.serverError("Unsupported Home Assistant brightness control") }
        let plan = HomeAssistantLightCommandPlan.brightness(value)
        do {
            try HomeAssistantConfigurationLease.withLock {
                try NativeHomeAssistantTransport.callService(
                    domain: "light",
                    service: plan.service,
                    entityID: control.entityID,
                    extra: plan.brightness.map { ["brightness_pct": $0] } ?? [:],
                    expectedGeneration: expectedGeneration,
                    expectation: plan.brightness.map(HomeAssistantCommandExpectation.brightness)
                        ?? .power(false)
                )
            }
        } catch { throw mapped(error) }
    }

    static func setFanPercentage(
        _ control: HomeAssistantControl,
        value: Double,
        expectedGeneration: String
    ) throws {
        guard control.domain == "fan",
              let plan = HomeAssistantFanCommandPlan.percentage(value),
              let percentage = plan.percentage else {
            throw BridgeError.serverError(L10n.unsupportedFanSpeed)
        }
        do {
            try HomeAssistantConfigurationLease.withLock {
                try NativeHomeAssistantTransport.callService(
                    domain: "fan",
                    service: plan.service,
                    entityID: control.entityID,
                    extra: ["percentage": percentage],
                    expectedGeneration: expectedGeneration,
                    expectation: .fanPercentage(percentage)
                )
            }
        } catch { throw mapped(error) }
    }

    static func setFanPreset(
        _ control: HomeAssistantControl,
        value: String,
        expectedGeneration: String
    ) throws {
        guard control.domain == "fan",
              let plan = HomeAssistantFanCommandPlan.preset(value, allowed: control.presetModes ?? []),
              let presetMode = plan.presetMode else {
            throw BridgeError.serverError(L10n.unsupportedFanMode)
        }
        do {
            try HomeAssistantConfigurationLease.withLock {
                try NativeHomeAssistantTransport.callService(
                    domain: "fan",
                    service: plan.service,
                    entityID: control.entityID,
                    extra: ["preset_mode": presetMode],
                    expectedGeneration: expectedGeneration,
                    expectation: .fanPreset(presetMode)
                )
            }
        } catch { throw mapped(error) }
    }

    /// Adds every unambiguous primary alarm/contact entity to the existing
    /// explicit HomeKit Bridge allowlist. Existing exports are preserved and
    /// the transport restores the prior verified selection if HA does not
    /// reproduce the committed options or reload the bridge.
    static func configureAppleHomeAlerts(
        expectedGeneration: String
    ) throws -> HomeKitAlertConfigurationReport {
        do {
            return try HomeAssistantConfigurationLease.withLock {
                try NativeHomeAssistantTransport.configureAppleHomeAlerts(
                    expectedGeneration: expectedGeneration
                )
            }
        } catch { throw mapped(error) }
    }

    static func renameDevice(id: String, name: String, expectedGeneration: String) throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, cleanName.count <= 255 else { throw BridgeError.serverError("A valid device name is required.") }
        do {
            try HomeAssistantConfigurationLease.withLock {
                try NativeHomeAssistantTransport.updateDevice(
                    id: id,
                    values: ["name_by_user": cleanName],
                    expectedGeneration: expectedGeneration
                )
            }
        } catch { throw mapped(error) }
    }

    static func assignDevice(id: String, toAreaID areaID: String, expectedGeneration: String) throws {
        guard areaID.range(of: "^[a-z0-9_]{1,255}$", options: .regularExpression) != nil else {
            throw BridgeError.serverError("Home Assistant area ID is invalid.")
        }
        do {
            try HomeAssistantConfigurationLease.withLock {
                try NativeHomeAssistantTransport.updateDevice(
                    id: id,
                    values: ["area_id": areaID],
                    expectedGeneration: expectedGeneration
                )
            }
        } catch { throw mapped(error) }
    }

    private static func mapped(_ error: Error) -> BridgeError {
        if let bridgeError = error as? BridgeError { return bridgeError }
        if let nativeError = error as? NativeIntegrationError {
            if case .notConfigured = nativeError { return .notConfigured }
            if case .localNetworkPermissionRequired(let message) = nativeError {
                return .localNetworkPermissionRequired(message)
            }
            if case .rejected(let message) = nativeError {
                return .authenticationRejected(message)
            }
            if case .invalidConfiguration(let message) = nativeError {
                return .permanent(message)
            }
            if case .invalidResponse(let message) = nativeError {
                return .permanent(message)
            }
            if case .keychain(let message) = nativeError {
                return .permanent(message)
            }
            return .serverError(nativeError.localizedDescription)
        }
        return .connectionFailed
    }

    enum BridgeError: LocalizedError {
        case notConfigured
        case connectionFailed
        case commandNotConfirmed
        case localNetworkPermissionRequired(String)
        case authenticationRejected(String)
        case permanent(String)
        case serverError(String)

        var recoveryAction: HomeAssistantRecoveryAction {
            switch self {
            case .localNetworkPermissionRequired: .openSystemSettings
            case .authenticationRejected, .permanent, .notConfigured: .reconfigure
            case .connectionFailed, .commandNotConfirmed, .serverError: .retry
            }
        }

        var errorDescription: String? {
            switch self {
            case .notConfigured: L10n.homeAssistantNotConfigured
            case .connectionFailed: L10n.homeAssistantBridgeUnavailable
            case .commandNotConfirmed: L10n.homeAssistantCommandNotConfirmed
            case .localNetworkPermissionRequired(let message),
                 .authenticationRejected(let message),
                 .permanent(let message),
                 .serverError(let message): message
            }
        }
    }
}

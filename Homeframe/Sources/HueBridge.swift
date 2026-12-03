import CryptoKit
import Foundation
import Security

struct HueBridgeScene: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let groupID: String?
    let groupType: String?
    let roomName: String?
    let accents: [SceneAccent]

    enum CodingKeys: String, CodingKey {
        case id, name, accents
        case groupID = "group_id"
        case groupType = "group_type"
        case roomName = "room_name"
    }

    var accent: SceneAccent { accents.first ?? SceneAccent.fallback(named: name) }
}

struct HueSceneSnapshot: Codable, Equatable {
    enum Status: String, Codable { case verified }
    let status: Status
    let scenes: [HueBridgeScene]
}

struct HueRefreshGeneration: Equatable {
    private(set) var current = 0

    mutating func begin() -> Int {
        current += 1
        return current
    }

    func accepts(_ generation: Int) -> Bool { generation == current }
}

enum HueRefreshFailureDisposition: Equatable {
    case retry(attempt: Int)
    case stale
    case failed
}

enum HueRefreshPolicy {
    static let maximumRetryAttempts = 3

    static func disposition(
        for error: HueBridgeError,
        completedRetryAttempts: Int,
        hasVerifiedCache: Bool
    ) -> HueRefreshFailureDisposition {
        guard error.isTransient else { return .failed }
        if completedRetryAttempts < maximumRetryAttempts {
            return .retry(attempt: completedRetryAttempts + 1)
        }
        return hasVerifiedCache ? .stale : .failed
    }
}

enum HueBridgeConnectionState: Equatable {
    case notConnected
    case discovering
    case ready
    case retrying(String, attempt: Int)
    case stale(String)
    case needsLinkButton
    case failed(String)
}

private struct StoredHueEndpoint: Codable, Equatable {
    let host: String
    let port: Int
    let applicationKey: String
    var certificateSHA256: String?

    enum CodingKeys: String, CodingKey {
        case host, port
        case applicationKey = "application_key"
        case certificateSHA256 = "certificate_sha256"
    }

    func validated() throws -> Self {
        guard host.hasSuffix(".local"), host.count <= 255,
              (1...65_535).contains(port),
              !applicationKey.isEmpty,
              applicationKey.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else {
            throw HueBridgeError.permanent("Philips Hue Bridge credentials are invalid.")
        }
        if let fingerprint = certificateSHA256,
           fingerprint.range(of: "^[a-fA-F0-9]{64}$", options: .regularExpression) == nil {
            throw HueBridgeError.permanent("Philips Hue Bridge credentials are invalid.")
        }
        return self
    }
}

private final class HueTrustDelegate: NSObject, URLSessionDelegate {
    let expectedFingerprint: String?
    private(set) var observedFingerprint: String?
    private(set) var trustError: HueBridgeError?

    init(expectedFingerprint: String?) {
        self.expectedFingerprint = expectedFingerprint?.lowercased()
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let certificates = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let certificate = certificates.first else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        let data = SecCertificateCopyData(certificate) as Data
        let fingerprint = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        observedFingerprint = fingerprint
        if let expectedFingerprint, expectedFingerprint != fingerprint {
            trustError = .certificate("Philips Hue Bridge identity changed; reconnect it before using scenes.")
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

private enum NativeHueTransport {
    static var isConfigured: Bool {
        hasApplicationConfiguration
    }

    static var hasApplicationConfiguration: Bool {
        ((try? IntegrationKeychain.data(.philipsHue)) ?? nil) != nil
    }

    static func scenes() throws -> HueSceneSnapshot {
        let endpoint = try loadPinnedEndpoint()
        return try scenes(endpoint: endpoint)
    }

    static func pair(host: String, port: Int) throws -> HueSceneSnapshot {
        let placeholder = StoredHueEndpoint(host: host, port: port, applicationKey: "candidate", certificateSHA256: nil)
        _ = try placeholder.validated()
        let previous = try? loadStoredEndpoint()
        let (response, fingerprint) = try request(
            endpoint: placeholder,
            path: "/api",
            method: "POST",
            payload: ["devicetype": "homeframe#mac"],
            credentialed: false,
            expectedFingerprint: nil
        )
        guard let items = response as? [[String: Any]],
              let first = items.first else {
            throw HueBridgeError.permanent("Philips Hue Bridge returned an invalid pairing response.")
        }
        if let error = first["error"] as? [String: Any] { try raiseEmbeddedError(["errors": [error]]) }
        guard let success = first["success"] as? [String: Any],
              let key = success["username"] as? String,
              !key.isEmpty,
              let fingerprint else {
            throw HueBridgeError.permanent("Philips Hue Bridge rejected pairing.")
        }
        let candidate = try StoredHueEndpoint(
            host: host,
            port: port,
            applicationKey: key,
            certificateSHA256: fingerprint
        ).validated()
        do {
            let snapshot = try scenes(endpoint: candidate)
            try store(candidate)
            if let previous, previous != candidate { revokeBestEffort(previous) }
            return snapshot
        } catch {
            revokeBestEffort(candidate)
            throw error
        }
    }

    /// Imports a legacy application key without weakening the replacement
    /// transaction: the candidate certificate and complete scene snapshot are
    /// verified before the application-owned Keychain record changes.
    static func importLegacy(host: String, port: Int, applicationKey: String) throws -> HueSceneSnapshot {
        let unpinned = try StoredHueEndpoint(
            host: host,
            port: port,
            applicationKey: applicationKey,
            certificateSHA256: nil
        ).validated()
        let candidate = try endpointWithObservedFingerprint(unpinned)
        let snapshot = try scenes(endpoint: candidate)
        try store(candidate)
        return snapshot
    }

    /// Imports the exact application-owned Hue record after revalidating its
    /// schema, pinned bridge identity and a complete scene snapshot. A failed
    /// candidate never replaces this device's current endpoint.
    static func importCredentialData(_ encoded: Data) throws -> HueSceneSnapshot {
        let decoded: StoredHueEndpoint
        do {
            decoded = try JSONDecoder().decode(StoredHueEndpoint.self, from: encoded).validated()
        } catch let error as HueBridgeError {
            throw error
        } catch {
            throw HueBridgeError.permanent("Philips Hue Bridge credentials are invalid.")
        }
        let candidate = try endpointWithObservedFingerprint(decoded)
        let snapshot = try scenes(endpoint: candidate)
        try store(candidate)
        return snapshot
    }

    static func activate(sceneID: String) throws {
        guard !sceneID.isEmpty else { throw HueBridgeError.permanent("Philips Hue scene ID is invalid.") }
        let endpoint = try loadPinnedEndpoint()
        _ = try request(
            endpoint: endpoint,
            path: "/clip/v2/resource/scene/\(sceneID)",
            method: "PUT",
            payload: ["recall": ["action": "active"]],
            credentialed: true,
            expectedFingerprint: endpoint.certificateSHA256
        )
    }

    private static func scenes(endpoint: StoredHueEndpoint) throws -> HueSceneSnapshot {
        let rooms = try resource(
            endpoint: endpoint,
            path: "/clip/v2/resource/room",
            name: "room"
        )
        let zones = try resource(
            endpoint: endpoint,
            path: "/clip/v2/resource/zone",
            name: "zone"
        )
        let sceneItems = try resource(
            endpoint: endpoint,
            path: "/clip/v2/resource/scene",
            name: "scene"
        )
        var groupNames: [String: String] = [:]
        for (type, items) in [("room", rooms), ("zone", zones)] {
            for item in items {
                guard let id = item["id"] as? String, !id.isEmpty,
                      let metadata = item["metadata"] as? [String: Any],
                      let name = metadata["name"] as? String, !name.isEmpty,
                      groupNames["\(type):\(id)"] == nil else {
                    throw HueBridgeError.permanent("Philips Hue Bridge returned invalid \(type) data.")
                }
                groupNames["\(type):\(id)"] = name
            }
        }
        var seen = Set<String>()
        var scenes: [HueBridgeScene] = []
        for item in sceneItems {
            guard let id = item["id"] as? String, !id.isEmpty, seen.insert(id).inserted,
                  let metadata = item["metadata"] as? [String: Any],
                  let name = metadata["name"] as? String, !name.isEmpty,
                  let group = item["group"] as? [String: Any],
                  let groupID = group["rid"] as? String,
                  let groupType = group["rtype"] as? String,
                  ["room", "zone"].contains(groupType),
                  let roomName = groupNames["\(groupType):\(groupID)"],
                  let actions = item["actions"] as? [[String: Any]] else {
                throw HueBridgeError.permanent("Philips Hue Bridge returned invalid scene data.")
            }
            let accents = actions.compactMap { accent($0["action"] as? [String: Any]) }
            scenes.append(HueBridgeScene(
                id: id,
                name: name,
                groupID: groupID,
                groupType: groupType,
                roomName: roomName,
                accents: accents
            ))
        }
        return HueSceneSnapshot(
            status: .verified,
            scenes: scenes.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        )
    }

    private static func resource(
        endpoint: StoredHueEndpoint,
        path: String,
        name: String
    ) throws -> [[String: Any]] {
        let (response, _) = try request(
            endpoint: endpoint,
            path: path,
            method: "GET",
            payload: nil,
            credentialed: true,
            expectedFingerprint: endpoint.certificateSHA256
        )
        guard let object = response as? [String: Any],
              let data = object["data"] as? [[String: Any]] else {
            throw HueBridgeError.permanent("Philips Hue Bridge returned invalid \(name) data.")
        }
        return data
    }

    private static func request(
        endpoint: StoredHueEndpoint,
        path: String,
        method: String,
        payload: [String: Any]?,
        credentialed: Bool,
        expectedFingerprint: String?,
        expectsJSON: Bool = true
    ) throws -> (Any, String?) {
        _ = try endpoint.validated()
        var components = URLComponents()
        components.scheme = "https"
        components.host = endpoint.host
        components.port = endpoint.port
        components.path = path
        guard let url = components.url else { throw HueBridgeError.permanent("Philips Hue endpoint is invalid.") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if credentialed { request.setValue(endpoint.applicationKey, forHTTPHeaderField: "hue-application-key") }
        if let payload { request.httpBody = try JSONSerialization.data(withJSONObject: payload) }

        let delegate = HueTrustDelegate(expectedFingerprint: expectedFingerprint)
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try BlockingNetwork.data(for: request, session: session, timeout: 12)
            if let trustError = delegate.trustError { throw trustError }
            if [401, 403].contains(response.statusCode) {
                throw HueBridgeError.authentication("Philips Hue Bridge rejected the stored application key.")
            }
            if [408, 425, 429, 500, 502, 503, 504].contains(response.statusCode) {
                throw HueBridgeError.transient("Philips Hue Bridge temporarily returned HTTP \(response.statusCode).")
            }
            guard response.statusCode < 400 else {
                throw HueBridgeError.permanent("Philips Hue Bridge returned HTTP \(response.statusCode).")
            }
            let decoded: Any = !expectsJSON || data.isEmpty
                ? NSNull()
                : try JSONSerialization.jsonObject(with: data)
            if expectsJSON { try raiseEmbeddedError(decoded) }
            return (decoded, delegate.observedFingerprint)
        } catch let error as HueBridgeError {
            throw error
        } catch let error as NativeIntegrationError {
            if let trustError = delegate.trustError { throw trustError }
            throw HueBridgeError.transient(error.localizedDescription)
        } catch {
            throw HueBridgeError.permanent("Philips Hue Bridge returned malformed JSON.")
        }
    }

    private static func loadStoredEndpoint() throws -> StoredHueEndpoint {
        guard let data = try IntegrationKeychain.data(.philipsHue) else {
            throw HueBridgeError.permanent("Philips Hue Bridge is not connected.")
        }
        do {
            return try JSONDecoder().decode(StoredHueEndpoint.self, from: data).validated()
        }
        catch let error as HueBridgeError { throw error }
        catch { throw HueBridgeError.permanent("Philips Hue Bridge credentials are invalid.") }
    }

    private static func loadPinnedEndpoint() throws -> StoredHueEndpoint {
        var endpoint = try loadStoredEndpoint()
        if endpoint.certificateSHA256 == nil {
            endpoint = try endpointWithObservedFingerprint(endpoint)
            try store(endpoint)
        }
        return endpoint
    }

    private static func endpointWithObservedFingerprint(_ endpoint: StoredHueEndpoint) throws -> StoredHueEndpoint {
        guard endpoint.certificateSHA256 == nil else { return endpoint }
        let (_, fingerprint) = try request(
            endpoint: endpoint,
            path: "/",
            method: "GET",
            payload: nil,
            credentialed: false,
            expectedFingerprint: nil,
            expectsJSON: false
        )
        guard let fingerprint else {
            throw HueBridgeError.certificate("Could not verify Philips Hue Bridge identity.")
        }
        var pinned = endpoint
        pinned.certificateSHA256 = fingerprint
        return pinned
    }

    private static func store(_ endpoint: StoredHueEndpoint) throws {
        let previous: Data?
        do {
            previous = try IntegrationKeychain.data(.philipsHue)
        } catch {
            throw HueBridgeError.permanent("Could not read the current Philips Hue Bridge credentials.")
        }
        do {
            try IntegrationKeychain.store(JSONEncoder().encode(endpoint), in: .philipsHue)
            guard let verified = try IntegrationKeychain.data(.philipsHue),
                  try JSONDecoder().decode(StoredHueEndpoint.self, from: verified) == endpoint else {
                throw HueBridgeError.permanent("Could not verify the saved Philips Hue Bridge credentials.")
            }
        } catch {
            do {
                if let previous {
                    try IntegrationKeychain.store(previous, in: .philipsHue)
                } else {
                    try IntegrationKeychain.delete(.philipsHue)
                }
                guard try IntegrationKeychain.data(.philipsHue) == previous else {
                    throw HueBridgeError.permanent("The previous Philips Hue Bridge credentials were not restored.")
                }
            } catch {
                throw HueBridgeError.permanent(
                    "Could not verify or restore the previous Philips Hue Bridge credentials. Reconnect it before restarting Homeframe."
                )
            }
            throw HueBridgeError.permanent("Could not save Philips Hue Bridge credentials.")
        }
    }

    private static func revokeBestEffort(_ endpoint: StoredHueEndpoint) {
        do {
            let pinned = try endpointWithObservedFingerprint(endpoint)
            _ = try request(
                endpoint: pinned,
                path: "/api/\(pinned.applicationKey)/config/whitelist/\(pinned.applicationKey)",
                method: "DELETE",
                payload: nil,
                credentialed: false,
                expectedFingerprint: pinned.certificateSHA256
            )
        } catch { }
    }

    private static func raiseEmbeddedError(_ payload: Any) throws {
        let errors: [[String: Any]]
        if let object = payload as? [String: Any], let values = object["errors"] as? [[String: Any]] {
            errors = values
        } else if let items = payload as? [[String: Any]] {
            errors = items.compactMap { $0["error"] as? [String: Any] }
        } else {
            return
        }
        guard let first = errors.first else { return }
        let type = (first["type"] as? NSNumber)?.intValue
        let description = first["description"] as? String
            ?? first["message"] as? String
            ?? "Philips Hue Bridge rejected the request."
        let normalized = "\(type.map(String.init) ?? "") \(description)".lowercased()
        if type == 101 { throw HueBridgeError.linkButtonRequired }
        if type == 1 || ["unauthor", "forbidden", "authentication", "application key"].contains(where: normalized.contains) {
            throw HueBridgeError.authentication("Philips Hue Bridge rejected the stored application key.")
        }
        throw HueBridgeError.permanent("Philips Hue Bridge rejected the request: \(description)")
    }

    private static func accent(_ action: [String: Any]?) -> SceneAccent? {
        guard let action else { return nil }
        let dimming = action["dimming"] as? [String: Any]
        let brightness = number(dimming?["brightness"]).map { $0 / 100 } ?? 0.9
        if let color = action["color"] as? [String: Any],
           let xy = color["xy"] as? [String: Any],
           let x = number(xy["x"]), let rawY = number(xy["y"]) {
            let y = max(rawY, 0.0001)
            let luminance = max(brightness, 0.12)
            let X = (luminance / y) * x
            let Z = (luminance / y) * max(1 - x - y, 0)
            let red = gamma(X * 1.656492 - luminance * 0.354851 - Z * 0.255038)
            let green = gamma(-X * 0.707196 + luminance * 1.655397 + Z * 0.036152)
            let blue = gamma(X * 0.051713 - luminance * 0.121364 + Z * 1.011530)
            let hsv = rgbToHSV(red: red, green: green, blue: blue)
            return SceneAccent(
                hue: hsv.hue,
                saturation: max(hsv.saturation, 0.28),
                brightness: min(max(hsv.value, 0.1), 1)
            )
        }
        if let temperature = action["color_temperature"] as? [String: Any],
           let mirek = number(temperature["mirek"]) {
            let warmth = min(max((mirek - 153) / 347, 0), 1)
            return SceneAccent(
                hue: 0.58 - 0.49 * warmth,
                saturation: 0.32 + 0.28 * warmth,
                brightness: 0.94
            )
        }
        return nil
    }

    private static func gamma(_ value: Double) -> Double {
        value <= 0.0031308 ? 12.92 * value : 1.055 * pow(max(value, 0), 1 / 2.4) - 0.055
    }

    private static func rgbToHSV(red: Double, green: Double, blue: Double) -> (hue: Double, saturation: Double, value: Double) {
        let maximum = max(red, green, blue)
        let minimum = min(red, green, blue)
        let delta = maximum - minimum
        let saturation = maximum == 0 ? 0 : delta / maximum
        guard delta != 0 else { return (0, saturation, maximum) }
        var hue: Double
        if maximum == red {
            hue = ((green - blue) / delta).truncatingRemainder(dividingBy: 6)
        } else if maximum == green {
            hue = (blue - red) / delta + 2
        } else {
            hue = (red - green) / delta + 4
        }
        hue /= 6
        if hue < 0 { hue += 1 }
        return (hue, saturation, maximum)
    }

    private static func number(_ value: Any?) -> Double? {
        guard !(value is Bool), let value = value as? NSNumber else { return nil }
        return value.doubleValue
    }
}

final class HueBridgeClient: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var discoveryCompletion: ((Result<(host: String, port: Int), Error>) -> Void)?
    private var resolvingServices: [NetService] = []

    override init() {
        super.init()
        browser.delegate = self
    }

    static var isConfigured: Bool { NativeHueTransport.isConfigured }
    static var hasApplicationConfiguration: Bool { NativeHueTransport.hasApplicationConfiguration }

    static func importLegacy(host: String, port: Int, applicationKey: String) throws -> HueSceneSnapshot {
        try NativeHueTransport.importLegacy(host: host, port: port, applicationKey: applicationKey)
    }

    static func importCredentialData(_ encoded: Data) throws -> HueSceneSnapshot {
        try NativeHueTransport.importCredentialData(encoded)
    }

    func refresh(completion: @escaping (Result<HueSceneSnapshot, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do { completion(.success(try NativeHueTransport.scenes())) }
            catch { completion(.failure(HueBridgeError.from(error))) }
        }
    }

    func pair(completion: @escaping (Result<HueSceneSnapshot, Error>) -> Void) {
        discoverEndpoint { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error): completion(.failure(error))
            case .success(let endpoint): self.pair(endpoint: endpoint, retriesRemaining: 25, completion: completion)
            }
        }
    }

    private func pair(
        endpoint: (host: String, port: Int),
        retriesRemaining: Int,
        completion: @escaping (Result<HueSceneSnapshot, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                completion(.success(try NativeHueTransport.pair(host: endpoint.host, port: endpoint.port)))
            } catch let error as HueBridgeError where error == .linkButtonRequired && retriesRemaining > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    self.pair(endpoint: endpoint, retriesRemaining: retriesRemaining - 1, completion: completion)
                }
            } catch {
                completion(.failure(HueBridgeError.from(error)))
            }
        }
    }

    func activate(_ scene: HueBridgeScene, completion: @escaping (Result<Void, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try NativeHueTransport.activate(sceneID: scene.id)
                completion(.success(()))
            } catch {
                completion(.failure(HueBridgeError.from(error)))
            }
        }
    }

    private func discoverEndpoint(completion: @escaping (Result<(host: String, port: Int), Error>) -> Void) {
        discoveryCompletion = completion
        browser.searchForServices(ofType: "_hue._tcp.", inDomain: "local.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, let completion = self.discoveryCompletion else { return }
            self.stopDiscovery()
            completion(.failure(HueBridgeError.notFound))
        }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        resolvingServices.append(service)
        service.delegate = self
        service.resolve(withTimeout: 5)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard let host = sender.hostName?.trimmingCharacters(in: CharacterSet(charactersIn: ".")),
              sender.port > 0,
              let completion = discoveryCompletion else { return }
        stopDiscovery()
        completion(.success((host, sender.port)))
    }

    private func stopDiscovery() {
        browser.stop()
        resolvingServices.removeAll()
        discoveryCompletion = nil
    }
}

enum HueBridgeError: LocalizedError, Equatable {
    case notFound
    case linkButtonRequired
    case transient(String)
    case authentication(String)
    case certificate(String)
    case permanent(String)

    var isTransient: Bool {
        if case .transient = self { return true }
        return false
    }

    static func from(_ error: Error) -> HueBridgeError {
        if let hueError = error as? HueBridgeError { return hueError }
        if error is DecodingError {
            return .permanent("Philips Hue Bridge returned an invalid response.")
        }
        if error is NativeIntegrationError {
            return .transient(error.localizedDescription)
        }
        return fromBridgeMessage(error.localizedDescription)
    }

    static func fromBridgeMessage(_ message: String?) -> HueBridgeError {
        let message = message ?? "Philips Hue Bridge is unavailable on the local network."
        let userMessage = strippingBridgeErrorType(from: message)
        if message.contains("HueLinkButtonRequired") || message.localizedCaseInsensitiveContains("physical button") {
            return .linkButtonRequired
        }
        if message.contains("HueAuthenticationError") { return .authentication(userMessage) }
        if message.contains("HueCertificateError") { return .certificate(userMessage) }
        if message.contains("HueTransientError") { return .transient(userMessage) }
        if message.contains("HuePermanentError")
            || message.contains("HueNotConnectedError")
            || message.localizedCaseInsensitiveContains("not connected") {
            return .permanent(userMessage)
        }
        if message.localizedCaseInsensitiveContains("unavailable") { return .transient(userMessage) }
        return .permanent(userMessage)
    }

    private static func strippingBridgeErrorType(from message: String) -> String {
        guard let separator = message.firstIndex(of: ":") else { return message }
        let typeName = String(message[..<separator])
        guard typeName.hasPrefix("Hue"), typeName.hasSuffix("Error") else { return message }
        let value = String(message[message.index(after: separator)...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? message : value
    }

    var errorDescription: String? {
        switch self {
        case .notFound: "Philips Hue Bridge was not found on the local network."
        case .linkButtonRequired: "Press the button on Philips Hue Bridge, then connect again."
        case .transient(let message), .authentication(let message),
             .certificate(let message), .permanent(let message): message
        }
    }
}

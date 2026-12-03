import CryptoKit
import Darwin
import Foundation
import Network
import Security

enum NativeIntegrationError: LocalizedError {
    case notConfigured(String)
    case keychain(String)
    case invalidConfiguration(String)
    case transport(String)
    case invalidResponse(String)
    case rejected(String)
    case localNetworkPermissionRequired(String)
    case staleSession

    var errorDescription: String? {
        switch self {
        case .notConfigured(let message), .keychain(let message),
             .invalidConfiguration(let message), .transport(let message),
             .invalidResponse(let message), .rejected(let message),
             .localNetworkPermissionRequired(let message): message
        case .staleSession: L10n.homeAssistantDataStale
        }
    }
}

/// Maps an HTTP status to the user-visible failure category without exposing
/// response bodies or credentials. Authentication, retryable transport and
/// permanent protocol failures are intentionally distinct: the UI must never
/// describe all three as a generic rejection.
enum HomeAssistantHTTPResponsePolicy {
    enum Operation {
        case read
        case command

        var expectedStatus: Range<Int> {
            switch self {
            case .read: 200..<201
            case .command: 200..<300
            }
        }
    }

    static func validate(statusCode: Int, operation: Operation) throws {
        guard !operation.expectedStatus.contains(statusCode) else { return }
        if [401, 403].contains(statusCode) {
            throw NativeIntegrationError.rejected(
                "Home Assistant rejected the access token. Create a new long-lived access token and try again."
            )
        }
        if [408, 425, 429, 500, 502, 503, 504].contains(statusCode) {
            throw NativeIntegrationError.transport(
                "Home Assistant is temporarily unavailable (HTTP \(statusCode)). The current configuration was kept."
            )
        }
        throw NativeIntegrationError.invalidResponse(
            "Home Assistant returned an unexpected HTTP \(statusCode) response. The current configuration was kept."
        )
    }
}

enum HomeAssistantRequestURL {
    static func build(baseURL: URL, path: String) throws -> URL {
        guard !path.isEmpty, !path.hasPrefix("/") else {
            throw NativeIntegrationError.invalidConfiguration("The Home Assistant request path is invalid.")
        }
        var url = baseURL
        for component in path.split(separator: "/") {
            url.appendPathComponent(String(component))
        }
        // Home Assistant's API root is `/api/`; `/api` is a different route
        // and returns 404. Preserve an explicitly requested trailing slash.
        if path.hasSuffix("/"), !url.path.hasSuffix("/") {
            url.appendPathComponent("")
        }
        return url
    }
}

enum LocalNetworkAuthorizationState: Equatable {
    case undetermined
    case allowed
    case denied
}

enum LocalNetworkAuthorizationFailure {
    static func isPolicyDenied(_ error: NWError) -> Bool {
        switch error {
        case .dns(let code):
            code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied)
        case .posix(let code):
            code == .EACCES || code == .EPERM
        case .tls, .wifiAware:
            false
        @unknown default:
            false
        }
    }
}

enum NativeNetworkFailure {
    static func transportError(
        _ error: Error,
        channel: String,
        authorizationState: LocalNetworkAuthorizationState = LocalNetworkAuthorizationRequester.shared.authorizationState
    ) -> NativeIntegrationError {
        let code = URLError.Code(rawValue: (error as NSError).code)
        // `notConnectedToInternet` is an ambiguous URLSession transport code.
        // It is also emitted for a transient route loss while another local
        // socket remains healthy. Only Bonjour's explicit policy-denied state
        // owns the Local Network permission recovery UI.
        if authorizationState == .denied {
            return .localNetworkPermissionRequired(
                "Homeframe cannot reach the local network over \(channel). Check System Settings → Privacy & Security → Local Network and allow Homeframe."
            )
        }
        if (error as NSError).domain == NSURLErrorDomain,
           [.cannotConnectToHost, .cannotFindHost, .networkConnectionLost].contains(code) {
            return .transport("Home Assistant is temporarily unreachable over \(channel).")
        }
        return .transport("The local smart-home \(channel) is unavailable.")
    }
}

/// There is no API that grants local-network access. Starting a Bonjour
/// browser is Apple's user-consent boundary: macOS presents the standard
/// Homeframe permission sheet, and `.ready` means the user allowed browsing.
/// Keep the browser alive while permission is undecided/denied so changing the
/// system setting can recover without relaunching the app.
final class LocalNetworkAuthorizationRequester {
    static let shared = LocalNetworkAuthorizationRequester()

    private let queue = DispatchQueue(label: "dev.pavlo.homeframe.local-network-permission")
    private let stateLock = NSLock()
    private var storedAuthorizationState: LocalNetworkAuthorizationState = .undetermined
    private var browser: NWBrowser?
    private var onAuthorized: (() -> Void)?

    var authorizationState: LocalNetworkAuthorizationState {
        stateLock.lock()
        defer { stateLock.unlock() }
        return storedAuthorizationState
    }

    func request(onAuthorized: @escaping () -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            self.onAuthorized = onAuthorized
            guard self.browser == nil else { return }

            let browser = NWBrowser(
                for: .bonjour(type: "_home-assistant._tcp", domain: "local."),
                using: .tcp
            )
            self.browser = browser
            browser.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.setAuthorizationState(.allowed)
                    let completion = self.onAuthorized
                    self.onAuthorized = nil
                    if let completion { DispatchQueue.main.async(execute: completion) }
                case .waiting(let error):
                    if LocalNetworkAuthorizationFailure.isPolicyDenied(error) {
                        self.setAuthorizationState(.denied)
                    }
                case .failed(let error):
                    self.setAuthorizationState(
                        LocalNetworkAuthorizationFailure.isPolicyDenied(error) ? .denied : .undetermined
                    )
                    self.browser?.cancel()
                    self.browser = nil
                case .setup, .cancelled:
                    break
                @unknown default:
                    break
                }
            }
            browser.start(queue: self.queue)
        }
    }

    private func setAuthorizationState(_ state: LocalNetworkAuthorizationState) {
        stateLock.lock()
        storedAuthorizationState = state
        stateLock.unlock()
    }
}

/// Serializes Home Assistant reconfiguration with reads and mutations. A
/// command can therefore never load one generation and be sent after another
/// generation has become authoritative.
enum HomeAssistantConfigurationLease {
    private static let lock = NSLock()

    static func withLock<T>(_ operation: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try operation()
    }
}

/// Exhaustive application-owned credential records. Runtime callers cannot
/// construct an arbitrary service/account pair, which makes accidentally
/// querying the former CLI login-Keychain namespace a compile-time error.
enum ApplicationCredentialRecord: CaseIterable {
    case homeAssistant
    case philipsHue

    var service: String {
        switch self {
        case .homeAssistant: "dev.pavlo.homeframe.integrations"
        case .philipsHue: "homeframe-hue-bridge"
        }
    }

    var account: String {
        switch self {
        // v1 was created before the app declared its Keychain access group.
        // Querying it can require a login-Keychain authorization dialog. v2
        // belongs exclusively to the signed Homeframe application group.
        case .homeAssistant: "home-assistant-v2"
        case .philipsHue: "endpoint"
        }
    }
}

/// One Keychain boundary shared by the native Home Assistant and Hue clients.
/// Secrets are returned only as `Data` and are never interpolated into errors,
/// logs, defaults or repository files.
enum IntegrationKeychain {
    private static func failure(_ operation: String, status: OSStatus) -> NativeIntegrationError {
        let detail = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
        return .keychain("\(operation) failed: \(detail) (\(status)).")
    }

    static func data(_ record: ApplicationCredentialRecord) throws -> Data? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: record.service,
            kSecAttrAccount: record.account,
            kSecMatchLimit: kSecMatchLimitOne,
            kSecReturnData: true,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let value = result as? Data else {
            throw failure("Reading the Homeframe Keychain record", status: status)
        }
        return value
    }

    static func store(_ data: Data, in record: ApplicationCredentialRecord) throws {
        let identity: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: record.service,
            kSecAttrAccount: record.account,
        ]
        let updateStatus = SecItemUpdate(
            identity as CFDictionary,
            [kSecValueData: data] as CFDictionary
        )
        if updateStatus == errSecSuccess { return }
        guard updateStatus == errSecItemNotFound else {
            throw failure("Updating the Homeframe Keychain record", status: updateStatus)
        }
        var insertion = identity
        insertion[kSecValueData] = data
        insertion[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let insertStatus = SecItemAdd(insertion as CFDictionary, nil)
        guard insertStatus == errSecSuccess else {
            throw failure("Saving the Homeframe Keychain record", status: insertStatus)
        }
    }

    static func delete(_ record: ApplicationCredentialRecord) throws {
        let identity: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: record.service,
            kSecAttrAccount: record.account,
        ]
        let status = SecItemDelete(identity as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw failure("Deleting the Homeframe Keychain record", status: status)
        }
    }
}

enum CredentialTransferProvider: String, Codable, CaseIterable, Hashable {
    case homeAssistant
    case philipsHue

    var displayName: String {
        switch self {
        case .homeAssistant: "Home Assistant"
        case .philipsHue: "Philips Hue"
        }
    }
}

/// A deliberately narrow, expiring bridge between signed Homeframe installs.
/// Runtime credentials remain device-only; only this explicit transfer record
/// is synchronizable through the user's end-to-end encrypted iCloud Keychain.
struct CredentialTransferEnvelope: Codable, Equatable {
    static let currentVersion = 1
    static let maximumLifetime: TimeInterval = 60 * 60
    static let maximumClockSkew: TimeInterval = 5 * 60
    static let maximumCredentialSize = 16_384

    let version: Int
    let identifier: String
    let createdAt: Date
    let expiresAt: Date
    let homeAssistant: Data?
    let philipsHue: Data?

    init(
        identifier: String = UUID().uuidString.lowercased(),
        createdAt: Date,
        expiresAt: Date,
        homeAssistant: Data?,
        philipsHue: Data?
    ) {
        self.version = Self.currentVersion
        self.identifier = identifier
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.homeAssistant = homeAssistant
        self.philipsHue = philipsHue
    }

    var providers: Set<CredentialTransferProvider> {
        var result: Set<CredentialTransferProvider> = []
        if homeAssistant != nil { result.insert(.homeAssistant) }
        if philipsHue != nil { result.insert(.philipsHue) }
        return result
    }

    func validated(now: Date) throws -> Self {
        guard expiresAt > now else { throw CredentialTransferError.expired }
        guard version == Self.currentVersion,
              UUID(uuidString: identifier) != nil,
              createdAt <= now.addingTimeInterval(Self.maximumClockSkew),
              expiresAt.timeIntervalSince(createdAt) > 0,
              expiresAt.timeIntervalSince(createdAt) <= Self.maximumLifetime,
              !providers.isEmpty else {
            throw CredentialTransferError.invalidPackage
        }
        for value in [homeAssistant, philipsHue].compactMap({ $0 }) {
            guard !value.isEmpty, value.count <= Self.maximumCredentialSize else {
                throw CredentialTransferError.invalidPackage
            }
        }
        return self
    }
}

enum CredentialTransferError: LocalizedError, Equatable {
    case noCredentials
    case noPackage
    case invalidPackage
    case expired
    case keychain(String)

    var errorDescription: String? {
        switch self {
        case .noCredentials:
            return "Connect Home Assistant or Philips Hue on this Mac before preparing a transfer."
        case .noPackage:
            return "No credential transfer is available yet. Prepare one in Homeframe on your Mac, then try again."
        case .invalidPackage:
            return "The credential transfer is invalid. Prepare a new transfer on your Mac."
        case .expired:
            return "The credential transfer expired. Prepare a new transfer on your Mac."
        case .keychain(let message):
            return message
        }
    }
}

enum CredentialTransferKeychain {
    private static let service = "dev.pavlo.homeframe.credential-transfer"
    private static let account = "iphone-bootstrap-v1"

    private static var identity: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecAttrSynchronizable: kCFBooleanTrue as Any,
        ]
    }

    private static func failure(_ operation: String, status: OSStatus) -> CredentialTransferError {
        let detail = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
        return .keychain("\(operation) failed: \(detail) (\(status)).")
    }

    static func data() throws -> Data? {
        var query = identity
        query[kSecMatchLimit] = kSecMatchLimitOne
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let value = result as? Data else {
            throw failure("Reading the Homeframe transfer", status: status)
        }
        return value
    }

    static func store(_ data: Data) throws {
        let previous = try self.data()
        let updateStatus = SecItemUpdate(
            identity as CFDictionary,
            [kSecValueData: data] as CFDictionary
        )
        if updateStatus != errSecSuccess {
            guard updateStatus == errSecItemNotFound else {
                throw failure("Updating the Homeframe transfer", status: updateStatus)
            }
            var insertion = identity
            insertion[kSecValueData] = data
            insertion[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
            let insertStatus = SecItemAdd(insertion as CFDictionary, nil)
            guard insertStatus == errSecSuccess else {
                throw failure("Saving the Homeframe transfer", status: insertStatus)
            }
        }
        guard try self.data() == data else {
            if let previous {
                _ = SecItemUpdate(identity as CFDictionary, [kSecValueData: previous] as CFDictionary)
            } else {
                _ = SecItemDelete(identity as CFDictionary)
            }
            throw CredentialTransferError.keychain("Homeframe could not verify the saved transfer package.")
        }
    }

    static func delete() throws {
        let status = SecItemDelete(identity as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw failure("Deleting the Homeframe transfer", status: status)
        }
    }
}

struct CredentialTransferImportResult: Equatable {
    let imported: Set<CredentialTransferProvider>
    let failures: [CredentialTransferProvider: String]
    let homeAssistantEndpoint: String?
    let hueSnapshot: HueSceneSnapshot?
    let cleanupFailure: String?

    var isComplete: Bool { failures.isEmpty && !imported.isEmpty }
}

enum CredentialTransferState: Equatable {
    case idle
    case preparing
    case ready(expiresAt: Date, providers: Set<CredentialTransferProvider>)
    case importing
    case imported(Set<CredentialTransferProvider>)
    case partial(imported: Set<CredentialTransferProvider>, failed: Set<CredentialTransferProvider>)
    case failed(String)
}

enum CredentialTransferService {
    static func prepare(now: Date = Date()) throws -> CredentialTransferEnvelope {
        let homeAssistant = try IntegrationKeychain.data(.homeAssistant)
        let philipsHue = try IntegrationKeychain.data(.philipsHue)
        guard homeAssistant != nil || philipsHue != nil else {
            throw CredentialTransferError.noCredentials
        }
        let envelope = try CredentialTransferEnvelope(
            createdAt: now,
            expiresAt: now.addingTimeInterval(CredentialTransferEnvelope.maximumLifetime),
            homeAssistant: homeAssistant,
            philipsHue: philipsHue
        ).validated(now: now)
        let encoded = try JSONEncoder().encode(envelope)
        try CredentialTransferKeychain.store(encoded)
        return envelope
    }

    static func available(now: Date = Date()) throws -> CredentialTransferEnvelope {
        guard let encoded = try CredentialTransferKeychain.data() else {
            throw CredentialTransferError.noPackage
        }
        let envelope: CredentialTransferEnvelope
        do {
            envelope = try JSONDecoder().decode(CredentialTransferEnvelope.self, from: encoded)
        } catch {
            throw CredentialTransferError.invalidPackage
        }
        guard envelope.expiresAt > now else { throw CredentialTransferError.expired }
        return try envelope.validated(now: now)
    }

    static func importAvailable(now: Date = Date()) throws -> CredentialTransferImportResult {
        let envelope = try available(now: now)
        var imported: Set<CredentialTransferProvider> = []
        var failures: [CredentialTransferProvider: String] = [:]
        var endpoint: String?
        var hueSnapshot: HueSceneSnapshot?

        if let raw = envelope.homeAssistant {
            do {
                endpoint = try HomeAssistantBridge.importCredentialData(raw)
                imported.insert(.homeAssistant)
            } catch {
                failures[.homeAssistant] = error.localizedDescription
            }
        }
        if let raw = envelope.philipsHue {
            do {
                hueSnapshot = try HueBridgeClient.importCredentialData(raw)
                imported.insert(.philipsHue)
            } catch {
                failures[.philipsHue] = error.localizedDescription
            }
        }

        var cleanupFailure: String?
        if failures.isEmpty, !imported.isEmpty {
            do {
                try CredentialTransferKeychain.delete()
            } catch {
                // Provider commits have already succeeded. Preserve that
                // truth for the caller so it can refresh live state, while
                // surfacing that the expiring transfer still needs cleanup.
                cleanupFailure = error.localizedDescription
            }
        }
        return CredentialTransferImportResult(
            imported: imported,
            failures: failures,
            homeAssistantEndpoint: endpoint,
            hueSnapshot: hueSnapshot,
            cleanupFailure: cleanupFailure
        )
    }
}

struct NativeHomeAssistantConfiguration: Equatable {
    let baseURL: URL
    let token: String
    let generation: String

    static var hasApplicationConfiguration: Bool {
        ((try? IntegrationKeychain.data(.homeAssistant)) ?? nil) != nil
    }

    static func load() throws -> Self {
        guard let encoded = try IntegrationKeychain.data(.homeAssistant) else {
            throw NativeIntegrationError.notConfigured("Home Assistant is not configured in Homeframe.")
        }
        return try decode(encoded)
    }

    static func candidate(baseURL: String, token suppliedToken: String) throws -> Self {
        let trimmedToken = suppliedToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let token: String
        if trimmedToken.isEmpty,
           let encoded = try IntegrationKeychain.data(.homeAssistant) {
            token = try decode(encoded).token
        } else {
            token = trimmedToken
        }
        return try validated(
            url: baseURL,
            token: token,
            generation: UUID().uuidString.lowercased()
        )
    }

    static func importedCandidate(_ encoded: Data) throws -> Self {
        let source = try decode(encoded)
        return try validated(
            url: source.baseURL.absoluteString,
            token: source.token,
            generation: UUID().uuidString.lowercased()
        )
    }

    func persist() throws {
        let previous = try IntegrationKeychain.data(.homeAssistant)
        let data = try JSONSerialization.data(withJSONObject: [
            "base_url": baseURL.absoluteString,
            "token": token,
            "generation": generation,
        ])
        do {
            try IntegrationKeychain.store(data, in: .homeAssistant)
            guard let verified = try IntegrationKeychain.data(.homeAssistant),
                  try Self.decode(verified) == self else {
                throw NativeIntegrationError.keychain("Homeframe could not verify the saved Home Assistant configuration.")
            }
        } catch {
            do {
                if let previous {
                    try IntegrationKeychain.store(previous, in: .homeAssistant)
                } else {
                    try IntegrationKeychain.delete(.homeAssistant)
                }
                guard try IntegrationKeychain.data(.homeAssistant) == previous else {
                    throw NativeIntegrationError.keychain("The previous Home Assistant configuration was not restored.")
                }
            } catch {
                throw NativeIntegrationError.keychain(
                    "Homeframe could not verify or restore the previous Home Assistant configuration. Re-enter it before restarting the app."
                )
            }
            throw error
        }
    }

    static func applicationEndpoint() -> String? {
        guard let encoded = try? IntegrationKeychain.data(.homeAssistant) else { return nil }
        return try? decode(encoded).baseURL.absoluteString
    }

    private static func decode(_ encoded: Data) throws -> Self {
            guard let object = try JSONSerialization.jsonObject(with: encoded) as? [String: Any],
                  let url = object["base_url"] as? String,
                  let token = object["token"] as? String else {
                throw NativeIntegrationError.invalidConfiguration("The Home Assistant Keychain configuration is invalid.")
            }
            let generation = (object["generation"] as? String) ?? "application-v0"
            return try validated(url: url, token: token, generation: generation)
    }

    private static func validated(url: String, token: String, generation: String) throws -> Self {
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, token.utf8.count <= 8_192,
              !generation.isEmpty, generation.utf8.count <= 128,
              cleanURL.utf8.count <= 2_048,
              let parsed = URL(string: cleanURL),
              ["http", "https"].contains(parsed.scheme?.lowercased() ?? ""),
              parsed.host != nil,
              parsed.user == nil, parsed.password == nil,
              parsed.query == nil, parsed.fragment == nil else {
            throw NativeIntegrationError.invalidConfiguration("The Home Assistant Keychain configuration is invalid.")
        }
        return Self(baseURL: parsed, token: token, generation: generation)
    }

    var websocketURL: URL {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        components.scheme = components.scheme == "https" ? "wss" : "ws"
        let basePath = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = basePath + "/api/websocket"
        return components.url!
    }
}

enum NativeJSON {
    static func object(_ data: Data, context: String) throws -> [String: Any] {
        guard let value = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NativeIntegrationError.invalidResponse("\(context) returned an invalid response.")
        }
        return value
    }

    static func array(_ data: Data, context: String) throws -> [[String: Any]] {
        guard let value = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw NativeIntegrationError.invalidResponse("\(context) returned an invalid response.")
        }
        return value
    }
}

enum BlockingNetwork {
    static func data(
        for request: URLRequest,
        session: URLSession = .shared,
        timeout: TimeInterval = 12,
        maximumBytes: Int = 16 * 1_024 * 1_024
    ) throws -> (Data, HTTPURLResponse) {
        let semaphore = DispatchSemaphore(value: 0)
        var capturedData: Data?
        var capturedResponse: URLResponse?
        var capturedError: Error?
        let task = session.dataTask(with: request) { data, response, error in
            capturedData = data
            capturedResponse = response
            capturedError = error
            semaphore.signal()
        }
        task.resume()
        guard semaphore.wait(timeout: .now() + timeout) == .success else {
            task.cancel()
            throw NativeIntegrationError.transport("The local smart-home connection timed out.")
        }
        if let capturedError {
            throw NativeNetworkFailure.transportError(capturedError, channel: "connection")
        }
        guard let data = capturedData, let response = capturedResponse as? HTTPURLResponse else {
            throw NativeIntegrationError.invalidResponse("The local smart-home service returned no response.")
        }
        guard data.count <= maximumBytes else {
            throw NativeIntegrationError.invalidResponse("The local smart-home response was unexpectedly large.")
        }
        return (data, response)
    }
}

final class BlockingWebSocket {
    private let session: URLSession
    private let task: URLSessionWebSocketTask

    init(url: URL, session: URLSession? = nil) {
        self.session = session ?? URLSession(configuration: .ephemeral)
        task = self.session.webSocketTask(with: url)
        task.resume()
    }

    deinit {
        cancel()
    }

    func cancel() {
        task.cancel(with: .goingAway, reason: nil)
        session.invalidateAndCancel()
    }

    func send(_ object: [String: Any], timeout: TimeInterval = 10) throws {
        let data = try JSONSerialization.data(withJSONObject: object)
        guard let string = String(data: data, encoding: .utf8) else {
            throw NativeIntegrationError.invalidResponse("Could not encode a WebSocket request.")
        }
        let semaphore = DispatchSemaphore(value: 0)
        var capturedError: Error?
        task.send(.string(string)) { error in
            capturedError = error
            semaphore.signal()
        }
        guard semaphore.wait(timeout: .now() + timeout) == .success else {
            throw NativeIntegrationError.transport("The WebSocket request timed out.")
        }
        if let capturedError {
            throw NativeNetworkFailure.transportError(capturedError, channel: "WebSocket")
        }
    }

    func receive(timeout: TimeInterval? = 10) throws -> [String: Any] {
        let message = try receiveMessage { semaphore in
            if let timeout {
                guard semaphore.wait(timeout: .now() + timeout) == .success else {
                    throw NativeIntegrationError.transport("The WebSocket response timed out.")
                }
            } else {
                semaphore.wait()
            }
        }
        return try decode(message)
    }

    private func receiveMessage(
        waitUntilReady: (DispatchSemaphore) throws -> Void
    ) throws -> URLSessionWebSocketTask.Message {
        let semaphore = DispatchSemaphore(value: 0)
        var capturedResult: Result<URLSessionWebSocketTask.Message, Error>?
        task.receive { result in
            capturedResult = result
            semaphore.signal()
        }
        try waitUntilReady(semaphore)
        guard let result = capturedResult else {
            throw NativeIntegrationError.invalidResponse("The WebSocket returned no response.")
        }
        switch result {
        case .success(let message): return message
        case .failure(let error):
            throw NativeNetworkFailure.transportError(error, channel: "WebSocket")
        }
    }

    private func decode(_ message: URLSessionWebSocketTask.Message) throws -> [String: Any] {
        let payload: Data
        switch message {
        case .data(let data): payload = data
        case .string(let string): payload = Data(string.utf8)
        @unknown default:
            throw NativeIntegrationError.invalidResponse("The WebSocket returned an unsupported message.")
        }
        guard payload.count <= 4 * 1_024 * 1_024 else {
            throw NativeIntegrationError.invalidResponse("The WebSocket response was unexpectedly large.")
        }
        return try NativeJSON.object(payload, context: "The WebSocket")
    }
}

extension Array where Element == UInt8 {
    var sha256Hex: String {
        SHA256.hash(data: Data(self)).map { String(format: "%02x", $0) }.joined()
    }
}

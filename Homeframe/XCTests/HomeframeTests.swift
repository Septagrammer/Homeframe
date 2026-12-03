import Combine
import Darwin
import Network
import XCTest
@testable import Homeframe

final class HomeframeTests: XCTestCase {
    func testCompactDashboardUsesTwoEqualColumnsAtSupportedIPhoneWidths() {
        for width in [320.0, 375.0, 390.0, 430.0] {
            let columnCount = AdaptivePresentation.dashboardColumnCount(
                containerWidth: width,
                horizontalSizeClassIsCompact: true
            )
            let cardWidth = AdaptivePresentation.dashboardCardWidth(
                containerWidth: width,
                horizontalSizeClassIsCompact: true
            )
            let availableWidth = width - AdaptivePresentation.compactHorizontalMargin * 2

            XCTAssertEqual(columnCount, 2, "Expected two columns at an iPhone width of \(width) points")
            XCTAssertGreaterThanOrEqual(cardWidth, AdaptivePresentation.compactCardMinimumWidth)
            XCTAssertLessThanOrEqual(
                (cardWidth * Double(columnCount)) + AdaptivePresentation.compactCardSpacing,
                availableWidth
            )
        }
    }

    func testCompactDashboardFallsBackToOneColumnOnlyWhenTwoCardsCannotFit() {
        XCTAssertEqual(AdaptivePresentation.dashboardColumnCount(
            containerWidth: 300,
            horizontalSizeClassIsCompact: true
        ), 1)
    }

    func testStandardIPhoneCompactCardsAreWiderThanTheyAreTall() {
        XCTAssertEqual(AdaptivePresentation.compactCardHeight, 100)
        let cardWidth = AdaptivePresentation.dashboardCardWidth(
            containerWidth: 402,
            horizontalSizeClassIsCompact: true
        )

        XCTAssertLessThan(AdaptivePresentation.compactCardHeight, cardWidth)
    }

    func testRoomBrightnessValueCannotSplitNumberAndPercentSign() {
        XCTAssertGreaterThanOrEqual(AdaptivePresentation.roomBrightnessValueMinimumWidth, 40)
        XCTAssertEqual(AdaptivePresentation.roomBrightnessValueText(0), "0%")
        XCTAssertEqual(AdaptivePresentation.roomBrightnessValueText(99.5), "100%")
        XCTAssertEqual(AdaptivePresentation.roomBrightnessValueText(100), "100%")
        XCTAssertFalse(AdaptivePresentation.roomBrightnessValueText(100).contains(where: \Character.isWhitespace))
    }

    func testDenseCompactCardsYieldToAccessibilityAndCatalystLayouts() {
        XCTAssertTrue(AdaptivePresentation.usesCompactTwoColumnCards(
            isCatalyst: false,
            isAccessibilitySize: false
        ))
        XCTAssertFalse(AdaptivePresentation.usesCompactTwoColumnCards(
            isCatalyst: false,
            isAccessibilitySize: true
        ))
        XCTAssertFalse(AdaptivePresentation.usesCompactTwoColumnCards(
            isCatalyst: true,
            isAccessibilitySize: false
        ))
    }

    func testRegularDashboardRetainsDesktopCardSizingPolicy() {
        let columnCount = AdaptivePresentation.dashboardColumnCount(
            containerWidth: 1024,
            horizontalSizeClassIsCompact: false
        )

        XCTAssertGreaterThanOrEqual(columnCount, 2)
        XCTAssertGreaterThanOrEqual(AdaptivePresentation.dashboardCardWidth(
            containerWidth: 1024,
            horizontalSizeClassIsCompact: false
        ), AdaptivePresentation.cardMinimumWidth)
    }

    func testAutomatedTestRuntimeSuppressesEveryAutomaticIntegration() {
        XCTAssertTrue(AppRuntimeEnvironment.isAutomatedTest(environment: [
            "HOMEFRAME_AUTOMATED_TESTS": "1",
        ]))
        XCTAssertTrue(AppRuntimeEnvironment.isAutomatedTest(environment: [
            "XCTestConfigurationFilePath": "/tmp/Homeframe.xctestconfiguration",
        ]))
        XCTAssertEqual(IntegrationStartupPolicy.resolve(
            requestedAppleHome: true,
            requestedExternalIntegrations: true,
            isAutomatedTest: true
        ), IntegrationStartupPolicy(startAppleHome: false, startExternalIntegrations: false))
    }

    func testProductionRuntimeHonorsRequestedIntegrationStartup() {
        XCTAssertFalse(AppRuntimeEnvironment.isAutomatedTest(environment: [:]))
        XCTAssertEqual(IntegrationStartupPolicy.resolve(
            requestedAppleHome: true,
            requestedExternalIntegrations: false,
            isAutomatedTest: false
        ), IntegrationStartupPolicy(startAppleHome: true, startExternalIntegrations: false))
    }

    @MainActor
    func testAutomatedHomeStoreStartsSettledWithoutIntegrationConfiguration() {
        let store = HomeStore(
            startAppleHome: true,
            startExternalIntegrations: true,
            environment: ["HOMEFRAME_AUTOMATED_TESTS": "1"]
        )

        XCTAssertTrue(store.ready)
        XCTAssertTrue(store.appleHomeAuthorizationDetermined)
        XCTAssertTrue(store.homeAssistantInitialLoadSettled)
        XCTAssertFalse(store.appleHomeConnectionEnabled)
        XCTAssertNil(store.homeAssistantConfiguredEndpoint)
        XCTAssertFalse(store.hueBridgeHasStoredConfiguration)
    }

    func testQuietEventStreamHasNoApplicationDeadline() {
        XCTAssertNil(HomeAssistantEventReceivePolicy.applicationTimeout)
    }

    func testHomeAssistantMessageIDsNeverRepeatAcrossConcurrentSockets() {
        let allocator = HomeAssistantMessageIDAllocator(seed: 10_000)
        let lock = NSLock()
        var values: [Int] = []

        DispatchQueue.concurrentPerform(iterations: 2_000) { _ in
            let value = allocator.take()
            lock.lock()
            values.append(value)
            lock.unlock()
        }

        XCTAssertEqual(values.count, 2_000)
        XCTAssertEqual(Set(values).count, values.count)
        XCTAssertEqual(values.min(), 10_000)
        XCTAssertEqual(values.max(), 11_999)
    }

    func testPermissionAndConfigurationFailuresSuspendAutomaticRefreshes() {
        XCTAssertTrue(HomeAssistantAutomaticRefreshPolicy.allows(
            hasVisibleFailure: false,
            recoveryAction: .openSystemSettings
        ))
        XCTAssertFalse(HomeAssistantAutomaticRefreshPolicy.allows(
            hasVisibleFailure: true,
            recoveryAction: .openSystemSettings
        ))
        XCTAssertFalse(HomeAssistantAutomaticRefreshPolicy.allows(
            hasVisibleFailure: true,
            recoveryAction: .reconfigure
        ))
        XCTAssertTrue(HomeAssistantAutomaticRefreshPolicy.allows(
            hasVisibleFailure: true,
            recoveryAction: .retry
        ))
    }

    func testConfiguredIntegrationsRequestLocalNetworkPermission() {
        XCTAssertTrue(LocalNetworkPermissionRequestPolicy.shouldRequest(
            startsExternalIntegrations: true,
            homeAssistantConfigured: true,
            hueConfigured: false
        ))
        XCTAssertTrue(LocalNetworkPermissionRequestPolicy.shouldRequest(
            startsExternalIntegrations: true,
            homeAssistantConfigured: false,
            hueConfigured: true
        ))
        XCTAssertFalse(LocalNetworkPermissionRequestPolicy.shouldRequest(
            startsExternalIntegrations: true,
            homeAssistantConfigured: false,
            hueConfigured: false
        ))
        XCTAssertFalse(LocalNetworkPermissionRequestPolicy.shouldRequest(
            startsExternalIntegrations: false,
            homeAssistantConfigured: true,
            hueConfigured: true
        ))
    }

    func testLocalPermissionDenialStopsConnectionWaitWithoutTimeout() {
        XCTAssertTrue(HomeAssistantConnectionWaitPolicy.shouldWait(
            connected: false,
            localNetworkPermissionDenied: false,
            beforeDeadline: true
        ))
        XCTAssertFalse(HomeAssistantConnectionWaitPolicy.shouldWait(
            connected: false,
            localNetworkPermissionDenied: true,
            beforeDeadline: true
        ))
        XCTAssertFalse(HomeAssistantConnectionWaitPolicy.shouldWait(
            connected: true,
            localNetworkPermissionDenied: false,
            beforeDeadline: true
        ))
        XCTAssertFalse(HomeAssistantConnectionWaitPolicy.shouldWait(
            connected: false,
            localNetworkPermissionDenied: false,
            beforeDeadline: false
        ))
    }

    func testRuntimeKeychainBoundaryAllowsOnlyHomeframeOwnedRecords() {
        XCTAssertEqual(Set(ApplicationCredentialRecord.allCases.map(\.service)), Set([
            "dev.pavlo.homeframe.integrations",
            "homeframe-hue-bridge",
        ]))
        XCTAssertEqual(ApplicationCredentialRecord.homeAssistant.account, "home-assistant-v2")
        XCTAssertEqual(ApplicationCredentialRecord.philipsHue.account, "endpoint")
    }

    func testSelectionNeverMatchesTwoMissingProviderIdentifiers() {
        XCTAssertFalse(PhysicalDeviceSelectionResolver.matches(
            selectedAppleIDs: ["apple-a"],
            selectedHomeAssistantID: nil,
            currentAppleIDs: ["apple-b"],
            currentHomeAssistantID: nil
        ))
        XCTAssertTrue(PhysicalDeviceSelectionResolver.matches(
            selectedAppleIDs: ["apple-a"],
            selectedHomeAssistantID: nil,
            currentAppleIDs: ["apple-a", "apple-fragment"],
            currentHomeAssistantID: nil
        ))
        XCTAssertTrue(PhysicalDeviceSelectionResolver.matches(
            selectedAppleIDs: [],
            selectedHomeAssistantID: "ha-a",
            currentAppleIDs: [],
            currentHomeAssistantID: "ha-a"
        ))
    }

    func testVerifiedTopologyIsScopedAndMigratesPhysicalGroupsAtomically() {
        let suite = "HomeframeTests.topology.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let curtain = "00000000-0000-0000-0000-000000000010"
        let window = "00000000-0000-0000-0000-000000000011"
        defaults.set([
            curtain: "old-curtain",
            window: "old-curtain",
        ], forKey: TopologyOverrideStore.homeAssistantLinksKey)
        let scope = TopologyOverrideStore.Scope(
            configurationGeneration: "generation-a",
            appleHomeID: "home-a"
        )
        XCTAssertEqual(TopologyOverrideStore.persistVerifiedLinks(
            [curtain: "new-curtain"],
            scope: scope,
            defaults: defaults
        ), [
            curtain: "new-curtain",
            window: "new-curtain",
        ])
        XCTAssertEqual(TopologyOverrideStore.mergingVerifiedLinks(
            existing: [curtain: "old-curtain", window: "old-curtain"],
            verified: [curtain: "new-left", window: "new-right"]
        ), [curtain: "new-left", window: "new-right"])
        XCTAssertNil(defaults.object(forKey: TopologyOverrideStore.homeAssistantLinksKey))
        XCTAssertTrue(TopologyOverrideStore.homeAssistantDeviceLinks(
            scope: .init(configurationGeneration: "generation-b", appleHomeID: "home-a"),
            defaults: defaults
        ).isEmpty)
        XCTAssertTrue(TopologyOverrideStore.homeAssistantDeviceLinks(
            scope: .init(configurationGeneration: "generation-a", appleHomeID: "home-b"),
            defaults: defaults
        ).isEmpty)
    }

    func testPresentationTopologySurvivesMissingHomeAssistantAuthority() {
        let suite = "HomeframeTests.presentation-topology.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let curtain = "00000000-0000-0000-0000-000000000010"
        let window = "00000000-0000-0000-0000-000000000011"
        let humidity = "00000000-0000-0000-0000-000000000012"
        let temperature = "00000000-0000-0000-0000-000000000013"
        defaults.set([
            curtain: "curtain-device",
            window: "curtain-device",
            humidity: "climate-device",
            temperature: "climate-device",
        ], forKey: TopologyOverrideStore.homeAssistantLinksKey)

        let copied = TopologyOverrideStore.persistPhysicalPresentationGroups(
            [:],
            appleHomeID: "apple-home-a",
            defaults: defaults
        )
        XCTAssertEqual(copied[curtain], copied[window])
        XCTAssertEqual(copied[humidity], copied[temperature])
        defaults.removeObject(forKey: TopologyOverrideStore.homeAssistantLinksKey)
        XCTAssertEqual(TopologyOverrideStore.physicalPresentationGroupIDs(
            appleHomeID: "apple-home-a",
            defaults: defaults
        ), copied)
        XCTAssertTrue(TopologyOverrideStore.homeAssistantDeviceLinks(
            scope: .init(configurationGeneration: "missing-generation", appleHomeID: "apple-home-a"),
            defaults: defaults
        ).isEmpty, "Presentation grouping must never become provider authority")
        XCTAssertTrue(TopologyOverrideStore.physicalPresentationGroupIDs(
            appleHomeID: "apple-home-b",
            defaults: defaults
        ).isEmpty, "Physical groups must not cross Apple Homes")

        let projection = PhysicalDevicePresentationResolver.resolve([
            .init(
                id: curtain,
                isHomeAssistantProxy: true,
                liveHomeAssistantDeviceID: nil,
                persistedPhysicalGroupID: copied[curtain]
            ),
            .init(
                id: window,
                isHomeAssistantProxy: true,
                liveHomeAssistantDeviceID: nil,
                persistedPhysicalGroupID: copied[window]
            ),
            .init(
                id: humidity,
                isHomeAssistantProxy: true,
                liveHomeAssistantDeviceID: nil,
                persistedPhysicalGroupID: copied[humidity]
            ),
            .init(
                id: temperature,
                isHomeAssistantProxy: true,
                liveHomeAssistantDeviceID: nil,
                persistedPhysicalGroupID: copied[temperature]
            ),
        ])
        XCTAssertEqual(Set(projection.map { Set($0.appleAccessoryIDs) }), Set([
            Set([humidity, temperature]),
            Set([curtain, window]),
        ]))
    }

    func testPhysicalDeviceProjectionPrecedesRoomPlacement() {
        let groups = PhysicalDevicePresentationResolver.resolve([
            .init(
                id: "curtain",
                isHomeAssistantProxy: true,
                liveHomeAssistantDeviceID: nil,
                persistedPhysicalGroupID: "ha-curtain"
            ),
            .init(
                id: "window",
                isHomeAssistantProxy: true,
                liveHomeAssistantDeviceID: nil,
                persistedPhysicalGroupID: "ha-curtain"
            ),
        ])
        XCTAssertEqual(groups, [
            .init(
                id: "home-assistant:ha-curtain",
                appleAccessoryIDs: ["curtain", "window"],
                liveHomeAssistantDeviceID: nil,
                requiresHomeAssistantHealth: true
            ),
        ])
        XCTAssertEqual(PhysicalDeviceRoomResolver.appleRoomID(for: [
            .init(accessoryID: "curtain", roomID: "office", isDirectAppleHome: false, controlWeight: 0),
            .init(accessoryID: "window", roomID: "bedroom", isDirectAppleHome: false, controlWeight: 2),
        ]), "bedroom")
    }

    @MainActor
    func testCanonicalDashboardProjectionPublishesAndCollapsesPhysicalFragments() {
        let store = HomeStore(startAppleHome: false, startExternalIntegrations: false)
        var publicationCount = 0
        let publication = store.objectWillChange.sink { publicationCount += 1 }
        defer { publication.cancel() }

        store.replacePersistedPhysicalPresentationGroups([
            "curtain-service": "cover-device",
            "window-service": "cover-device",
            "humidity-service": "climate-device",
            "temperature-service": "climate-device",
        ])
        XCTAssertEqual(publicationCount, 1, "Topology must invalidate SwiftUI immediately")

        let home = HomeSnapshot(
            id: "home",
            name: "Home",
            rooms: [.init(id: "bedroom", name: "Bedroom")],
            accessories: [
                Self.accessory(id: "curtain-service", name: "Curtain", isHomeAssistantProxy: true),
                Self.accessory(id: "window-service", name: "Window", isHomeAssistantProxy: true),
                Self.accessory(id: "humidity-service", name: "Humidity", isHomeAssistantProxy: true),
                Self.accessory(id: "temperature-service", name: "Temperature", isHomeAssistantProxy: true),
                Self.accessory(id: "sonos-left", name: "Sonos Era 100", isHomeAssistantProxy: false),
                Self.accessory(id: "sonos-right", name: "Sonos Era 100", isHomeAssistantProxy: false),
            ],
            scenes: []
        )

        let groups = store.dashboardPhysicalGroups(in: home)
        XCTAssertEqual(groups.count, 4)
        XCTAssertEqual(Set(groups.map { Set($0.appleAccessoryIDs) }), Set([
            Set(["curtain-service", "window-service"]),
            Set(["humidity-service", "temperature-service"]),
            Set(["sonos-left"]),
            Set(["sonos-right"]),
        ]))

        store.replacePersistedPhysicalPresentationGroups([
            "curtain-service": "cover-device",
            "window-service": "cover-device",
            "humidity-service": "climate-device",
            "temperature-service": "climate-device",
        ])
        XCTAssertEqual(publicationCount, 1, "An identical reconciliation must not churn the UI")

        store.replaceLiveHomeAssistantPresentationLinks([
            "curtain-service": .verified(homeAssistantDeviceID: "cover-device"),
            "window-service": .verified(homeAssistantDeviceID: "cover-device"),
        ])
        XCTAssertEqual(publicationCount, 2, "Live identity changes must use the same observable boundary")
    }

    func testVerifiedTopologyKeepsProxyFragmentsGroupedOffline() {
        let curtain = "00000000-0000-0000-0000-000000000010"
        let window = "00000000-0000-0000-0000-000000000011"
        XCTAssertEqual(TopologyOverrideStore.mergingVerifiedLinks(
            existing: [curtain: "old-device"],
            verified: [curtain: "curtain-device", window: "curtain-device"]
        ), [
            curtain: "curtain-device",
            window: "curtain-device",
        ])
        XCTAssertEqual(ProxyPresentationGroupResolver.resolve(
            isHomeAssistantProxy: true,
            liveHomeAssistantDeviceID: nil,
            persistedPhysicalGroupID: "curtain-device"
        ), "curtain-device")
        XCTAssertNil(ProxyPresentationGroupResolver.resolve(
            isHomeAssistantProxy: false,
            liveHomeAssistantDeviceID: nil,
            persistedPhysicalGroupID: "stale-device"
        ), "Persisted topology must never claim a direct Apple accessory")
        XCTAssertEqual(ProxyPresentationGroupResolver.resolve(
            isHomeAssistantProxy: true,
            liveHomeAssistantDeviceID: "fresh-device",
            persistedPhysicalGroupID: "stale-device"
        ), "fresh-device", "Fresh verified topology replaces stale presentation evidence")
    }

    func testLinkedProxyUsesHomeAssistantAreaInsteadOfStaleAppleRoom() {
        XCTAssertFalse(LinkedDeviceRoomPlacement.belongs(
            appleRoomID: "apple-office",
            isHomeAssistantProxy: true,
            linkedHomeAssistantAreaID: "ha-bedroom",
            appleRoomIDs: ["apple-office"],
            homeAssistantAreaIDs: ["ha-office"]
        ))
        XCTAssertTrue(LinkedDeviceRoomPlacement.belongs(
            appleRoomID: "apple-office",
            isHomeAssistantProxy: true,
            linkedHomeAssistantAreaID: "ha-bedroom",
            appleRoomIDs: ["apple-bedroom"],
            homeAssistantAreaIDs: ["ha-bedroom"]
        ))
        XCTAssertTrue(LinkedDeviceRoomPlacement.belongs(
            appleRoomID: "apple-office",
            isHomeAssistantProxy: false,
            linkedHomeAssistantAreaID: "ha-bedroom",
            appleRoomIDs: ["apple-office"],
            homeAssistantAreaIDs: ["ha-office"]
        ), "A direct Apple Home accessory stays owned by its Apple room")
        XCTAssertTrue(LinkedDeviceRoomPlacement.belongs(
            appleRoomID: "apple-office",
            isHomeAssistantProxy: true,
            linkedHomeAssistantAreaID: nil,
            appleRoomIDs: ["apple-office"],
            homeAssistantAreaIDs: []
        ), "An unlinked proxy falls back to Apple Home instead of disappearing")
        XCTAssertFalse(LinkedDeviceRoomPlacement.isUnassigned(
            appleRoomID: nil,
            isHomeAssistantProxy: true,
            linkedHomeAssistantAreaID: "ha-bedroom"
        ), "A linked proxy must not appear again in Unassigned")
        XCTAssertTrue(LinkedDeviceRoomPlacement.isUnassigned(
            appleRoomID: nil,
            isHomeAssistantProxy: true,
            linkedHomeAssistantAreaID: nil
        ), "An unlinked roomless proxy remains recoverable in Unassigned")
    }

    func testSensorDetailsSurviveProviderReconnectWithoutDuplicatingRows() {
        let appleFallback = [
            DeviceDetail(name: "Smoke", state: "off", unit: "", deviceClass: "smoke"),
            DeviceDetail(name: "Tamper", state: "off", unit: "", deviceClass: "tamper"),
            DeviceDetail(name: "Smoke duplicate", state: "on", unit: "", deviceClass: "smoke"),
        ]
        XCTAssertEqual(
            DeviceDetailReconciler.merge(authoritative: [], fallback: appleFallback),
            Array(appleFallback.prefix(2))
        )

        let homeAssistantSmoke = DeviceDetail(
            name: "Smoke",
            state: "on",
            unit: "",
            deviceClass: "smoke"
        )
        XCTAssertEqual(
            DeviceDetailReconciler.merge(
                authoritative: [homeAssistantSmoke],
                fallback: appleFallback
            ),
            [homeAssistantSmoke, appleFallback[1]],
            "Fresh HA state wins for the same class while Apple fills missing sensor classes"
        )

        XCTAssertEqual(AppleHomeSensorStateNormalizer.binaryState(rawValue: 0), "off")
        XCTAssertEqual(AppleHomeSensorStateNormalizer.binaryState(rawValue: 1), "on")
        XCTAssertNil(AppleHomeSensorStateNormalizer.binaryState(rawValue: 2))
        XCTAssertNil(AppleHomeSensorStateNormalizer.binaryState(rawValue: .nan))
        XCTAssertEqual(AppleHomeSensorStateNormalizer.measurement(rawValue: 23.5), 23.5)
        XCTAssertNil(AppleHomeSensorStateNormalizer.measurement(rawValue: .infinity))
        XCTAssertEqual(AppleHomeSensorStateNormalizer.airQuality(rawValue: 1), "excellent")
        XCTAssertEqual(AppleHomeSensorStateNormalizer.airQuality(rawValue: 2), "good")
        XCTAssertEqual(AppleHomeSensorStateNormalizer.airQuality(rawValue: 3), "moderate")
        XCTAssertEqual(AppleHomeSensorStateNormalizer.airQuality(rawValue: 4), "inferior")
        XCTAssertEqual(AppleHomeSensorStateNormalizer.airQuality(rawValue: 5), "poor")
        XCTAssertNil(AppleHomeSensorStateNormalizer.airQuality(rawValue: 0))
        XCTAssertNil(AppleHomeSensorStateNormalizer.airQuality(rawValue: 6))
        XCTAssertNil(AppleHomeSensorStateNormalizer.airQuality(rawValue: .nan))
    }

    func testFanCommandPlansBoundSpeedAndAllowOnlyProviderPresets() {
        XCTAssertEqual(
            HomeAssistantFanCommandPlan.percentage(-5),
            .init(service: "set_percentage", percentage: 0, presetMode: nil)
        )
        XCTAssertEqual(
            HomeAssistantFanCommandPlan.percentage(49.6),
            .init(service: "set_percentage", percentage: 50, presetMode: nil)
        )
        XCTAssertEqual(
            HomeAssistantFanCommandPlan.percentage(120),
            .init(service: "set_percentage", percentage: 100, presetMode: nil)
        )
        XCTAssertNil(HomeAssistantFanCommandPlan.percentage(.nan))
        XCTAssertNil(HomeAssistantFanCommandPlan.percentage(.infinity))
        XCTAssertEqual(
            HomeAssistantFanCommandPlan.preset("SLEEP", allowed: ["auto", "pet", "sleep"]),
            .init(service: "set_preset_mode", percentage: nil, presetMode: "sleep")
        )
        XCTAssertNil(HomeAssistantFanCommandPlan.preset("turbo", allowed: ["auto", "pet", "sleep"]))
    }

    func testStaleOrUnavailableProviderTelemetryNeverLooksLive() {
        XCTAssertTrue(LiveTelemetryAuthority.usesAuthoritativeProvider(
            snapshotFresh: true,
            deviceAvailable: true,
            hasValues: true
        ))
        XCTAssertFalse(LiveTelemetryAuthority.usesAuthoritativeProvider(
            snapshotFresh: false,
            deviceAvailable: true,
            hasValues: true
        ))
        XCTAssertFalse(LiveTelemetryAuthority.usesAuthoritativeProvider(
            snapshotFresh: true,
            deviceAvailable: false,
            hasValues: true
        ))
        XCTAssertFalse(LiveTelemetryAuthority.usesAuthoritativeProvider(
            snapshotFresh: true,
            deviceAvailable: true,
            hasValues: false
        ))
    }

    func testFanCommandsRequireExactFreshReadback() {
        let running = HomeAssistantControlState(
            entityID: "fan.purifier",
            domain: "fan",
            state: "on",
            available: true,
            configurationGeneration: "generation",
            brightness: nil,
            position: nil,
            percentage: 50,
            presetMode: "sleep"
        )
        XCTAssertTrue(HomeAssistantCommandExpectation.fanPercentage(50).matches(running))
        XCTAssertFalse(HomeAssistantCommandExpectation.fanPercentage(25).matches(running))
        XCTAssertTrue(HomeAssistantCommandExpectation.fanPreset("SLEEP").matches(running))
        XCTAssertFalse(HomeAssistantCommandExpectation.fanPreset("auto").matches(running))

        let stopped = HomeAssistantControlState(
            entityID: running.entityID,
            domain: running.domain,
            state: "off",
            available: true,
            configurationGeneration: running.configurationGeneration,
            brightness: nil,
            position: nil,
            percentage: 0,
            presetMode: nil
        )
        XCTAssertTrue(HomeAssistantCommandExpectation.fanPercentage(0).matches(stopped))
        XCTAssertFalse(HomeAssistantCommandExpectation.fanPercentage(50).matches(stopped))
        XCTAssertFalse(HomeAssistantCommandExpectation.fanPreset("sleep").matches(stopped))
    }

    func testHomeAssistantControlDecodesLegacySnapshotWithoutFanFields() throws {
        let data = Data(#"{"entity_id":"fan.purifier","domain":"fan","state":"off","brightness":null,"position":null}"#.utf8)
        let control = try JSONDecoder().decode(HomeAssistantControl.self, from: data)
        XCTAssertNil(control.percentage)
        XCTAssertNil(control.percentageStep)
        XCTAssertNil(control.presetMode)
        XCTAssertNil(control.presetModes)
    }

    func testHomeAssistantHTTPPolicySeparatesAuthenticationRetryAndProtocolFailures() throws {
        XCTAssertNoThrow(try HomeAssistantHTTPResponsePolicy.validate(statusCode: 200, operation: .read))
        XCTAssertNoThrow(try HomeAssistantHTTPResponsePolicy.validate(statusCode: 204, operation: .command))

        XCTAssertThrowsError(try HomeAssistantHTTPResponsePolicy.validate(statusCode: 401, operation: .read)) { error in
            guard case NativeIntegrationError.rejected(let message) = error else {
                return XCTFail("Expected an authentication rejection")
            }
            XCTAssertTrue(message.contains("access token"))
        }
        XCTAssertThrowsError(try HomeAssistantHTTPResponsePolicy.validate(statusCode: 503, operation: .read)) { error in
            guard case NativeIntegrationError.transport(let message) = error else {
                return XCTFail("Expected a retryable transport failure")
            }
            XCTAssertTrue(message.contains("503"))
        }
        XCTAssertThrowsError(try HomeAssistantHTTPResponsePolicy.validate(statusCode: 404, operation: .read)) { error in
            guard case NativeIntegrationError.invalidResponse(let message) = error else {
                return XCTFail("Expected a permanent protocol failure")
            }
            XCTAssertTrue(message.contains("404"))
        }
    }

    func testHomeKitAlertParserUsesRegistryIdentityAndFailSoftMetadata() throws {
        let registry: [[String: Any]] = [
            [
                "entity_id": "binary_sensor.door",
                "device_id": "door-device",
                "original_device_class": "door",
                "disabled_by": NSNull(),
                "entity_category": NSNull(),
            ],
            [
                "entity_id": "binary_sensor.door_tamper",
                "device_id": "door-device",
                "original_device_class": "tamper",
                "entity_category": "diagnostic",
            ],
            [
                "entity_id": "binary_sensor.leak",
                "device_id": "leak-device",
                // The state attribute is the fail-soft class fallback.
                "original_device_class": 7,
            ],
            [
                "entity_id": "binary_sensor.removed",
                "device_id": "stale-device",
                "original_device_class": "smoke",
            ],
        ]
        let states: [[String: Any]] = [
            ["entity_id": "binary_sensor.door", "attributes": ["device_class": "opening"]],
            ["entity_id": "binary_sensor.door_tamper", "attributes": ["device_class": "tamper"]],
            ["entity_id": "binary_sensor.leak", "attributes": ["device_class": "moisture"]],
        ]
        let parsed = try HomeAssistantHomeKitAlertEntityParser.parse(
            registryEntities: registry,
            states: states
        )
        XCTAssertEqual(parsed, [
            HomeAssistantAlertEntityDescriptor(
                entityID: "binary_sensor.door",
                deviceID: "door-device",
                deviceClass: "door",
                disabled: false,
                diagnostic: false
            ),
            HomeAssistantAlertEntityDescriptor(
                entityID: "binary_sensor.door_tamper",
                deviceID: "door-device",
                deviceClass: "tamper",
                disabled: false,
                diagnostic: true
            ),
            HomeAssistantAlertEntityDescriptor(
                entityID: "binary_sensor.leak",
                deviceID: "leak-device",
                deviceClass: "moisture",
                disabled: false,
                diagnostic: false
            ),
        ])
    }

    func testHomeKitAlertParserRejectsDuplicateLiveEntityIdentity() {
        let registry = [["entity_id": "binary_sensor.smoke", "device_id": "alarm"]]
        let state: [String: Any] = [
            "entity_id": "binary_sensor.smoke",
            "attributes": ["device_class": "smoke"],
        ]
        XCTAssertThrowsError(try HomeAssistantHomeKitAlertEntityParser.parse(
            registryEntities: registry,
            states: [state, state]
        )) { error in
            guard case NativeIntegrationError.invalidResponse = error else {
                return XCTFail("Expected invalid duplicate state data")
            }
        }
    }

    func testLocalNetworkPermissionRequiresBonjourPolicyDenialEvidence() {
        let routeLoss = NSError(domain: NSURLErrorDomain, code: URLError.notConnectedToInternet.rawValue)
        guard case NativeIntegrationError.transport = NativeNetworkFailure.transportError(
            routeLoss,
            channel: "WebSocket",
            authorizationState: .allowed
        ) else {
            return XCTFail("An allowed local network must not become a permission failure")
        }
        guard case NativeIntegrationError.transport = NativeNetworkFailure.transportError(
            routeLoss,
            channel: "WebSocket",
            authorizationState: .undetermined
        ) else {
            return XCTFail("An ambiguous route loss must remain retryable")
        }

        guard case NativeIntegrationError.localNetworkPermissionRequired(let message) =
            NativeNetworkFailure.transportError(
                routeLoss,
                channel: "WebSocket",
                authorizationState: .denied
            ) else {
            return XCTFail("Expected a local-network permission failure")
        }
        XCTAssertTrue(message.contains("Local Network"))

        let interrupted = NSError(domain: NSURLErrorDomain, code: URLError.networkConnectionLost.rawValue)
        guard case NativeIntegrationError.transport =
            NativeNetworkFailure.transportError(
                interrupted,
                channel: "WebSocket",
                authorizationState: .allowed
            ) else {
            return XCTFail("Expected a retryable transport failure")
        }
    }

    func testLocalNetworkAuthorizationRecognizesOnlyExplicitPolicyDenial() {
        XCTAssertTrue(LocalNetworkAuthorizationFailure.isPolicyDenied(
            .dns(DNSServiceErrorType(kDNSServiceErr_PolicyDenied))
        ))
        XCTAssertTrue(LocalNetworkAuthorizationFailure.isPolicyDenied(.posix(.EACCES)))
        XCTAssertTrue(LocalNetworkAuthorizationFailure.isPolicyDenied(.posix(.EPERM)))
        XCTAssertFalse(LocalNetworkAuthorizationFailure.isPolicyDenied(.posix(.ENETDOWN)))
        XCTAssertFalse(LocalNetworkAuthorizationFailure.isPolicyDenied(
            .dns(DNSServiceErrorType(kDNSServiceErr_Timeout))
        ))
    }

    func testHomeAssistantRecoveryActionsMatchFailureOwnership() {
        XCTAssertEqual(
            HomeAssistantBridge.BridgeError.localNetworkPermissionRequired("denied").recoveryAction,
            .openSystemSettings
        )
        XCTAssertEqual(
            HomeAssistantBridge.BridgeError.authenticationRejected("expired").recoveryAction,
            .reconfigure
        )
        XCTAssertEqual(
            HomeAssistantBridge.BridgeError.permanent("malformed").recoveryAction,
            .reconfigure
        )
        XCTAssertEqual(HomeAssistantBridge.BridgeError.connectionFailed.recoveryAction, .retry)
        XCTAssertEqual(HomeAssistantBridge.BridgeError.serverError("temporary").recoveryAction, .retry)
    }

    func testHomeAssistantRequestURLPreservesAPIRootTrailingSlash() throws {
        let baseURL = try XCTUnwrap(URL(string: "http://192.168.68.115:8123"))
        XCTAssertEqual(
            try HomeAssistantRequestURL.build(baseURL: baseURL, path: "api/").absoluteString,
            "http://192.168.68.115:8123/api/"
        )
        XCTAssertEqual(
            try HomeAssistantRequestURL.build(baseURL: baseURL, path: "api/states").absoluteString,
            "http://192.168.68.115:8123/api/states"
        )
        XCTAssertThrowsError(try HomeAssistantRequestURL.build(baseURL: baseURL, path: "/api/states"))
    }

    func testConfirmedLocalNetworkDenialProducesAnActionableError() {
        let error = NativeNetworkFailure.transportError(
            URLError(.notConnectedToInternet),
            channel: "WebSocket",
            authorizationState: .denied
        )
        guard case NativeIntegrationError.localNetworkPermissionRequired(let message) = error else {
            return XCTFail("Expected a local-network permission error")
        }
        XCTAssertTrue(message.contains("Privacy & Security"))
        XCTAssertTrue(message.contains("Local Network"))
        XCTAssertTrue(message.contains("Homeframe"))
    }

    func testNativeHomeAssistantCandidateBuildsRESTAndWebSocketEndpoints() throws {
        let candidate = try NativeHomeAssistantConfiguration.candidate(
            baseURL: "http://192.168.68.115:8123",
            token: "test-token"
        )

        XCTAssertEqual(candidate.baseURL.absoluteString, "http://192.168.68.115:8123")
        XCTAssertEqual(candidate.websocketURL.absoluteString, "ws://192.168.68.115:8123/api/websocket")
        XCTAssertFalse(candidate.generation.isEmpty)
    }

    func testNativeHomeAssistantCandidateRejectsUnsafeOrIncompleteConfiguration() {
        XCTAssertThrowsError(try NativeHomeAssistantConfiguration.candidate(
            baseURL: "file:///tmp/home-assistant",
            token: "test-token"
        ))
        XCTAssertThrowsError(try NativeHomeAssistantConfiguration.candidate(
            baseURL: "not a URL",
            token: "test-token"
        ))
    }

    func testNativeIntegrationsAgainstConfiguredHomeWhenExplicitlyEnabled() throws {
        guard ProcessInfo.processInfo.environment["HOMEFRAME_INTEGRATION_TESTS"] == "1" else {
            throw XCTSkip("Set HOMEFRAME_INTEGRATION_TESTS=1 to run against the configured local home.")
        }
        let dashboard = try HomeAssistantBridge.fetchDashboard()
        XCTAssertFalse(try XCTUnwrap(dashboard.streamID).isEmpty)
        XCTAssertFalse(try XCTUnwrap(dashboard.configurationGeneration).isEmpty)
        XCTAssertFalse(dashboard.presence.areas.isEmpty)
        XCTAssertFalse(dashboard.presence.devices.isEmpty)

        let hueExpectation = expectation(description: "Native Hue scene snapshot")
        let hue = HueBridgeClient()
        hue.refresh { result in
            switch result {
            case .success(let snapshot):
                XCTAssertEqual(snapshot.status, .verified)
            case .failure(let error):
                XCTFail("Native Hue refresh failed: \(error.localizedDescription)")
            }
            hueExpectation.fulfill()
        }
        wait(for: [hueExpectation], timeout: 20)
    }

    func testNativeHomeAssistantSnapshotBuildsControlsReadingsAndStableAreas() throws {
        let deviceID = String(repeating: "a", count: 32)
        let snapshot = try HomeAssistantSnapshotBuilder.build(
            inventory: [
                "areas": [["area_id": "office", "name": "Кабинет"]],
                "devices": [[
                    "id": deviceID,
                    "name": "Desk Light",
                    "area_id": "office",
                    "manufacturer": "Example",
                    "model": "Lamp",
                ]],
                "entities": [
                    [
                        "entity_id": "light.desk",
                        "device_id": deviceID,
                        "area_id": NSNull(),
                        "name": "Light",
                        "disabled_by": NSNull(),
                        "entity_category": NSNull(),
                    ],
                    [
                        "entity_id": "sensor.desk_temperature",
                        "device_id": deviceID,
                        "area_id": NSNull(),
                        "name": "Temperature",
                        "original_device_class": "temperature",
                        "disabled_by": NSNull(),
                        "entity_category": NSNull(),
                    ],
                ],
            ],
            states: [
                [
                    "entity_id": "light.desk",
                    "state": "on",
                    "attributes": ["brightness": 128],
                ],
                [
                    "entity_id": "sensor.desk_temperature",
                    "state": "22.5",
                    "attributes": [
                        "device_class": "temperature",
                        "unit_of_measurement": "°C",
                    ],
                ],
            ]
        )

        XCTAssertEqual(snapshot.areas, [.init(id: "office", name: "Кабинет")])
        XCTAssertEqual(snapshot.devices.count, 1)
        XCTAssertEqual(snapshot.devices[0].areaID, "office")
        XCTAssertEqual(snapshot.devices[0].controls.first?.entityID, "light.desk")
        XCTAssertEqual(try XCTUnwrap(snapshot.devices[0].controls.first?.brightness), 50, accuracy: 0.5)
        XCTAssertEqual(snapshot.devices[0].readings, [
            .init(kind: "temperature", value: "22.5", unit: "°C"),
        ])
        XCTAssertTrue(snapshot.devices[0].available)
    }

    func testNativeHomeAssistantSnapshotPreservesHueProviderTopologyWithoutAnArea() throws {
        let deviceID = String(repeating: "7", count: 32)
        let snapshot = try HomeAssistantSnapshotBuilder.build(
            inventory: [
                "areas": [],
                "devices": [[
                    "id": deviceID,
                    "name": "Hue dimmer switch 3",
                    "area_id": NSNull(),
                    "manufacturer": "Signify Netherlands B.V.",
                    "model": "RWL022",
                    "identifiers": [["hue", "stable-device-id"]],
                ]],
                "entities": [[
                    "entity_id": "sensor.hue_dimmer_switch_3_battery",
                    "device_id": deviceID,
                    "area_id": NSNull(),
                    "name": "Battery",
                    "disabled_by": NSNull(),
                    "entity_category": "diagnostic",
                ]],
            ],
            states: [[
                "entity_id": "sensor.hue_dimmer_switch_3_battery",
                "state": "80",
                "attributes": ["unit_of_measurement": "%"],
            ]]
        )

        XCTAssertEqual(snapshot.devices.count, 1)
        XCTAssertNil(snapshot.devices[0].areaID)
        XCTAssertEqual(snapshot.devices[0].providerDomains, ["hue"])

        let malformedOptionalIdentity = try HomeAssistantSnapshotBuilder.build(
            inventory: [
                "areas": [],
                "devices": [[
                    "id": deviceID,
                    "name": "Hue dimmer switch 3",
                    "area_id": NSNull(),
                    "identifiers": [["hue"], 42],
                ]],
                "entities": [],
            ],
            states: []
        )
        XCTAssertEqual(malformedOptionalIdentity.devices[0].providerDomains, [])
    }

    func testNativeHomeAssistantSnapshotIgnoresMalformedOptionalStateMetadata() throws {
        let deviceID = String(repeating: "8", count: 32)
        let snapshot = try HomeAssistantSnapshotBuilder.build(
            inventory: [
                "areas": [],
                "devices": [["id": deviceID, "name": "Room Sensor", "area_id": NSNull()]],
                "entities": [[
                    "entity_id": "sensor.room_temperature",
                    "device_id": deviceID,
                    "area_id": NSNull(),
                    "name": "Temperature",
                    "original_device_class": "temperature",
                    "disabled_by": NSNull(),
                    "entity_category": NSNull(),
                ]],
            ],
            states: [[
                "entity_id": "sensor.room_temperature",
                "state": "22.5",
                "attributes": [
                    "device_class": ["unexpected", "shape"],
                    "unit_of_measurement": 42,
                ],
            ]]
        )

        XCTAssertEqual(snapshot.devices.count, 1)
        XCTAssertTrue(snapshot.devices[0].available)
        XCTAssertEqual(snapshot.devices[0].readings, [
            .init(kind: "temperature", value: "22.5", unit: ""),
        ])
        XCTAssertEqual(snapshot.devices[0].details.first?.unit, "")
    }

    func testNativeHomeAssistantSnapshotBuildsPurifierTelemetryAndModes() throws {
        let deviceID = String(repeating: "f", count: 32)
        let snapshot = try HomeAssistantSnapshotBuilder.build(
            inventory: [
                "areas": [["area_id": "bedroom", "name": "Спальня"]],
                "devices": [[
                    "id": deviceID,
                    "name_by_user": "Air Purifier",
                    "area_id": "bedroom",
                    "manufacturer": "VeSync",
                    "model": "Vital 200S",
                ]],
                "entities": [
                    [
                        "entity_id": "fan.vital_200s_series",
                        "device_id": deviceID,
                        "area_id": NSNull(),
                        "name": "Air Purifier",
                        "disabled_by": NSNull(),
                        "entity_category": NSNull(),
                    ],
                    [
                        "entity_id": "sensor.vital_200s_series_air_quality",
                        "device_id": deviceID,
                        "area_id": NSNull(),
                        "original_name": "Air quality",
                        "disabled_by": NSNull(),
                        "entity_category": NSNull(),
                    ],
                    [
                        "entity_id": "sensor.vital_200s_series_pm2_5",
                        "device_id": deviceID,
                        "area_id": NSNull(),
                        "original_name": "PM2.5",
                        "original_device_class": "pm25",
                        "disabled_by": NSNull(),
                        "entity_category": NSNull(),
                    ],
                    [
                        "entity_id": "sensor.vital_200s_series_filter_lifetime",
                        "device_id": deviceID,
                        "area_id": NSNull(),
                        "original_name": "Filter lifetime",
                        "disabled_by": NSNull(),
                        "entity_category": "diagnostic",
                    ],
                ],
            ],
            states: [
                [
                    "entity_id": "fan.vital_200s_series",
                    "state": "on",
                    "attributes": [
                        "percentage": 50,
                        "percentage_step": 25,
                        "preset_mode": "sleep",
                        "preset_modes": ["auto", "pet", "sleep"],
                    ],
                ],
                [
                    "entity_id": "sensor.vital_200s_series_air_quality",
                    "state": "excellent",
                    "attributes": [:],
                ],
                [
                    "entity_id": "sensor.vital_200s_series_pm2_5",
                    "state": "1",
                    "attributes": ["device_class": "pm25", "unit_of_measurement": "μg/m³"],
                ],
                [
                    "entity_id": "sensor.vital_200s_series_filter_lifetime",
                    "state": "81",
                    "attributes": ["unit_of_measurement": "%"],
                ],
            ]
        )

        XCTAssertEqual(snapshot.devices.count, 1)
        let device = try XCTUnwrap(snapshot.devices.first)
        XCTAssertEqual(device.area, "Спальня")
        XCTAssertEqual(device.name, "Air Purifier")
        XCTAssertTrue(device.available)
        XCTAssertEqual(device.readings, [
            .init(kind: "air_quality", value: "excellent", unit: ""),
            .init(kind: "pm25", value: "1", unit: "μg/m³"),
        ])
        XCTAssertTrue(device.details.contains(.init(
            name: "Filter lifetime",
            state: "81",
            unit: "%",
            deviceClass: ""
        )))
        XCTAssertEqual(device.controls.count, 1)
        let control = try XCTUnwrap(device.controls.first)
        XCTAssertEqual(control.entityID, "fan.vital_200s_series")
        XCTAssertEqual(control.percentage, 50)
        XCTAssertEqual(control.percentageStep, 25)
        XCTAssertEqual(control.presetMode, "sleep")
        XCTAssertEqual(control.presetModes, ["auto", "pet", "sleep"])
    }

    func testNativeHomeAssistantSnapshotDegradesMalformedPurifierControlsWithoutDroppingDashboard() throws {
        let deviceID = String(repeating: "9", count: 32)
        let inventory: [String: [[String: Any]]] = [
            "areas": [],
            "devices": [["id": deviceID, "name": "Purifier", "area_id": NSNull()]],
            "entities": [[
                "entity_id": "fan.purifier",
                "device_id": deviceID,
                "area_id": NSNull(),
                "disabled_by": NSNull(),
                "entity_category": NSNull(),
            ]],
        ]

        let snapshots = try [
            ["percentage": 101],
            ["percentage_step": 0],
            ["preset_modes": ["auto", "auto"]],
            ["preset_modes": ["auto"], "preset_mode": "sleep"],
        ].map { attributes in
            try HomeAssistantSnapshotBuilder.build(
                inventory: inventory,
                states: [["entity_id": "fan.purifier", "state": "on", "attributes": attributes]]
            )
        }

        XCTAssertTrue(snapshots.allSatisfy { $0.devices.count == 1 })
        XCTAssertNil(snapshots[0].devices[0].controls[0].percentage)
        XCTAssertNil(snapshots[1].devices[0].controls[0].percentageStep)
        XCTAssertNil(snapshots[2].devices[0].controls[0].presetModes)
        XCTAssertNil(snapshots[3].devices[0].controls[0].presetMode)
    }

    func testNativeHomeAssistantSnapshotMakesMissingActuatorStateUnavailable() throws {
        let deviceID = String(repeating: "b", count: 32)
        let snapshot = try HomeAssistantSnapshotBuilder.build(
            inventory: [
                "areas": [],
                "devices": [["id": deviceID, "name": "Shelly", "area_id": NSNull()]],
                "entities": [[
                    "entity_id": "switch.shelly",
                    "device_id": deviceID,
                    "area_id": NSNull(),
                    "disabled_by": NSNull(),
                    "entity_category": NSNull(),
                ]],
            ],
            states: []
        )

        XCTAssertEqual(snapshot.devices[0].controls.first?.state, "unavailable")
        XCTAssertFalse(snapshot.devices[0].available)
    }

    func testNativeHomeAssistantSnapshotMakesMissingSensorStateUnavailable() throws {
        let deviceID = String(repeating: "c", count: 32)
        let snapshot = try HomeAssistantSnapshotBuilder.build(
            inventory: [
                "areas": [],
                "devices": [["id": deviceID, "name": "Temperature Sensor", "area_id": NSNull()]],
                "entities": [[
                    "entity_id": "sensor.room_temperature",
                    "device_id": deviceID,
                    "area_id": NSNull(),
                    "disabled_by": NSNull(),
                    "entity_category": NSNull(),
                ]],
            ],
            states: []
        )

        XCTAssertFalse(snapshot.devices[0].available)
    }

    func testNativeHomeAssistantSnapshotTreatsOffSafetySensorAsAvailable() throws {
        let deviceID = String(repeating: "c", count: 32)
        let snapshot = try HomeAssistantSnapshotBuilder.build(
            inventory: [
                "areas": [],
                "devices": [["id": deviceID, "name": "Smoke Detector", "area_id": NSNull()]],
                "entities": [[
                    "entity_id": "binary_sensor.smoke_detector",
                    "device_id": deviceID,
                    "area_id": NSNull(),
                    "disabled_by": NSNull(),
                    "entity_category": NSNull(),
                    "original_name": "Smoke",
                    "original_device_class": "smoke",
                ]],
            ],
            states: [[
                "entity_id": "binary_sensor.smoke_detector",
                "state": "off",
                "attributes": ["device_class": "smoke"],
            ]]
        )

        XCTAssertTrue(snapshot.devices[0].available)
        XCTAssertEqual(snapshot.devices[0].details.first?.state, "off")
        XCTAssertEqual(snapshot.devices[0].details.first?.deviceClass, "smoke")
    }

    func testNativeHomeAssistantSnapshotOmitsRegistryServicesEvenWhenTheyExposeControls() throws {
        let serviceID = String(repeating: "d", count: 32)
        let productID = String(repeating: "e", count: 32)
        let snapshot = try HomeAssistantSnapshotBuilder.build(
            inventory: [
                "areas": [["area_id": "office", "name": "Office"]],
                "devices": [
                    [
                        "id": serviceID,
                        "name": "File editor",
                        // Assigning a service to a room must not turn it into a
                        // household device card in that room.
                        "area_id": "office",
                        "entry_type": "service",
                        "manufacturer": "Official apps",
                        "model": "Home Assistant App",
                    ],
                    [
                        "id": productID,
                        "name": "New switch",
                        "area_id": NSNull(),
                        "entry_type": NSNull(),
                        "manufacturer": "Example",
                        "model": "Smart Plug",
                    ],
                ],
                "entities": [
                    [
                        "entity_id": "switch.file_editor",
                        "device_id": serviceID,
                        "area_id": NSNull(),
                        "disabled_by": NSNull(),
                        "entity_category": NSNull(),
                    ],
                    [
                        "entity_id": "switch.new_switch",
                        "device_id": productID,
                        "area_id": NSNull(),
                        "disabled_by": NSNull(),
                        "entity_category": NSNull(),
                    ],
                ],
            ],
            states: [
                ["entity_id": "switch.file_editor", "state": "on", "attributes": [:]],
                ["entity_id": "switch.new_switch", "state": "off", "attributes": [:]],
            ]
        )

        XCTAssertEqual(snapshot.devices.map(\.id), [productID])
        XCTAssertEqual(snapshot.devices[0].name, "New switch")
    }

    func testHomeAssistantRegistryVisibilityOmitsCoordinatorBridgesButKeepsProducts() {
        XCTAssertTrue(HomeAssistantRegistryDeviceVisibility.isInfrastructure(
            entryType: nil,
            manufacturer: "Zigbee2MQTT",
            model: "Bridge"
        ))
        XCTAssertTrue(HomeAssistantRegistryDeviceVisibility.isInfrastructure(
            entryType: nil,
            manufacturer: "Signify Netherlands B.V.",
            model: "Hue Bridge"
        ))
        XCTAssertFalse(HomeAssistantRegistryDeviceVisibility.isInfrastructure(
            entryType: nil,
            manufacturer: "Shelly",
            model: "Plus 1"
        ))
    }

    func testAppleHomeVisibilityOmitsBridgeCategoryWithoutHidingBridgedProducts() {
        XCTAssertTrue(AppleHomeAccessoryVisibility.isInfrastructure(
            isBridgeCategory: true,
            name: "Philips Hue Bridge",
            bridgeName: nil,
            manufacturer: "Signify",
            model: "BSB002"
        ))
        XCTAssertTrue(AppleHomeAccessoryVisibility.isInfrastructure(
            isBridgeCategory: true,
            name: "Home Assistant Bridge",
            bridgeName: nil,
            manufacturer: "Home Assistant",
            model: "Bridge"
        ))
        XCTAssertFalse(AppleHomeAccessoryVisibility.isInfrastructure(
            isBridgeCategory: false,
            name: "Hue color lamp 1",
            bridgeName: "Philips Hue Bridge",
            manufacturer: "Signify",
            model: "LCT015"
        ))
    }

    func testAppleHomeHueProviderUsesBridgeMetadataOnly() {
        XCTAssertTrue(AppleHomeBridgeProvider.isPhilipsHue(
            bridgeName: "Philips Hue Bridge",
            bridgeManufacturer: nil,
            bridgeModel: nil
        ))
        XCTAssertTrue(AppleHomeBridgeProvider.isPhilipsHue(
            bridgeName: nil,
            bridgeManufacturer: "Signify Netherlands B.V.",
            bridgeModel: "Hue Bridge"
        ))
        XCTAssertFalse(AppleHomeBridgeProvider.isPhilipsHue(
            bridgeName: "Bedroom Bridge",
            bridgeManufacturer: "Example",
            bridgeModel: "Bridge"
        ))
    }

    func testNativeHomeAssistantSnapshotRejectsDuplicateStateIdentity() {
        XCTAssertThrowsError(try HomeAssistantSnapshotBuilder.build(
            inventory: ["areas": [], "devices": [], "entities": []],
            states: [
                ["entity_id": "sensor.one", "state": "1", "attributes": [:]],
                ["entity_id": "sensor.one", "state": "2", "attributes": [:]],
            ]
        ))
    }

    func testNativeHomeAssistantSnapshotRejectsEntityWithoutExplicitDeviceIdentity() {
        XCTAssertThrowsError(try HomeAssistantSnapshotBuilder.build(
            inventory: [
                "areas": [],
                "devices": [],
                "entities": [["entity_id": "sensor.orphan"]],
            ],
            states: []
        ))
    }

    func testNativeHomeAssistantSnapshotOmitsOutOfRangeControlAttribute() throws {
        let deviceID = String(repeating: "7", count: 32)
        let snapshot = try HomeAssistantSnapshotBuilder.build(
            inventory: [
                "areas": [],
                "devices": [["id": deviceID, "name": "Light", "area_id": NSNull()]],
                "entities": [[
                    "entity_id": "light.invalid",
                    "device_id": deviceID,
                    "area_id": NSNull(),
                    "disabled_by": NSNull(),
                    "entity_category": NSNull(),
                ]],
            ],
            states: [[
                "entity_id": "light.invalid",
                "state": "on",
                "attributes": ["brightness": 300],
            ]]
        )

        XCTAssertEqual(snapshot.devices.count, 1)
        XCTAssertTrue(snapshot.devices[0].available)
        XCTAssertNil(snapshot.devices[0].controls[0].brightness)
    }

    func testDeviceLinkRequiresUniqueExactIdentity() {
        let links = DeviceLinkReconciler.resolve(
            appleDevices: [.init(id: "apple", name: "Desk Lamp", room: "Office")],
            homeAssistantDevices: [.init(id: "ha", name: "Desk Lamp", area: "Office")]
        )
        XCTAssertEqual(links["apple"], .verified(homeAssistantDeviceID: "ha"))

        let rejected = DeviceLinkReconciler.resolve(
            appleDevices: [.init(id: "apple", name: "Desk", room: "Office")],
            homeAssistantDevices: [.init(id: "ha", name: "Desk Lamp", area: "Office")]
        )
        XCTAssertEqual(rejected["apple"], .unmatched)
    }

    func testDeviceLinkScopesRepeatedNamesByRoom() {
        let links = DeviceLinkReconciler.resolve(
            appleDevices: [
                .init(id: "hall", name: "Smoke Detector", room: "Hallway"),
                .init(id: "kitchen", name: "Smoke Detector", room: "Kitchen"),
            ],
            homeAssistantDevices: [
                .init(id: "ha-hall", name: "Smoke Detector", area: "Hallway"),
                .init(id: "ha-kitchen", name: "Smoke Detector", area: "Kitchen"),
            ]
        )

        XCTAssertEqual(links["hall"], .verified(homeAssistantDeviceID: "ha-hall"))
        XCTAssertEqual(links["kitchen"], .verified(homeAssistantDeviceID: "ha-kitchen"))
    }

    func testDeviceLinkJoinsNamedServiceFragmentButRejectsAmbiguousHardware() {
        let linked = DeviceLinkReconciler.resolve(
            appleDevices: [
                .init(
                    id: "door",
                    name: "Door Sensor",
                    room: "Hallway",
                    manufacturer: "Tuya",
                    model: "Door/window sensor"
                ),
                .init(
                    id: "tamper",
                    name: "Door Sensor Tamper",
                    room: "Hallway",
                    manufacturer: "Tuya",
                    model: "Door/window sensor"
                ),
            ],
            homeAssistantDevices: [
                .init(
                    id: "ha-door",
                    name: "Door Sensor",
                    area: "Hallway",
                    manufacturer: "Tuya",
                    model: "Door/window sensor"
                ),
            ]
        )
        XCTAssertEqual(linked["door"], .verified(homeAssistantDeviceID: "ha-door"))
        XCTAssertEqual(linked["tamper"], .verified(homeAssistantDeviceID: "ha-door"))

        let ambiguous = DeviceLinkReconciler.resolve(
            appleDevices: [
                .init(id: "left", name: "Left", room: "Office", manufacturer: "Acme", model: "Plug"),
                .init(id: "right", name: "Right", room: "Office", manufacturer: "Acme", model: "Plug"),
            ],
            homeAssistantDevices: [
                .init(id: "ha", name: "Desk", area: "Office", manufacturer: "Acme", model: "Plug"),
            ]
        )
        XCTAssertEqual(ambiguous["left"], .unmatched)
        XCTAssertEqual(ambiguous["right"], .unmatched)
    }

    func testHomeAssistantProxyFragmentsJoinOnePhysicalRegistryDevice() {
        let linked = DeviceLinkReconciler.resolve(
            appleDevices: [
                .init(
                    id: "curtain",
                    name: "Curtain",
                    room: "Bedroom",
                    manufacturer: "Aqara",
                    model: "Roller shade driver E1",
                    isHomeAssistantProxy: true
                ),
                .init(
                    id: "window",
                    name: "Window",
                    room: "Bedroom",
                    manufacturer: "Aqara",
                    model: "Roller shade driver E1",
                    isHomeAssistantProxy: true
                ),
            ],
            homeAssistantDevices: [
                .init(
                    id: "ha-curtain",
                    name: "Curtain",
                    area: "Bedroom",
                    manufacturer: "Aqara",
                    model: "Roller shade driver E1"
                ),
            ]
        )

        XCTAssertEqual(linked["curtain"], .verified(homeAssistantDeviceID: "ha-curtain"))
        XCTAssertEqual(linked["window"], .verified(homeAssistantDeviceID: "ha-curtain"))

        let directAccessories = DeviceLinkReconciler.resolve(
            appleDevices: [
                .init(id: "left", name: "Left", room: "Office", manufacturer: "Acme", model: "Plug"),
                .init(id: "right", name: "Right", room: "Office", manufacturer: "Acme", model: "Plug"),
            ],
            homeAssistantDevices: [
                .init(id: "ha", name: "Desk", area: "Office", manufacturer: "Acme", model: "Plug"),
            ]
        )
        XCTAssertEqual(directAccessories["left"], .unmatched)
        XCTAssertEqual(directAccessories["right"], .unmatched)
    }

    func testUniqueHomeAssistantProxyUsesHardwareIdentityAcrossStaleAppleRoom() {
        let apple = DeviceLinkReconciler.AppleDevice(
            id: "apple-shelly",
            name: "shelly",
            room: "Office",
            manufacturer: "Shelly",
            model: "Shelly 1 Mini Gen3",
            isHomeAssistantProxy: true
        )
        let homeAssistant = DeviceLinkReconciler.HomeAssistantDevice(
            id: "ha-shelly",
            name: "shelly1minig3-device",
            area: "Bedroom",
            manufacturer: "Shelly",
            model: "Shelly 1 Mini Gen3"
        )
        let links = DeviceLinkReconciler.resolve(
            appleDevices: [apple],
            homeAssistantDevices: [homeAssistant]
        )

        XCTAssertEqual(links[apple.id], .verified(homeAssistantDeviceID: homeAssistant.id))
        XCTAssertEqual(PhysicalDevicePlacementResolver.resolve(
            accessories: [.init(
                accessoryID: apple.id,
                appleRoomID: "apple-office",
                isHomeAssistantProxy: true,
                controlWeight: 1
            )],
            linkedHomeAssistantAreaID: "ha-bedroom"
        ), .homeAssistant("ha-bedroom"))

        let direct = DeviceLinkReconciler.resolve(
            appleDevices: [.init(
                id: "direct",
                name: apple.name,
                room: apple.room,
                manufacturer: apple.manufacturer,
                model: apple.model
            )],
            homeAssistantDevices: [homeAssistant]
        )
        XCTAssertEqual(direct["direct"], .unmatched)

        let ambiguous = DeviceLinkReconciler.resolve(
            appleDevices: [apple],
            homeAssistantDevices: [
                homeAssistant,
                .init(
                    id: "ha-shelly-2",
                    name: "second",
                    area: "Hallway",
                    manufacturer: "Shelly",
                    model: "Shelly 1 Mini Gen3"
                ),
            ]
        )
        XCTAssertNotEqual(ambiguous[apple.id], .verified(homeAssistantDeviceID: homeAssistant.id))
        XCTAssertNotEqual(ambiguous[apple.id], .verified(homeAssistantDeviceID: "ha-shelly-2"))

        let secondProxy = DeviceLinkReconciler.AppleDevice(
            id: "apple-shelly-2",
            name: "second",
            room: "Hallway",
            manufacturer: "Shelly",
            model: "Shelly 1 Mini Gen3",
            isHomeAssistantProxy: true
        )
        let ambiguousApple = DeviceLinkReconciler.resolve(
            appleDevices: [apple, secondProxy],
            homeAssistantDevices: [homeAssistant]
        )
        XCTAssertNotEqual(ambiguousApple[apple.id], .verified(homeAssistantDeviceID: homeAssistant.id))
        XCTAssertNotEqual(ambiguousApple[secondProxy.id], .verified(homeAssistantDeviceID: homeAssistant.id))
    }

    func testRoomlessHueRemoteLinksOnceAndKeepsItsAppleRoom() {
        let apple = DeviceLinkReconciler.AppleDevice(
            id: "apple-dimmer",
            name: "Hue dimmer switch 3",
            room: "Bedroom",
            manufacturer: "Signify Netherlands B.V.",
            model: "RWL022",
            isPhilipsHueBridgeAccessory: true
        )
        let homeAssistant = DeviceLinkReconciler.HomeAssistantDevice(
            id: "ha-dimmer",
            name: "Hue dimmer switch 3",
            area: nil,
            manufacturer: "Signify Netherlands B.V.",
            model: "Hue dimmer switch",
            isPhilipsHueDevice: true
        )
        let links = DeviceLinkReconciler.resolve(
            appleDevices: [apple],
            homeAssistantDevices: [homeAssistant]
        )

        XCTAssertEqual(links[apple.id], .verified(homeAssistantDeviceID: homeAssistant.id))
        XCTAssertEqual(PhysicalDevicePlacementResolver.resolve(
            accessories: [.init(
                accessoryID: apple.id,
                appleRoomID: "apple-bedroom",
                isHomeAssistantProxy: false,
                controlWeight: 0
            )],
            linkedHomeAssistantAreaID: nil
        ), .appleHome("apple-bedroom"))

        let incompatibleModel = DeviceLinkReconciler.resolve(
            appleDevices: [apple],
            homeAssistantDevices: [.init(
                id: homeAssistant.id,
                name: homeAssistant.name,
                area: nil,
                manufacturer: homeAssistant.manufacturer,
                model: "Hue smart button",
                isPhilipsHueDevice: true
            )]
        )
        XCTAssertNotEqual(
            incompatibleModel[apple.id],
            .verified(homeAssistantDeviceID: homeAssistant.id)
        )

        let repeatedHomeAssistant = DeviceLinkReconciler.resolve(
            appleDevices: [apple],
            homeAssistantDevices: [
                homeAssistant,
                .init(
                    id: "ha-dimmer-duplicate",
                    name: homeAssistant.name,
                    area: nil,
                    manufacturer: homeAssistant.manufacturer,
                    model: homeAssistant.model,
                    isPhilipsHueDevice: true
                ),
            ]
        )
        XCTAssertNotEqual(repeatedHomeAssistant[apple.id], .verified(homeAssistantDeviceID: homeAssistant.id))
        XCTAssertNotEqual(
            repeatedHomeAssistant[apple.id],
            .verified(homeAssistantDeviceID: "ha-dimmer-duplicate")
        )
    }

    func testAmbiguousRepeatedSpeakersDoNotCreateAnExtraHomeAssistantCard() {
        let appleDevices: [DeviceLinkReconciler.AppleDevice] = [
            .init(
                id: "sonos-a",
                name: "Sonos Era 100",
                room: "Living Room",
                manufacturer: "Sonos",
                model: "Era 100"
            ),
            .init(
                id: "sonos-b",
                name: "Sonos Era 100",
                room: "Living Room",
                manufacturer: "Sonos",
                model: "Era 100"
            ),
        ]
        let homeAssistantDevices: [DeviceLinkReconciler.HomeAssistantDevice] = [
            .init(
                id: "ha-sonos",
                name: "Sonos Era 100",
                area: "Living Room",
                manufacturer: "Sonos",
                model: "Era 100"
            ),
        ]
        let links = DeviceLinkReconciler.resolve(
            appleDevices: appleDevices,
            homeAssistantDevices: homeAssistantDevices
        )

        XCTAssertEqual(links["sonos-a"], .ambiguous)
        XCTAssertEqual(links["sonos-b"], .ambiguous)
        XCTAssertEqual(
            DeviceLinkReconciler.presentationShadowedHomeAssistantDeviceIDs(
                appleDevices: appleDevices,
                homeAssistantDevices: homeAssistantDevices,
                links: links
            ),
            ["ha-sonos"]
        )
    }

    func testPresentationShadowRequiresCompleteMatchingHardwareIdentity() {
        let appleDevices: [DeviceLinkReconciler.AppleDevice] = [
            .init(
                id: "speaker-a",
                name: "Speaker",
                room: "Living Room",
                manufacturer: "Sonos",
                model: "Era 100"
            ),
            .init(
                id: "speaker-b",
                name: "Speaker",
                room: "Living Room",
                manufacturer: "Sonos",
                model: "Era 100"
            ),
        ]
        let differentModel: [DeviceLinkReconciler.HomeAssistantDevice] = [
            .init(
                id: "ha-speaker",
                name: "Speaker",
                area: "Living Room",
                manufacturer: "Sonos",
                model: "Era 300"
            ),
        ]
        let links = DeviceLinkReconciler.resolve(
            appleDevices: appleDevices,
            homeAssistantDevices: differentModel
        )

        XCTAssertTrue(DeviceLinkReconciler.presentationShadowedHomeAssistantDeviceIDs(
            appleDevices: appleDevices,
            homeAssistantDevices: differentModel,
            links: links
        ).isEmpty)
    }

    func testAvailabilityRequiresEveryLinkedSourceToBeUnavailable() {
        XCTAssertFalse(DeviceCardPresentation.isOffline(
            appleReachability: [false],
            homeAssistantAvailable: true,
            hasIndependentAppleSource: true
        ))
        XCTAssertTrue(DeviceCardPresentation.isOffline(
            appleReachability: [false],
            homeAssistantAvailable: false,
            hasIndependentAppleSource: true
        ))
    }

    func testAvailabilitySeparatesDirectAppleSourcesFromHomeAssistantProxy() {
        let cases: [(
            String, [Bool], Bool?, [Bool], Bool, Bool
        )] = [
            ("direct Apple wins over unavailable HA", [true], false, [true], true, false),
            ("healthy HA wins over unreachable direct Apple", [false], true, [true], true, false),
            ("unavailable HA wins over reachable proxy", [], false, [true], true, true),
            ("missing HA inventory fails closed for known proxy", [], nil, [true], true, true),
            ("healthy HA wins while proxy is unreachable", [], true, [false], true, false),
            ("unreachable direct Apple-only device is offline", [false], nil, [], false, true),
            ("reachable direct Apple-only device is online", [true], nil, [], false, false),
            ("unknown unlinked proxy retains legacy reachability", [], nil, [true], false, false),
        ]
        for (name, direct, homeAssistant, proxy, requiresHomeAssistant, expectedOffline) in cases {
            XCTAssertEqual(DeviceCardPresentation.isOffline(
                independentAppleReachability: direct,
                homeAssistantAvailable: homeAssistant,
                proxyAppleReachability: proxy,
                requiresHomeAssistantHealth: requiresHomeAssistant
            ), expectedOffline, name)
        }
    }

    func testOnlyActiveLightsReceiveAColourCardTreatment() {
        XCTAssertTrue(DeviceCardPresentation.shouldUseLightingColour(
            presentation: .active,
            hasActiveLight: true
        ))
        XCTAssertFalse(DeviceCardPresentation.shouldUseLightingColour(
            presentation: .available,
            hasActiveLight: true
        ))
        XCTAssertFalse(DeviceCardPresentation.shouldUseLightingColour(
            presentation: .active,
            hasActiveLight: false
        ))
    }

    func testRoomsNeedStrongEvidenceBeforeMerging() {
        let rooms = RoomReconciler.reconcile(
            appleRooms: [.init(id: "apple", name: "Kitchen")],
            homeAssistantAreas: [.init(id: "ha-kitchen", name: "Kitchen")],
            appleDevices: [],
            homeAssistantDevices: []
        )
        XCTAssertEqual(rooms.count, 1)
        XCTAssertEqual(rooms[0].homeAssistantAreaIDs, ["ha-kitchen"])
    }

    func testHomeAssistantRoomIdentitySurvivesDisplayNameChange() {
        let initial = RoomReconciler.reconcile(
            appleRooms: [],
            homeAssistantAreas: [.init(id: "area-bedroom", name: "Bedroom")],
            appleDevices: [],
            homeAssistantDevices: []
        )
        let renamed = RoomReconciler.reconcile(
            appleRooms: [],
            homeAssistantAreas: [.init(id: "area-bedroom", name: "Спальня")],
            appleDevices: [],
            homeAssistantDevices: []
        )

        XCTAssertEqual(initial.count, 1)
        XCTAssertEqual(renamed.count, 1)
        XCTAssertEqual(initial.first?.id, "ha:area-bedroom")
        XCTAssertEqual(renamed.first?.id, initial.first?.id)
        XCTAssertEqual(renamed.first?.homeAssistantAreaIDs, ["area-bedroom"])
        XCTAssertEqual(renamed.first?.name, "Спальня")
    }

    func testDuplicateHomeAssistantAreaNamesStaySeparate() {
        let rooms = RoomReconciler.reconcile(
            appleRooms: [.init(id: "apple-office", name: "Office")],
            homeAssistantAreas: [
                .init(id: "area-left", name: "Office"),
                .init(id: "area-right", name: "Office"),
            ],
            appleDevices: [],
            homeAssistantDevices: []
        )

        XCTAssertEqual(rooms.count, 3)
        XCTAssertEqual(Set(rooms.flatMap(\.homeAssistantAreaIDs)), Set(["area-left", "area-right"]))
    }

    func testDirectAppleAccessoryHasControlAuthority() {
        XCTAssertEqual(DeviceControlAuthority.resolve(
            independentAppleAccessoryIDs: ["apple-direct"],
            reachableIndependentAppleAccessoryIDs: ["apple-direct"],
            homeAssistantEntityID: "switch.desk",
            homeAssistantAvailable: true,
            homeAssistantHealthRequired: true,
            fallbackProxyAccessoryIDs: ["apple-proxy"],
            reachableProxyAccessoryIDs: ["apple-proxy"]
        ), .appleAccessory(id: "apple-direct"))
    }

    func testUnavailableHomeAssistantDeviceDisablesProxyFallback() {
        XCTAssertEqual(DeviceControlAuthority.resolve(
            independentAppleAccessoryIDs: [],
            reachableIndependentAppleAccessoryIDs: [],
            homeAssistantEntityID: "switch.shelly",
            homeAssistantAvailable: false,
            homeAssistantHealthRequired: true,
            fallbackProxyAccessoryIDs: ["apple-proxy"],
            reachableProxyAccessoryIDs: ["apple-proxy"]
        ), .homeAssistant(entityID: "switch.shelly", available: false))
    }

    func testUnreachableDirectAppleLightCannotSuppressHealthyHomeAssistant() {
        XCTAssertEqual(DeviceControlAuthority.resolve(
            independentAppleAccessoryIDs: ["apple-direct"],
            reachableIndependentAppleAccessoryIDs: [],
            homeAssistantEntityID: "light.desk",
            homeAssistantAvailable: true,
            homeAssistantHealthRequired: true,
            fallbackProxyAccessoryIDs: ["apple-proxy"],
            reachableProxyAccessoryIDs: ["apple-proxy"]
        ), .homeAssistant(entityID: "light.desk", available: true))
        XCTAssertTrue(DeviceCardPresentation.hasActivePower(
            independentApplePowerStates: [],
            homeAssistantPowerStates: [true],
            homeAssistantAvailable: true,
            homeAssistantProxyPowerStates: [false],
            requiresHomeAssistantHealth: true
        ))
        XCTAssertEqual(DeviceCardPresentation.authoritativeLightingValues(
            hasReachableIndependentAppleLight: false,
            independentAppleValues: [],
            homeAssistantAvailable: true,
            homeAssistantValues: [100],
            homeAssistantProxyValues: [40],
            requiresHomeAssistantHealth: true
        ), [100])
    }

    func testProxyIsFallbackOnlyWithoutHomeAssistantEntity() {
        XCTAssertEqual(DeviceControlAuthority.resolve(
            independentAppleAccessoryIDs: [],
            reachableIndependentAppleAccessoryIDs: [],
            homeAssistantEntityID: nil,
            homeAssistantAvailable: nil,
            homeAssistantHealthRequired: false,
            fallbackProxyAccessoryIDs: ["apple-proxy"],
            reachableProxyAccessoryIDs: ["apple-proxy"]
        ), .appleAccessory(id: "apple-proxy"))
        XCTAssertEqual(DeviceControlAuthority.resolve(
            independentAppleAccessoryIDs: [],
            reachableIndependentAppleAccessoryIDs: [],
            homeAssistantEntityID: nil,
            homeAssistantAvailable: nil,
            homeAssistantHealthRequired: true,
            fallbackProxyAccessoryIDs: ["apple-proxy"],
            reachableProxyAccessoryIDs: ["apple-proxy"]
        ), .unavailable)
    }

    func testControlAuthorityTruthTableCoversProviderLossAndDisagreement() {
        let cases: [(
            String, [String], Set<String>, String?, Bool?, Bool, [String], Set<String>, DeviceControlAuthority
        )] = [
            ("direct Apple wins", ["direct"], ["direct"], "switch.ha", true, true, ["proxy"], ["proxy"], .appleAccessory(id: "direct")),
            ("healthy HA wins when direct is unreachable", ["direct"], [], "switch.ha", true, true, ["proxy"], ["proxy"], .homeAssistant(entityID: "switch.ha", available: true)),
            ("unavailable HA stays selected but disabled", [], [], "switch.ha", false, true, ["proxy"], ["proxy"], .homeAssistant(entityID: "switch.ha", available: false)),
            ("known HA proxy without inventory is disabled", [], [], nil, nil, true, ["proxy"], ["proxy"], .unavailable),
            ("unlinked proxy retains legacy fallback", [], [], nil, nil, false, ["proxy"], ["proxy"], .appleAccessory(id: "proxy")),
            ("no reachable authority is unavailable", [], [], nil, nil, false, ["proxy"], [], .unavailable),
        ]
        for (name, direct, reachableDirect, entity, available, required, proxy, reachableProxy, expected) in cases {
            XCTAssertEqual(DeviceControlAuthority.resolve(
                independentAppleAccessoryIDs: direct,
                reachableIndependentAppleAccessoryIDs: reachableDirect,
                homeAssistantEntityID: entity,
                homeAssistantAvailable: available,
                homeAssistantHealthRequired: required,
                fallbackProxyAccessoryIDs: proxy,
                reachableProxyAccessoryIDs: reachableProxy
            ), expected, name)
        }
    }

    func testAmbiguousHomeAssistantChannelsDoNotSelectAnArbitraryTarget() {
        XCTAssertEqual(UnambiguousControlResolver.resolve(["channel-a"]), "channel-a")
        XCTAssertNil(UnambiguousControlResolver.resolve(["channel-a", "channel-b"]))
    }

    func testDanglingHomeAssistantAreaRemainsVisibleAsUnassigned() {
        XCTAssertTrue(HomeAssistantRoomPlacement.isUnassigned(
            areaID: "deleted-area",
            resolvedAreaIDs: ["living-room"]
        ))
        XCTAssertFalse(HomeAssistantRoomPlacement.isUnassigned(
            areaID: "living-room",
            resolvedAreaIDs: ["living-room"]
        ))
    }

    func testSelectedSourcesSurviveAnAutomaticLinkSplit() {
        XCTAssertTrue(DeviceSelectionPersistence.remainsAvailable(
            selectedAppleIDs: ["apple"],
            selectedHomeAssistantID: "ha",
            currentAppleIDs: ["apple"],
            currentHomeAssistantIDs: ["ha"]
        ))
        XCTAssertTrue(DeviceSelectionPersistence.remainsAvailable(
            selectedAppleIDs: ["apple"],
            selectedHomeAssistantID: "ha",
            currentAppleIDs: [],
            currentHomeAssistantIDs: ["ha"]
        ))
    }

    func testMutationRetryLedgerRetriesOnlyFailedTargets() {
        let apple = "rename:apple-accessory:new-name"
        let homeAssistant = "rename:ha-device:new-name"
        var ledger = MutationRetryLedger()
        ledger.recordSuccess(apple)

        XCTAssertEqual(ledger.pendingKeys(from: [apple, homeAssistant]), [homeAssistant])
        XCTAssertEqual(
            ledger.pendingKeys(from: ["rename:apple-accessory:changed-name"]),
            ["rename:apple-accessory:changed-name"]
        )
    }

    func testRoomLightRetryPersistsAcrossViewsAndRejectsConcurrentWriter() throws {
        let key = RoomLightRetryKey(homeID: "home", displayRoomID: "room", kind: .brightness)
        var registry = RoomLightRetryRegistry()
        let replaced = try XCTUnwrap(registry.begin(key: key, requestedValue: .brightness(20)))
        XCTAssertNil(registry.begin(key: key, requestedValue: .brightness(70)))
        registry.clear(key)
        let current = try XCTUnwrap(registry.begin(key: key, requestedValue: .brightness(70)))

        XCTAssertFalse(registry.finish(
            key: key,
            token: replaced,
            requestedValue: .brightness(20),
            result: BatchMutationResult(
                total: 1,
                succeeded: 0,
                failedTargets: [.init(source: .appleHome, id: "stale")]
            )
        ))
        XCTAssertTrue(registry.finish(
            key: key,
            token: current,
            requestedValue: .brightness(70),
            result: BatchMutationResult(
                total: 2,
                succeeded: 1,
                failedTargets: [.init(source: .homeAssistant, id: "light.current")]
            )
        ))

        let restored = try XCTUnwrap(registry.transactions[key])
        XCTAssertEqual(restored.requestedValue, .brightness(70))
        XCTAssertEqual(restored.failedAppleAccessoryIDs, [])
        XCTAssertEqual(restored.failedHomeAssistantEntityIDs, ["light.current"])
        XCTAssertEqual(BatchRetryScope.currentTargetIDs(
            failedIDs: restored.failedHomeAssistantEntityIDs,
            currentIDs: []
        ), [])
    }

    func testRejectedAttemptDoesNotInvalidateActiveOptimisticPreview() throws {
        var generation = CommandAttemptGeneration()
        let accepted = try XCTUnwrap(generation.accept("first-token"))
        XCTAssertTrue(generation.isCurrent(accepted.generation))
        XCTAssertNil(generation.accept(nil as String?))
        XCTAssertTrue(generation.isCurrent(accepted.generation))
    }

    func testDeviceManagementRetryRestoresDesiredValueAndSkipsConfirmedSource() throws {
        let scope = DeviceManagementRetryScope(
            kind: .rename,
            homeID: "home",
            appleAccessoryIDs: ["apple"],
            homeAssistantDeviceID: "ha"
        )
        let apple = "rename:apple:apple:Desk Lamp"
        let homeAssistant = "rename:ha:ha:Desk Lamp"
        var registry = DeviceManagementRetryRegistry()
        let first = try XCTUnwrap(registry.begin(
            scope: scope,
            actionKeys: [apple, homeAssistant],
            draft: .name("Desk Lamp")
        ))
        XCTAssertNil(registry.begin(
            scope: scope,
            actionKeys: [apple, homeAssistant],
            draft: .name("Desk Lamp")
        ))
        XCTAssertTrue(registry.finish(
            scope: scope,
            attempt: first,
            succeededKeys: [apple],
            failedKeys: [homeAssistant]
        ))

        XCTAssertEqual(try XCTUnwrap(registry.plan(for: scope)).draft, .name("Desk Lamp"))
        let splitHomeAssistantCard = DeviceManagementRetryScope(
            kind: .rename,
            homeID: "home",
            appleAccessoryIDs: [],
            homeAssistantDeviceID: "ha"
        )
        XCTAssertEqual(registry.resumableScope(matching: splitHomeAssistantCard), scope)
        let reopened = try XCTUnwrap(registry.begin(
            scope: scope,
            actionKeys: [apple, homeAssistant],
            draft: .name("Desk Lamp")
        ))
        XCTAssertEqual(reopened.pendingKeys, [homeAssistant])
        XCTAssertTrue(registry.finish(
            scope: scope,
            attempt: reopened,
            succeededKeys: [homeAssistant],
            failedKeys: []
        ))
        XCTAssertNil(registry.plan(for: scope))
        XCTAssertTrue(registry.ledger.succeededKeys.isEmpty)
    }

    func testChangedManagementDestinationStartsANewOperation() throws {
        let scope = DeviceManagementRetryScope(
            kind: .moveAppleHome,
            homeID: "home",
            appleAccessoryIDs: ["apple"],
            homeAssistantDeviceID: nil
        )
        var registry = DeviceManagementRetryRegistry()
        let first = try XCTUnwrap(registry.begin(
            scope: scope,
            actionKeys: ["move:apple:apple:kitchen"],
            draft: .destinationID("kitchen")
        ))
        XCTAssertTrue(registry.finish(
            scope: scope,
            attempt: first,
            succeededKeys: ["move:apple:apple:kitchen"],
            failedKeys: ["unrelated-failure"]
        ))

        let changed = try XCTUnwrap(registry.begin(
            scope: scope,
            actionKeys: ["move:apple:apple:office"],
            draft: .destinationID("office")
        ))
        XCTAssertEqual(changed.pendingKeys, ["move:apple:apple:office"])
    }

    func testHomePodProvenanceAndLocalTopologyOverridesNeedNoHouseholdIDsInCode() {
        XCTAssertTrue(SourceProvenanceClassifier.isNativeAppleHomeDevice(
            name: "Living Room HomePod mini",
            manufacturer: "Apple",
            model: "HomePod Mini"
        ))
        XCTAssertFalse(SourceProvenanceClassifier.isNativeAppleHomeDevice(
            name: "Living Room Sonos Era 100",
            manufacturer: "Sonos",
            model: "Era 100"
        ))
        XCTAssertFalse(SourceProvenanceClassifier.isNativeAppleHomeDevice(
            name: "HomePod-compatible speaker",
            manufacturer: "Third Party",
            model: "Speaker"
        ))
        XCTAssertTrue(SourceProvenanceClassifier.hasHomeAssistantProvenance(
            hasLinkedDevice: false,
            hasHomeAssistantProxyAccessory: true,
            isNativeAppleHomeDevice: false
        ), "An HA Bridge detector keeps its HA badge while direct inventory is unavailable")
        XCTAssertTrue(SourceProvenanceClassifier.hasHomeAssistantProvenance(
            hasLinkedDevice: true,
            hasHomeAssistantProxyAccessory: false,
            isNativeAppleHomeDevice: false
        ))
        XCTAssertFalse(SourceProvenanceClassifier.hasHomeAssistantProvenance(
            hasLinkedDevice: false,
            hasHomeAssistantProxyAccessory: false,
            isNativeAppleHomeDevice: false
        ))
        XCTAssertFalse(SourceProvenanceClassifier.hasHomeAssistantProvenance(
            hasLinkedDevice: true,
            hasHomeAssistantProxyAccessory: false,
            isNativeAppleHomeDevice: true
        ), "A native HomePod must not gain an HA badge merely because HA discovered it")

        let canonicalAppleID = "00000000-0000-0000-0000-000000000001"
        XCTAssertEqual(TopologyOverrideStore.validatedLinks([
            canonicalAppleID.lowercased(): "ha_device-1",
            "not-a-uuid": "ha_device-2",
            "00000000-0000-0000-0000-000000000002": "invalid.entity.id",
        ]), [canonicalAppleID: "ha_device-1"])

        let duplicateSame = "00000000-0000-0000-0000-00000000000A"
        XCTAssertTrue(TopologyOverrideStore.validatedLinks([
            duplicateSame: "ha_device-1",
            duplicateSame.lowercased(): "ha_device-1",
        ]).isEmpty)
        let duplicateDifferent = "00000000-0000-0000-0000-00000000000B"
        XCTAssertTrue(TopologyOverrideStore.validatedLinks([
            duplicateDifferent: "ha_device-1",
            duplicateDifferent.lowercased(): "ha_device-2",
        ]).isEmpty)
    }

    func testIntegrationHomeScopeUsesStableEvidenceWithoutDeprecatedPrimaryHome() {
        XCTAssertNil(IntegrationHomeResolver.resolve([
            .init(id: "home-a", hasBridgeEvidence: true),
            .init(id: "home-b", hasBridgeEvidence: true),
        ], persistedID: nil))
        XCTAssertEqual(IntegrationHomeResolver.resolve([
            .init(id: "home-a", hasBridgeEvidence: false),
            .init(id: "home-b", hasBridgeEvidence: false),
        ], persistedID: "home-b"), "home-b")
        XCTAssertEqual(IntegrationHomeResolver.resolve([
            .init(id: "only-home", hasBridgeEvidence: false),
        ], persistedID: nil), "only-home")
    }

    func testBatchMutationResultDoesNotHidePartialFailure() {
        let partial = BatchMutationResult(total: 3, succeeded: 2)
        XCTAssertEqual(partial.failed, 1)
        XCTAssertFalse(partial.isCompleteSuccess)

        XCTAssertTrue(BatchMutationResult(total: 3, succeeded: 3).isCompleteSuccess)
        XCTAssertFalse(BatchMutationResult(total: 0, succeeded: 0).isCompleteSuccess)
    }

    func testDashboardRootDistinguishesLoadingPermissionAndEmpty() {
        XCTAssertEqual(DashboardRootPresentation.resolve(
            appleInventoryReady: false,
            appleAuthorizationDetermined: false,
            appleAuthorized: false,
            homeAssistantInitialLoadSettled: false,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 0
        ), .loading)
        XCTAssertEqual(DashboardRootPresentation.resolve(
            appleInventoryReady: true,
            appleAuthorizationDetermined: true,
            appleAuthorized: false,
            homeAssistantInitialLoadSettled: true,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 0
        ), .permissionDenied)
        XCTAssertEqual(DashboardRootPresentation.resolve(
            appleInventoryReady: true,
            appleAuthorizationDetermined: true,
            appleAuthorized: true,
            homeAssistantInitialLoadSettled: true,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 0
        ), .empty)
        XCTAssertEqual(DashboardRootPresentation.resolve(
            appleInventoryReady: true,
            appleAuthorizationDetermined: false,
            appleAuthorized: false,
            homeAssistantInitialLoadSettled: true,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 0
        ), .loading)
        XCTAssertEqual(DashboardRootPresentation.resolve(
            appleInventoryReady: true,
            appleAuthorizationDetermined: true,
            appleAuthorized: false,
            homeAssistantInitialLoadSettled: false,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 0
        ), .loading)
    }

    func testHomeAssistantOnlyInventoryPresentsDashboardBeforeAppleHomeIsReady() {
        XCTAssertEqual(DashboardRootPresentation.resolve(
            appleInventoryReady: false,
            appleAuthorizationDetermined: false,
            appleAuthorized: false,
            homeAssistantInitialLoadSettled: false,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 1
        ), .dashboard)
    }

    func testSkippedAppleHomeProducesUsableEmptyDashboard() {
        XCTAssertEqual(DashboardRootPresentation.resolve(
            appleInventoryReady: false,
            appleAuthorizationDetermined: false,
            appleAuthorized: false,
            appleConnectionEnabled: false,
            homeAssistantInitialLoadSettled: true,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 0
        ), .empty)
    }

    func testOnboardingPolicyPresentsFreshAndInterruptedInstalls() {
        let noEvidence = OnboardingLegacyEvidence(
            hasHomeframePreferences: false,
            hasHomeAssistantConfiguration: false,
            hasPhilipsHueConfiguration: false
        )
        XCTAssertEqual(OnboardingPolicy.launchDecision(
            completedVersion: 0,
            hasInstallationMarker: false,
            legacyEvidence: noEvidence
        ), .present)
        XCTAssertEqual(OnboardingPolicy.launchDecision(
            completedVersion: 0,
            hasInstallationMarker: true,
            legacyEvidence: noEvidence
        ), .present)
        XCTAssertFalse(OnboardingPolicy.startsExternalIntegrations(for: .present))
    }

    func testOnboardingPolicyMigratesExistingInstallWithoutInterruptingIt() {
        let evidence = OnboardingLegacyEvidence(
            hasHomeframePreferences: true,
            hasHomeAssistantConfiguration: false,
            hasPhilipsHueConfiguration: false
        )
        XCTAssertEqual(OnboardingPolicy.launchDecision(
            completedVersion: 0,
            hasInstallationMarker: false,
            legacyEvidence: evidence
        ), .migrateLegacyInstall)
        XCTAssertTrue(OnboardingPolicy.startsExternalIntegrations(for: .migrateLegacyInstall))
    }

    func testCompletedOnboardingWinsOverStaleLegacyEvidence() {
        let noEvidence = OnboardingLegacyEvidence(
            hasHomeframePreferences: false,
            hasHomeAssistantConfiguration: false,
            hasPhilipsHueConfiguration: false
        )
        XCTAssertEqual(OnboardingPolicy.launchDecision(
            completedVersion: OnboardingPolicy.currentVersion,
            hasInstallationMarker: true,
            legacyEvidence: noEvidence
        ), .continueNormally)
        XCTAssertTrue(OnboardingPolicy.startsExternalIntegrations(for: .continueNormally))
    }

    func testIntegrationStatusRequiresLiveVerification() {
        XCTAssertEqual(IntegrationConnectionStatusResolver.homeAssistant(
            hasConfiguration: true,
            verified: false,
            configurationInProgress: false
        ), .configuredUnavailable)
        XCTAssertEqual(IntegrationConnectionStatusResolver.homeAssistant(
            hasConfiguration: true,
            verified: true,
            configurationInProgress: false
        ), .connected)
        XCTAssertEqual(IntegrationConnectionStatusResolver.homeAssistant(
            hasConfiguration: false,
            verified: false,
            configurationInProgress: true
        ), .connecting)
    }

    func testIntegrationStatusDistinguishesPermissionAndStoredHueConfiguration() {
        XCTAssertEqual(IntegrationConnectionStatusResolver.appleHome(
            connectionEnabled: true,
            authorizationDetermined: true,
            authorized: false
        ), .permissionDenied)
        XCTAssertEqual(IntegrationConnectionStatusResolver.appleHome(
            connectionEnabled: false,
            authorizationDetermined: false,
            authorized: false
        ), .notConnected)
        XCTAssertEqual(IntegrationConnectionStatusResolver.philipsHue(
            phase: .notConnected,
            hasStoredConfiguration: true
        ), .configuredUnavailable)
        XCTAssertEqual(IntegrationConnectionStatusResolver.philipsHue(
            phase: .ready,
            hasStoredConfiguration: true
        ), .connected)
    }

    func testSetupSummaryNeverMislabelsFailuresAsSkipped() {
        XCTAssertEqual(IntegrationSetupSummaryResolver.resolve(
            connectionStatus: .permissionDenied
        ), .failed)
        XCTAssertEqual(IntegrationSetupSummaryResolver.resolve(
            connectionStatus: .notConnected,
            attemptFailed: true
        ), .failed)
        XCTAssertEqual(IntegrationSetupSummaryResolver.resolve(
            connectionStatus: .notConnected
        ), .skipped)
        XCTAssertEqual(IntegrationSetupSummaryResolver.resolve(
            connectionStatus: .configuredUnavailable
        ), .saved)
    }

    func testCredentialTransferEnvelopeAcceptsOnlyBoundedExpiringProviderData() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let envelope = CredentialTransferEnvelope(
            identifier: "8b133ec8-67e6-4f27-b562-ebacbbf579d4",
            createdAt: now,
            expiresAt: now.addingTimeInterval(3_600),
            homeAssistant: Data("ha".utf8),
            philipsHue: Data("hue".utf8)
        )

        XCTAssertEqual(try envelope.validated(now: now), envelope)
        XCTAssertEqual(envelope.providers, [.homeAssistant, .philipsHue])

        let oversized = CredentialTransferEnvelope(
            createdAt: now,
            expiresAt: now.addingTimeInterval(3_600),
            homeAssistant: Data(repeating: 0x41, count: CredentialTransferEnvelope.maximumCredentialSize + 1),
            philipsHue: nil
        )
        XCTAssertThrowsError(try oversized.validated(now: now)) { error in
            XCTAssertEqual(error as? CredentialTransferError, .invalidPackage)
        }
    }

    func testCredentialTransferRejectsExpiredEmptyAndFuturePackages() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let expired = CredentialTransferEnvelope(
            createdAt: now.addingTimeInterval(-3_600),
            expiresAt: now,
            homeAssistant: Data("ha".utf8),
            philipsHue: nil
        )
        XCTAssertThrowsError(try expired.validated(now: now)) { error in
            XCTAssertEqual(error as? CredentialTransferError, .expired)
        }

        let empty = CredentialTransferEnvelope(
            createdAt: now,
            expiresAt: now.addingTimeInterval(3_600),
            homeAssistant: nil,
            philipsHue: nil
        )
        XCTAssertThrowsError(try empty.validated(now: now)) { error in
            XCTAssertEqual(error as? CredentialTransferError, .invalidPackage)
        }

        let future = CredentialTransferEnvelope(
            createdAt: now.addingTimeInterval(CredentialTransferEnvelope.maximumClockSkew + 1),
            expiresAt: now.addingTimeInterval(3_600),
            homeAssistant: Data("ha".utf8),
            philipsHue: nil
        )
        XCTAssertThrowsError(try future.validated(now: now)) { error in
            XCTAssertEqual(error as? CredentialTransferError, .invalidPackage)
        }
    }

    func testImportedHomeAssistantCredentialRotatesDeviceSessionIdentity() throws {
        let source = try JSONSerialization.data(withJSONObject: [
            "base_url": "http://homeassistant.local:8123",
            "token": "source-token",
            "generation": "mac-generation",
        ])

        let imported = try NativeHomeAssistantConfiguration.importedCandidate(source)

        XCTAssertEqual(imported.baseURL.absoluteString, "http://homeassistant.local:8123")
        XCTAssertEqual(imported.token, "source-token")
        XCTAssertNotEqual(imported.generation, "mac-generation")
        XCTAssertFalse(imported.generation.isEmpty)
    }

    func testTransferCompletionRequiresEveryIncludedProviderToVerify() {
        let complete = CredentialTransferImportResult(
            imported: [.homeAssistant, .philipsHue],
            failures: [:],
            homeAssistantEndpoint: "http://homeassistant.local:8123",
            hueSnapshot: nil,
            cleanupFailure: nil
        )
        XCTAssertTrue(complete.isComplete)

        let partial = CredentialTransferImportResult(
            imported: [.homeAssistant],
            failures: [.philipsHue: "Bridge unavailable"],
            homeAssistantEndpoint: "http://homeassistant.local:8123",
            hueSnapshot: nil,
            cleanupFailure: nil
        )
        XCTAssertFalse(partial.isComplete)

        let importedWithCleanupFailure = CredentialTransferImportResult(
            imported: [.homeAssistant, .philipsHue],
            failures: [:],
            homeAssistantEndpoint: "http://homeassistant.local:8123",
            hueSnapshot: nil,
            cleanupFailure: "iCloud Keychain unavailable"
        )
        XCTAssertTrue(importedWithCleanupFailure.isComplete)
        XCTAssertNotNil(importedWithCleanupFailure.cleanupFailure)
    }

    func testStateChangeCursorCarriesAStreamIdentityAndRemainsBackwardCompatible() throws {
        let current = try JSONDecoder().decode(
            HomeAssistantStateChange.self,
            from: Data(#"{"stream_id":"bridge-a","revision":3,"timed_out":false}"#.utf8)
        )
        XCTAssertEqual(current.streamID, "bridge-a")
        XCTAssertEqual(current.revision, 3)

        let previousBridge = try JSONDecoder().decode(
            HomeAssistantStateChange.self,
            from: Data(#"{"revision":3,"timed_out":false}"#.utf8)
        )
        XCTAssertNil(previousBridge.streamID)
    }

    func testHomeAssistantControlAvailabilityIsPerEntity() {
        XCTAssertFalse(HomeAssistantControl(
            entityID: "switch.channel_a",
            domain: "switch",
            state: "unavailable",
            brightness: nil
        ).available)
        XCTAssertTrue(HomeAssistantControl(
            entityID: "switch.channel_b",
            domain: "switch",
            state: "off",
            brightness: nil
        ).available)
    }

    func testLateHomeAssistantSnapshotCannotAuthorizeTheCurrentStream() {
        XCTAssertTrue(HomeAssistantSnapshotAuthority.accepts(
            responseStreamID: "current",
            currentStreamID: "current"
        ))
        XCTAssertFalse(HomeAssistantSnapshotAuthority.accepts(
            responseStreamID: "old",
            currentStreamID: "current"
        ))
        XCTAssertFalse(HomeAssistantMutationAuthority.permits(
            snapshotFresh: false,
            deviceAvailable: true,
            controlAvailable: true
        ))
    }

    func testMatchingRESTSnapshotRemainsReadOnlyUntilTheEventStreamIsHealthy() {
        XCTAssertFalse(HomeAssistantSnapshotAuthority.isFreshForMutation(
            streamAccepted: true,
            eventHealthKnown: false,
            eventStreamStale: false
        ))
        XCTAssertFalse(HomeAssistantSnapshotAuthority.isFreshForMutation(
            streamAccepted: true,
            eventHealthKnown: true,
            eventStreamStale: true
        ))
        XCTAssertTrue(HomeAssistantSnapshotAuthority.isFreshForMutation(
            streamAccepted: true,
            eventHealthKnown: true,
            eventStreamStale: false
        ))
    }

    func testNormalHomeAssistantEventKeepsPresentationOnlineWhileMutationsPause() {
        let accepted = HomeAssistantSnapshotFreshness.acceptedSnapshot(
            streamAccepted: true,
            eventHealthKnown: true,
            eventStreamStale: false
        )
        let ordinaryEvent = HomeAssistantEventPolicy.decide(
            connected: true,
            stale: false,
            timedOut: false,
            didRestart: false
        )

        let refreshing = accepted.applying(event: ordinaryEvent, didRestart: false)
        XCTAssertTrue(refreshing.presentation)
        XCTAssertFalse(refreshing.mutation)

        let disconnected = HomeAssistantEventPolicy.decide(
            connected: false,
            stale: true,
            timedOut: false,
            didRestart: false
        )
        XCTAssertEqual(
            refreshing.applying(event: disconnected, didRestart: false),
            .unavailable
        )
    }

    func testRoomLightRefreshKeepsConfirmedCurtainPositionVisibleButReadOnly() {
        let projection = SecondaryAppleTransportProjection.resolve(
            reachableIndependentIDs: [],
            hasHomeAssistantDevice: true,
            homeAssistantHealthRequired: true,
            homeAssistantPresentationAvailable: true,
            homeAssistantMutationAvailable: false,
            reachableProxyIDs: ["curtain-proxy"]
        )

        XCTAssertEqual(projection?.accessoryID, "curtain-proxy")
        XCTAssertEqual(projection?.mutationAllowed, false)

        let recovered = SecondaryAppleTransportProjection.resolve(
            reachableIndependentIDs: [],
            hasHomeAssistantDevice: true,
            homeAssistantHealthRequired: true,
            homeAssistantPresentationAvailable: true,
            homeAssistantMutationAvailable: true,
            reachableProxyIDs: ["curtain-proxy"]
        )
        XCTAssertEqual(recovered?.accessoryID, "curtain-proxy")
        XCTAssertEqual(recovered?.mutationAllowed, true)
    }

    func testServiceMutationRequiresConfirmedOutcomeAndMatchingGeneration() {
        let result = HomeAssistantServiceMutationResult(
            outcome: "confirmed",
            confirmed: true,
            entityID: "light.desk",
            requestedService: "turn_on",
            effectiveService: "turn_on",
            configurationGeneration: "generation-a"
        )
        XCTAssertTrue(result.confirms(
            entityID: "light.desk",
            service: "turn_on",
            generation: "generation-a"
        ))
        XCTAssertFalse(result.confirms(
            entityID: "light.other",
            service: "turn_on",
            generation: "generation-a"
        ))
        XCTAssertFalse(result.confirms(
            entityID: "light.desk",
            service: "turn_off",
            generation: "generation-a"
        ))
        XCTAssertFalse(result.confirms(
            entityID: "light.desk",
            service: "turn_on",
            generation: "generation-b"
        ))

        let unknown = HomeAssistantServiceMutationResult(
            outcome: "unknown",
            confirmed: false,
            entityID: "light.desk",
            requestedService: "turn_on",
            effectiveService: "turn_on",
            configurationGeneration: "generation-a"
        )
        XCTAssertFalse(unknown.confirms(
            entityID: "light.desk",
            service: "turn_on",
            generation: "generation-a"
        ))

        let mismatchedProtocol = HomeAssistantServiceMutationResult(
            outcome: "confirmed",
            confirmed: true,
            entityID: "light.desk",
            requestedService: "turn_on",
            effectiveService: "turn_off",
            configurationGeneration: "generation-a"
        )
        XCTAssertFalse(mismatchedProtocol.confirms(
            entityID: "light.desk",
            service: "turn_on",
            generation: "generation-a"
        ))
    }

    func testDashboardAndControlStateDecodeStableAuthorityIdentifiers() throws {
        let dashboard = try JSONDecoder().decode(
            HomeAssistantDashboard.self,
            from: Data(
                #"{"stream_id":"stream-a","configuration_generation":"generation-a","presence":{"areas":[],"devices":[]}}"#.utf8
            )
        )
        XCTAssertEqual(dashboard.streamID, "stream-a")
        XCTAssertEqual(dashboard.configurationGeneration, "generation-a")

        let control = try JSONDecoder().decode(
            HomeAssistantControlState.self,
            from: Data(
                #"{"entity_id":"light.desk","domain":"light","state":"on","available":true,"configuration_generation":"generation-a","brightness_pct":42}"#.utf8
            )
        )
        XCTAssertEqual(control.entityID, "light.desk")
        XCTAssertEqual(control.configurationGeneration, "generation-a")
        XCTAssertEqual(control.brightness, 42)
    }

    func testZeroBrightnessUsesPowerOffSemantics() {
        XCTAssertEqual(
            HomeAssistantLightCommandPlan.brightness(0),
            .init(service: "turn_off", brightness: nil)
        )
        XCTAssertEqual(
            HomeAssistantLightCommandPlan.brightness(64.6),
            .init(service: "turn_on", brightness: 65)
        )
    }

    func testUnassignedHomeAssistantDeviceRemainsVisibleToAssignmentFlow() {
        // The screen derives an Unassigned section from this state. Keeping the
        // model valid without an area prevents new HA-only devices disappearing
        // before the user has a chance to assign one.
        let device = HomeAssistantDevice(
            id: "ha-only",
            name: "New switch",
            areaID: nil,
            area: nil,
            matchTerms: [],
            weakTerms: [],
            capabilities: [],
            readings: [],
            details: [],
            controls: [],
            available: true,
            manufacturer: nil,
            model: nil,
            providerDomains: nil
        )
        XCTAssertNil(device.area)
        XCTAssertTrue(device.available)
    }

    func testSceneCaptureUsesDirectAppleLightInsteadOfItsHomeAssistantProxy() {
        let targets = SceneLightTargetAuthority.accessoryIDs(in: [
            SceneLightDeviceCandidates(
                hasHomeAssistantDevice: true,
                accessories: [
                    .init(id: "direct", isHomeAssistantProxy: false, isReachable: true, isLighting: true),
                    .init(id: "proxy", isHomeAssistantProxy: true, isReachable: true, isLighting: true),
                ]
            ),
            SceneLightDeviceCandidates(
                hasHomeAssistantDevice: true,
                accessories: [
                    .init(id: "ha-exported", isHomeAssistantProxy: true, isReachable: true, isLighting: true),
                ]
            ),
        ])
        XCTAssertEqual(targets, ["direct"])
    }

    func testSceneTargetRevalidationRejectsMissingAccessory() {
        XCTAssertTrue(SceneTargetRevalidation.accepts(
            requestedIDs: ["light-a", "light-b"],
            resolvedIDs: ["light-a", "light-b"]
        ))
        XCTAssertFalse(SceneTargetRevalidation.accepts(
            requestedIDs: ["light-a", "light-b"],
            resolvedIDs: ["light-a"]
        ))
    }

    func testSceneCreationGateNormalizesDuplicateRequestAcrossViewRecreation() throws {
        let first = try XCTUnwrap(SceneCreationKey(
            homeID: "home",
            sceneName: "  ÉVENING   Glow ",
            targetAccessoryIDs: ["light-b", "light-a"]
        ))
        let reopened = try XCTUnwrap(SceneCreationKey(
            homeID: "home",
            sceneName: "evening glow",
            targetAccessoryIDs: ["light-a", "light-b"]
        ))
        XCTAssertEqual(first, reopened)
        XCTAssertNotEqual(first, SceneCreationKey(
            homeID: "other-home",
            sceneName: "evening glow",
            targetAccessoryIDs: ["light-a", "light-b"]
        ))
        XCTAssertNotEqual(first, SceneCreationKey(
            homeID: "home",
            sceneName: "morning glow",
            targetAccessoryIDs: ["light-a", "light-b"]
        ))
        XCTAssertNotEqual(first, SceneCreationKey(
            homeID: "home",
            sceneName: "evening glow",
            targetAccessoryIDs: ["light-a"]
        ))

        var gate = SceneCreationGate()
        XCTAssertTrue(gate.begin(first))
        XCTAssertTrue(gate.isPending(homeID: "home", targetAccessoryIDs: ["light-a", "light-b"]))
        XCTAssertFalse(gate.begin(reopened))
        gate.end(first)
        XCTAssertTrue(gate.begin(reopened))
    }

    private static func accessory(
        id: String,
        name: String,
        isHomeAssistantProxy: Bool
    ) -> AccessorySnapshot {
        AccessorySnapshot(
            id: id,
            name: name,
            roomID: "bedroom",
            room: "Bedroom",
            category: "generic",
            reachable: true,
            bridged: isHomeAssistantProxy,
            bridge: isHomeAssistantProxy ? "Home Assistant Bridge" : nil,
            bridgeID: nil,
            bridgeManufacturer: isHomeAssistantProxy ? "Home Assistant" : nil,
            bridgeModel: nil,
            isHomeAssistantProxy: isHomeAssistantProxy,
            manufacturer: nil,
            model: nil,
            hasPowerControl: false,
            powerState: nil,
            hasCoverControl: false,
            coverPosition: nil,
            hasBrightnessControl: false,
            brightness: nil,
            hasColorControl: false,
            hue: nil,
            saturation: nil,
            hasColorTemperatureControl: false,
            colorTemperature: nil,
            colorTemperatureMinimum: nil,
            colorTemperatureMaximum: nil,
            details: [],
            services: []
        )
    }

}

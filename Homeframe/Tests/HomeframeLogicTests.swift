import Foundation

@main
enum HomeframeLogicTests {
    static func main() {
        automatedTestRuntimeSuppressesEveryAutomaticIntegration()
        productionRuntimeHonorsRequestedIntegrationStartup()
        alertSupportLaunchRequiresExplicitProductionArgument()
        directAppleAccessoryHasControlAuthority()
        unavailableHomeAssistantDeviceDisablesItsProxyFallback()
        proxyIsOnlyAFallbackWithoutAHomeAssistantEntity()
        knownHomeAssistantProxyWithoutLiveInventoryHasNoControlAuthority()
        controlAuthorityTruthTableCoversEveryProviderState()
        proxyTransportRequiresTheExactHomeAssistantControlToBeHealthy()
        unrelatedHomeAssistantMutationNeverRemovesConfirmedCoverPresentation()
        ambiguousHomeAssistantChannelsNeverPickAnArbitraryControl()
        danglingHomeAssistantAreaRemainsVisibleAsUnassigned()
        sourceSelectionSurvivesAnAutomaticLinkSplit()
        retryTargetsOnlyFailedMutations()
        changedReplacementValueIsANewMutation()
        rejectedAttemptDoesNotInvalidateTheActivePreview()
        roomRetrySurvivesViewRecreationAndRejectsLateResults()
        managementRetrySurvivesReopenWithItsDesiredDestination()
        managementMutationSurvivesViewRecreation()
        sceneCaptureExcludesHomeAssistantProxyWhenDirectLightExists()
        sceneCaptureRejectsAStalePartialTargetSet()
        sceneCreationGateSurvivesViewRecreation()
        batchMutationReportsPartialSuccess()
        retryCannotActuateATargetThatLeftTheRoom()
        dashboardDistinguishesLoadingPermissionAndEmptyStates()
        homeAssistantInventoryCanPresentWithoutAppleHome()
        emptyAppleHomeDoesNotCreateAnEmptyDashboard()
        integrationScopeRefusesTwoBridgeBackedHomes()
        sourceProvenanceAndTopologyOverridesArePortable()
        appleHomeAlertExportKeepsOnlyCanonicalSafetyEntities()
        appleHomeAlertExportFailsClosedForAmbiguousOrBroadSelections()
        hueBridgeProviderUsesBridgeMetadataNotAccessoryName()
        verifiedTopologyKeepsProxyFragmentsGroupedOffline()
        verifiedTopologyIsScopedAndMigratesPhysicalGroupsAtomically()
        presentationTopologySurvivesMissingHomeAssistantAuthority()
        selectionNeverMatchesTwoMissingProviderIdentifiers()
        sensorDetailsSurviveProviderReconnectWithoutDuplicatingRows()
        staleProviderTelemetryNeverLooksLive()
        quietEventStreamHasNoApplicationDeadline()
        homeAssistantMessageIDsNeverRepeatAcrossConcurrentCallers()
        userActionFailuresSuspendAutomaticHomeAssistantRefreshes()
        configuredIntegrationsRequestLocalNetworkPermission()
        permissionDenialEndsTheConnectionWaitImmediately()
        timedOutEventStillCarriesDisconnectedHealth()
        healthyTimeoutDoesNotTriggerAnInventoryRead()
        lateHomeAssistantSnapshotCannotAuthorizeTheNewStream()
        normalHomeAssistantEventKeepsPresentationOnlineWhileMutationsPause()
        eventStreamHealthIsRequiredForHomeAssistantMutations()
        staleHomeAssistantSnapshotIsReadOnly()
        integrationStatusMatrixNeverConfusesConfigurationWithVerification()
        setupSummaryNeverCallsPermissionOrConnectionFailureSkipped()
        print("HomeframeLogicTests passed")
    }

    private static func automatedTestRuntimeSuppressesEveryAutomaticIntegration() {
        precondition(AppRuntimeEnvironment.isAutomatedTest(environment: [
            "HOMEFRAME_AUTOMATED_TESTS": "1",
        ]))
        precondition(IntegrationStartupPolicy.resolve(
            requestedAppleHome: true,
            requestedExternalIntegrations: true,
            isAutomatedTest: true
        ) == IntegrationStartupPolicy(startAppleHome: false, startExternalIntegrations: false))
    }

    private static func productionRuntimeHonorsRequestedIntegrationStartup() {
        precondition(!AppRuntimeEnvironment.isAutomatedTest(environment: [:]))
        precondition(IntegrationStartupPolicy.resolve(
            requestedAppleHome: true,
            requestedExternalIntegrations: false,
            isAutomatedTest: false
        ) == IntegrationStartupPolicy(startAppleHome: true, startExternalIntegrations: false))
    }

    private static func alertSupportLaunchRequiresExplicitProductionArgument() {
        precondition(!HomeKitAlertSupportLaunchPolicy.shouldRun(
            arguments: ["Homeframe"],
            isAutomatedTest: false
        ))
        precondition(HomeKitAlertSupportLaunchPolicy.shouldRun(
            arguments: ["Homeframe", HomeKitAlertSupportLaunchPolicy.argument],
            isAutomatedTest: false
        ))
        precondition(!HomeKitAlertSupportLaunchPolicy.shouldRun(
            arguments: ["Homeframe", HomeKitAlertSupportLaunchPolicy.argument],
            isAutomatedTest: true
        ))
    }

    private static func hueBridgeProviderUsesBridgeMetadataNotAccessoryName() {
        precondition(AppleHomeBridgeProvider.isPhilipsHue(
            bridgeName: "Philips Hue Bridge",
            bridgeManufacturer: nil,
            bridgeModel: nil
        ))
        precondition(AppleHomeBridgeProvider.isPhilipsHue(
            bridgeName: nil,
            bridgeManufacturer: "Signify Netherlands B.V.",
            bridgeModel: "Hue Bridge"
        ))
        precondition(!AppleHomeBridgeProvider.isPhilipsHue(
            bridgeName: "Bedroom Bridge",
            bridgeManufacturer: "Example",
            bridgeModel: "Bridge"
        ))
    }

    private static func appleHomeAlertExportKeepsOnlyCanonicalSafetyEntities() {
        let current = HomeKitBridgeEntitySelection(
            mode: "bridge",
            includeExcludeMode: "include",
            domains: ["switch"],
            entities: ["switch.shelly"]
        )
        let descriptors = [
            HomeAssistantAlertEntityDescriptor(
                entityID: "binary_sensor.front_door",
                deviceID: "door-device",
                deviceClass: "door",
                disabled: false,
                diagnostic: false
            ),
            HomeAssistantAlertEntityDescriptor(
                entityID: "binary_sensor.leak",
                deviceID: "leak-device",
                deviceClass: "moisture",
                disabled: false,
                diagnostic: false
            ),
            HomeAssistantAlertEntityDescriptor(
                entityID: "binary_sensor.smoke",
                deviceID: "combined-alarm",
                deviceClass: "smoke",
                disabled: false,
                diagnostic: false
            ),
            HomeAssistantAlertEntityDescriptor(
                entityID: "sensor.carbon_monoxide",
                deviceID: "combined-alarm",
                deviceClass: "carbon_monoxide",
                disabled: false,
                diagnostic: false
            ),
            HomeAssistantAlertEntityDescriptor(
                entityID: "binary_sensor.front_door_tamper",
                deviceID: "door-device",
                deviceClass: "tamper",
                disabled: false,
                diagnostic: true
            ),
            HomeAssistantAlertEntityDescriptor(
                entityID: "sensor.smoke_detector_temperature",
                deviceID: "combined-alarm",
                deviceClass: "temperature",
                disabled: false,
                diagnostic: true
            ),
        ]
        guard case .success(let plan) = HomeKitAlertSelectionPlanner.makePlan(
            current: current,
            descriptors: descriptors
        ) else { preconditionFailure("Expected an alert export plan") }
        precondition(plan.alertEntityIDs == [
            "binary_sensor.front_door",
            "binary_sensor.leak",
            "binary_sensor.smoke",
            "sensor.carbon_monoxide",
        ])
        precondition(plan.targetEntityIDs == plan.alertEntityIDs + ["switch.shelly"])
        precondition(plan.addedCount == 4)
        precondition(HomeKitAlertSelectionPlanner.domains(for: plan.targetEntityIDs) == [
            "binary_sensor", "sensor", "switch",
        ])
    }

    private static func appleHomeAlertExportFailsClosedForAmbiguousOrBroadSelections() {
        let broad = HomeKitBridgeEntitySelection(
            mode: "bridge",
            includeExcludeMode: "include",
            domains: ["binary_sensor"],
            entities: []
        )
        let smoke = HomeAssistantAlertEntityDescriptor(
            entityID: "binary_sensor.smoke",
            deviceID: "alarm",
            deviceClass: "smoke",
            disabled: false,
            diagnostic: false
        )
        precondition(HomeKitAlertSelectionPlanner.makePlan(
            current: broad,
            descriptors: [smoke]
        ) == .failure(.broadDomainSelection))

        let explicit = HomeKitBridgeEntitySelection(
            mode: "bridge",
            includeExcludeMode: "include",
            domains: [],
            entities: []
        )
        let duplicateAlias = HomeAssistantAlertEntityDescriptor(
            entityID: "binary_sensor.smoke_secondary",
            deviceID: "alarm",
            deviceClass: "smoke",
            disabled: false,
            diagnostic: false
        )
        precondition(HomeKitAlertSelectionPlanner.makePlan(
            current: explicit,
            descriptors: [smoke, duplicateAlias]
        ) == .failure(.ambiguousPhysicalSensor([
            "binary_sensor.smoke", "binary_sensor.smoke_secondary",
        ])))
    }

    private static func sensorDetailsSurviveProviderReconnectWithoutDuplicatingRows() {
        let appleFallback = [
            DeviceDetail(name: "Smoke", state: "off", unit: "", deviceClass: "smoke"),
            DeviceDetail(name: "Tamper", state: "off", unit: "", deviceClass: "tamper"),
            DeviceDetail(name: "Smoke duplicate", state: "on", unit: "", deviceClass: "smoke"),
        ]
        precondition(DeviceDetailReconciler.merge(
            authoritative: [],
            fallback: appleFallback
        ) == Array(appleFallback.prefix(2)))

        let homeAssistantSmoke = DeviceDetail(
            name: "Smoke",
            state: "on",
            unit: "",
            deviceClass: "smoke"
        )
        precondition(DeviceDetailReconciler.merge(
            authoritative: [homeAssistantSmoke],
            fallback: appleFallback
        ) == [homeAssistantSmoke, appleFallback[1]])

        precondition(AppleHomeSensorStateNormalizer.binaryState(rawValue: 0) == "off")
        precondition(AppleHomeSensorStateNormalizer.binaryState(rawValue: 1) == "on")
        precondition(AppleHomeSensorStateNormalizer.binaryState(rawValue: 2) == nil)
        precondition(AppleHomeSensorStateNormalizer.binaryState(rawValue: .nan) == nil)
        precondition(AppleHomeSensorStateNormalizer.measurement(rawValue: 23.5) == 23.5)
        precondition(AppleHomeSensorStateNormalizer.measurement(rawValue: .infinity) == nil)
        precondition(AppleHomeSensorStateNormalizer.airQuality(rawValue: 1) == "excellent")
        precondition(AppleHomeSensorStateNormalizer.airQuality(rawValue: 2) == "good")
        precondition(AppleHomeSensorStateNormalizer.airQuality(rawValue: 3) == "moderate")
        precondition(AppleHomeSensorStateNormalizer.airQuality(rawValue: 4) == "inferior")
        precondition(AppleHomeSensorStateNormalizer.airQuality(rawValue: 5) == "poor")
        precondition(AppleHomeSensorStateNormalizer.airQuality(rawValue: 0) == nil)
        precondition(AppleHomeSensorStateNormalizer.airQuality(rawValue: 6) == nil)
        precondition(AppleHomeSensorStateNormalizer.airQuality(rawValue: .nan) == nil)
    }

    private static func staleProviderTelemetryNeverLooksLive() {
        precondition(LiveTelemetryAuthority.usesAuthoritativeProvider(
            snapshotFresh: true,
            deviceAvailable: true,
            hasValues: true
        ))
        precondition(!LiveTelemetryAuthority.usesAuthoritativeProvider(
            snapshotFresh: false,
            deviceAvailable: true,
            hasValues: true
        ))
        precondition(!LiveTelemetryAuthority.usesAuthoritativeProvider(
            snapshotFresh: true,
            deviceAvailable: false,
            hasValues: true
        ))
        precondition(!LiveTelemetryAuthority.usesAuthoritativeProvider(
            snapshotFresh: true,
            deviceAvailable: true,
            hasValues: false
        ))
    }

    private static func quietEventStreamHasNoApplicationDeadline() {
        precondition(HomeAssistantEventReceivePolicy.applicationTimeout == nil)
        precondition(HomeAssistantRecoveryAction.retry != .openSystemSettings)
        precondition(HomeAssistantRecoveryAction.openSystemSettings != .reconfigure)
    }

    private static func homeAssistantMessageIDsNeverRepeatAcrossConcurrentCallers() {
        let allocator = HomeAssistantMessageIDAllocator(seed: 500)
        let lock = NSLock()
        var values: [Int] = []
        DispatchQueue.concurrentPerform(iterations: 1_000) { _ in
            let value = allocator.take()
            lock.lock()
            values.append(value)
            lock.unlock()
        }
        precondition(values.count == 1_000)
        precondition(Set(values).count == values.count)
        precondition(values.min() == 500)
        precondition(values.max() == 1_499)
    }

    private static func userActionFailuresSuspendAutomaticHomeAssistantRefreshes() {
        precondition(HomeAssistantAutomaticRefreshPolicy.allows(
            hasVisibleFailure: false,
            recoveryAction: .openSystemSettings
        ))
        precondition(!HomeAssistantAutomaticRefreshPolicy.allows(
            hasVisibleFailure: true,
            recoveryAction: .openSystemSettings
        ))
        precondition(!HomeAssistantAutomaticRefreshPolicy.allows(
            hasVisibleFailure: true,
            recoveryAction: .reconfigure
        ))
        precondition(HomeAssistantAutomaticRefreshPolicy.allows(
            hasVisibleFailure: true,
            recoveryAction: .retry
        ))
    }

    private static func configuredIntegrationsRequestLocalNetworkPermission() {
        precondition(LocalNetworkPermissionRequestPolicy.shouldRequest(
            startsExternalIntegrations: true,
            homeAssistantConfigured: true,
            hueConfigured: false
        ))
        precondition(LocalNetworkPermissionRequestPolicy.shouldRequest(
            startsExternalIntegrations: true,
            homeAssistantConfigured: false,
            hueConfigured: true
        ))
        precondition(!LocalNetworkPermissionRequestPolicy.shouldRequest(
            startsExternalIntegrations: true,
            homeAssistantConfigured: false,
            hueConfigured: false
        ))
        precondition(!LocalNetworkPermissionRequestPolicy.shouldRequest(
            startsExternalIntegrations: false,
            homeAssistantConfigured: true,
            hueConfigured: true
        ))
    }

    private static func permissionDenialEndsTheConnectionWaitImmediately() {
        precondition(HomeAssistantConnectionWaitPolicy.shouldWait(
            connected: false,
            localNetworkPermissionDenied: false,
            beforeDeadline: true
        ))
        precondition(!HomeAssistantConnectionWaitPolicy.shouldWait(
            connected: false,
            localNetworkPermissionDenied: true,
            beforeDeadline: true
        ))
        precondition(!HomeAssistantConnectionWaitPolicy.shouldWait(
            connected: true,
            localNetworkPermissionDenied: false,
            beforeDeadline: true
        ))
    }

    private static func verifiedTopologyKeepsProxyFragmentsGroupedOffline() {
        let curtain = "00000000-0000-0000-0000-000000000010"
        let window = "00000000-0000-0000-0000-000000000011"
        let merged = TopologyOverrideStore.mergingVerifiedLinks(
            existing: [curtain: "old-device"],
            verified: [curtain: "curtain-device", window: "curtain-device"]
        )
        precondition(merged == [
            curtain: "curtain-device",
            window: "curtain-device",
        ])
        precondition(ProxyPresentationGroupResolver.resolve(
            isHomeAssistantProxy: true,
            liveHomeAssistantDeviceID: nil,
            persistedPhysicalGroupID: "curtain-device"
        ) == "curtain-device")
        precondition(ProxyPresentationGroupResolver.resolve(
            isHomeAssistantProxy: false,
            liveHomeAssistantDeviceID: nil,
            persistedPhysicalGroupID: "stale-device"
        ) == nil)
        precondition(ProxyPresentationGroupResolver.resolve(
            isHomeAssistantProxy: true,
            liveHomeAssistantDeviceID: "fresh-device",
            persistedPhysicalGroupID: "stale-device"
        ) == "fresh-device")
    }

    private static func verifiedTopologyIsScopedAndMigratesPhysicalGroupsAtomically() {
        let suite = "HomeframeLogicTests.topology.\(UUID().uuidString)"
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
        let migrated = TopologyOverrideStore.persistVerifiedLinks(
            [curtain: "new-curtain"],
            scope: scope,
            defaults: defaults
        )
        precondition(migrated == [
            curtain: "new-curtain",
            window: "new-curtain",
        ])
        precondition(TopologyOverrideStore.mergingVerifiedLinks(
            existing: [curtain: "old-curtain", window: "old-curtain"],
            verified: [curtain: "new-left", window: "new-right"]
        ) == [curtain: "new-left", window: "new-right"])
        precondition(defaults.object(forKey: TopologyOverrideStore.homeAssistantLinksKey) == nil)
        precondition(TopologyOverrideStore.homeAssistantDeviceLinks(
            scope: .init(configurationGeneration: "generation-b", appleHomeID: "home-a"),
            defaults: defaults
        ).isEmpty)
        precondition(TopologyOverrideStore.homeAssistantDeviceLinks(
            scope: .init(configurationGeneration: "generation-a", appleHomeID: "home-b"),
            defaults: defaults
        ).isEmpty)
    }

    private static func presentationTopologySurvivesMissingHomeAssistantAuthority() {
        let suite = "HomeframeLogicTests.presentation-topology.\(UUID().uuidString)"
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
        precondition(copied[curtain] == copied[window])
        precondition(copied[humidity] == copied[temperature])
        defaults.removeObject(forKey: TopologyOverrideStore.homeAssistantLinksKey)

        // No HA generation exists here. Presentation identity must still be
        // available, while generation-scoped authority remains unavailable.
        precondition(TopologyOverrideStore.physicalPresentationGroupIDs(
            appleHomeID: "apple-home-a",
            defaults: defaults
        ) == copied)
        precondition(TopologyOverrideStore.homeAssistantDeviceLinks(
            scope: .init(configurationGeneration: "missing-generation", appleHomeID: "apple-home-a"),
            defaults: defaults
        ).isEmpty)
        precondition(TopologyOverrideStore.physicalPresentationGroupIDs(
            appleHomeID: "apple-home-b",
            defaults: defaults
        ).isEmpty)
    }

    private static func selectionNeverMatchesTwoMissingProviderIdentifiers() {
        precondition(!PhysicalDeviceSelectionResolver.matches(
            selectedAppleIDs: ["apple-a"],
            selectedHomeAssistantID: nil,
            currentAppleIDs: ["apple-b"],
            currentHomeAssistantID: nil
        ))
        precondition(PhysicalDeviceSelectionResolver.matches(
            selectedAppleIDs: ["apple-a"],
            selectedHomeAssistantID: nil,
            currentAppleIDs: ["apple-a", "apple-fragment"],
            currentHomeAssistantID: nil
        ))
        precondition(PhysicalDeviceSelectionResolver.matches(
            selectedAppleIDs: [],
            selectedHomeAssistantID: "ha-a",
            currentAppleIDs: [],
            currentHomeAssistantID: "ha-a"
        ))
    }

    private static func setupSummaryNeverCallsPermissionOrConnectionFailureSkipped() {
        precondition(IntegrationSetupSummaryResolver.resolve(
            connectionStatus: .permissionDenied
        ) == .failed)
        precondition(IntegrationSetupSummaryResolver.resolve(
            connectionStatus: .notConnected,
            attemptFailed: true
        ) == .failed)
        precondition(IntegrationSetupSummaryResolver.resolve(
            connectionStatus: .notConnected
        ) == .skipped)
        precondition(IntegrationSetupSummaryResolver.resolve(
            connectionStatus: .configuredUnavailable
        ) == .saved)
        precondition(IntegrationSetupSummaryResolver.resolve(
            connectionStatus: .connecting
        ) == .pending)
        precondition(IntegrationSetupSummaryResolver.resolve(
            connectionStatus: .connected
        ) == .connected)
    }

    private static func integrationStatusMatrixNeverConfusesConfigurationWithVerification() {
        precondition(IntegrationConnectionStatusResolver.appleHome(
            connectionEnabled: false,
            authorizationDetermined: false,
            authorized: false
        ) == .notConnected)
        precondition(IntegrationConnectionStatusResolver.appleHome(
            connectionEnabled: true,
            authorizationDetermined: false,
            authorized: false
        ) == .connecting)
        precondition(IntegrationConnectionStatusResolver.appleHome(
            connectionEnabled: true,
            authorizationDetermined: true,
            authorized: false
        ) == .permissionDenied)
        precondition(IntegrationConnectionStatusResolver.appleHome(
            connectionEnabled: true,
            authorizationDetermined: true,
            authorized: true
        ) == .connected)

        precondition(IntegrationConnectionStatusResolver.homeAssistant(
            hasConfiguration: false,
            verified: false,
            configurationInProgress: false
        ) == .notConnected)
        precondition(IntegrationConnectionStatusResolver.homeAssistant(
            hasConfiguration: false,
            verified: false,
            configurationInProgress: true
        ) == .connecting)
        precondition(IntegrationConnectionStatusResolver.homeAssistant(
            hasConfiguration: true,
            verified: false,
            configurationInProgress: false
        ) == .configuredUnavailable)
        precondition(IntegrationConnectionStatusResolver.homeAssistant(
            hasConfiguration: true,
            verified: true,
            configurationInProgress: false
        ) == .connected)

        precondition(IntegrationConnectionStatusResolver.philipsHue(
            phase: .notConnected,
            hasStoredConfiguration: false
        ) == .notConnected)
        precondition(IntegrationConnectionStatusResolver.philipsHue(
            phase: .connecting,
            hasStoredConfiguration: false
        ) == .connecting)
        precondition(IntegrationConnectionStatusResolver.philipsHue(
            phase: .ready,
            hasStoredConfiguration: true
        ) == .connected)
        precondition(IntegrationConnectionStatusResolver.philipsHue(
            phase: .stale,
            hasStoredConfiguration: true
        ) == .configuredUnavailable)
        precondition(IntegrationConnectionStatusResolver.philipsHue(
            phase: .failed,
            hasStoredConfiguration: true
        ) == .configuredUnavailable)
        precondition(IntegrationConnectionStatusResolver.philipsHue(
            phase: .failed,
            hasStoredConfiguration: false
        ) == .notConnected)
    }

    private static func directAppleAccessoryHasControlAuthority() {
        let authority = DeviceControlAuthority.resolve(
            independentAppleAccessoryIDs: ["apple-direct"],
            reachableIndependentAppleAccessoryIDs: ["apple-direct"],
            homeAssistantEntityID: "switch.desk",
            homeAssistantAvailable: true,
            homeAssistantHealthRequired: true,
            fallbackProxyAccessoryIDs: ["apple-proxy"],
            reachableProxyAccessoryIDs: ["apple-proxy"]
        )
        precondition(authority == .appleAccessory(id: "apple-direct"))
    }

    private static func unavailableHomeAssistantDeviceDisablesItsProxyFallback() {
        let authority = DeviceControlAuthority.resolve(
            independentAppleAccessoryIDs: [],
            reachableIndependentAppleAccessoryIDs: [],
            homeAssistantEntityID: "switch.shelly",
            homeAssistantAvailable: false,
            homeAssistantHealthRequired: true,
            fallbackProxyAccessoryIDs: ["apple-proxy"],
            reachableProxyAccessoryIDs: ["apple-proxy"]
        )
        precondition(authority == .homeAssistant(entityID: "switch.shelly", available: false))
    }

    private static func proxyIsOnlyAFallbackWithoutAHomeAssistantEntity() {
        let authority = DeviceControlAuthority.resolve(
            independentAppleAccessoryIDs: [],
            reachableIndependentAppleAccessoryIDs: [],
            homeAssistantEntityID: nil,
            homeAssistantAvailable: nil,
            homeAssistantHealthRequired: false,
            fallbackProxyAccessoryIDs: ["apple-proxy"],
            reachableProxyAccessoryIDs: ["apple-proxy"]
        )
        precondition(authority == .appleAccessory(id: "apple-proxy"))
    }

    private static func knownHomeAssistantProxyWithoutLiveInventoryHasNoControlAuthority() {
        let authority = DeviceControlAuthority.resolve(
            independentAppleAccessoryIDs: [],
            reachableIndependentAppleAccessoryIDs: [],
            homeAssistantEntityID: nil,
            homeAssistantAvailable: nil,
            homeAssistantHealthRequired: true,
            fallbackProxyAccessoryIDs: ["apple-proxy"],
            reachableProxyAccessoryIDs: ["apple-proxy"]
        )
        precondition(authority == .unavailable)
        precondition(SecondaryAppleTransportAuthority.resolve(
            reachableIndependentIDs: [],
            hasHomeAssistantDevice: false,
            homeAssistantHealthRequired: true,
            homeAssistantControlAvailable: nil,
            reachableProxyIDs: ["apple-proxy"]
        ) == nil)
    }

    private static func controlAuthorityTruthTableCoversEveryProviderState() {
        let cases: [(
            name: String,
            direct: [String],
            reachableDirect: Set<String>,
            homeAssistantEntity: String?,
            homeAssistantAvailable: Bool?,
            requiresHomeAssistant: Bool,
            proxy: [String],
            reachableProxy: Set<String>,
            expected: DeviceControlAuthority
        )] = [
            ("direct Apple wins", ["direct"], ["direct"], "switch.ha", true, true, ["proxy"], ["proxy"], .appleAccessory(id: "direct")),
            ("healthy HA wins when direct is unreachable", ["direct"], [], "switch.ha", true, true, ["proxy"], ["proxy"], .homeAssistant(entityID: "switch.ha", available: true)),
            ("unavailable HA stays selected but disabled", [], [], "switch.ha", false, true, ["proxy"], ["proxy"], .homeAssistant(entityID: "switch.ha", available: false)),
            ("known HA proxy without inventory is disabled", [], [], nil, nil, true, ["proxy"], ["proxy"], .unavailable),
            ("unlinked proxy retains legacy fallback", [], [], nil, nil, false, ["proxy"], ["proxy"], .appleAccessory(id: "proxy")),
            ("no reachable authority is unavailable", [], [], nil, nil, false, ["proxy"], [], .unavailable),
        ]

        for testCase in cases {
            let actual = DeviceControlAuthority.resolve(
                independentAppleAccessoryIDs: testCase.direct,
                reachableIndependentAppleAccessoryIDs: testCase.reachableDirect,
                homeAssistantEntityID: testCase.homeAssistantEntity,
                homeAssistantAvailable: testCase.homeAssistantAvailable,
                homeAssistantHealthRequired: testCase.requiresHomeAssistant,
                fallbackProxyAccessoryIDs: testCase.proxy,
                reachableProxyAccessoryIDs: testCase.reachableProxy
            )
            precondition(actual == testCase.expected, testCase.name)
        }
    }

    private static func proxyTransportRequiresTheExactHomeAssistantControlToBeHealthy() {
        precondition(SecondaryAppleTransportAuthority.resolve(
            reachableIndependentIDs: [],
            hasHomeAssistantDevice: true,
            homeAssistantHealthRequired: true,
            homeAssistantControlAvailable: false,
            reachableProxyIDs: ["proxy"]
        ) == nil)
        precondition(SecondaryAppleTransportAuthority.resolve(
            reachableIndependentIDs: [],
            hasHomeAssistantDevice: true,
            homeAssistantHealthRequired: true,
            homeAssistantControlAvailable: true,
            reachableProxyIDs: ["proxy"]
        ) == "proxy")
    }

    private static func unrelatedHomeAssistantMutationNeverRemovesConfirmedCoverPresentation() {
        let refreshing = SecondaryAppleTransportProjection.resolve(
            reachableIndependentIDs: [],
            hasHomeAssistantDevice: true,
            homeAssistantHealthRequired: true,
            homeAssistantPresentationAvailable: true,
            homeAssistantMutationAvailable: false,
            reachableProxyIDs: ["curtain-proxy"]
        )
        precondition(refreshing == SecondaryAppleTransportProjection(
            accessoryID: "curtain-proxy",
            mutationAllowed: false
        ))

        let confirmed = SecondaryAppleTransportProjection.resolve(
            reachableIndependentIDs: [],
            hasHomeAssistantDevice: true,
            homeAssistantHealthRequired: true,
            homeAssistantPresentationAvailable: true,
            homeAssistantMutationAvailable: true,
            reachableProxyIDs: ["curtain-proxy"]
        )
        precondition(confirmed == SecondaryAppleTransportProjection(
            accessoryID: "curtain-proxy",
            mutationAllowed: true
        ))

        let direct = SecondaryAppleTransportProjection.resolve(
            reachableIndependentIDs: ["direct-curtain"],
            hasHomeAssistantDevice: true,
            homeAssistantHealthRequired: true,
            homeAssistantPresentationAvailable: false,
            homeAssistantMutationAvailable: false,
            reachableProxyIDs: ["curtain-proxy"]
        )
        precondition(direct == SecondaryAppleTransportProjection(
            accessoryID: "direct-curtain",
            mutationAllowed: true
        ))
    }

    private static func ambiguousHomeAssistantChannelsNeverPickAnArbitraryControl() {
        precondition(UnambiguousControlResolver.resolve(["channel-a"]) == "channel-a")
        precondition(UnambiguousControlResolver.resolve(["channel-a", "channel-b"]) == nil)
    }

    private static func danglingHomeAssistantAreaRemainsVisibleAsUnassigned() {
        precondition(HomeAssistantRoomPlacement.isUnassigned(
            areaID: "deleted-area",
            resolvedAreaIDs: ["living-room"]
        ))
        precondition(!HomeAssistantRoomPlacement.isUnassigned(
            areaID: "living-room",
            resolvedAreaIDs: ["living-room"]
        ))
    }

    private static func sourceSelectionSurvivesAnAutomaticLinkSplit() {
        precondition(DeviceSelectionPersistence.remainsAvailable(
            selectedAppleIDs: ["apple"],
            selectedHomeAssistantID: "ha",
            currentAppleIDs: ["apple"],
            currentHomeAssistantIDs: ["ha"]
        ))
        precondition(DeviceSelectionPersistence.remainsAvailable(
            selectedAppleIDs: ["apple"],
            selectedHomeAssistantID: "ha",
            currentAppleIDs: [],
            currentHomeAssistantIDs: ["ha"]
        ))
    }

    private static func retryTargetsOnlyFailedMutations() {
        let apple = "rename:apple-accessory:new-name"
        let homeAssistant = "rename:ha-device:new-name"
        var ledger = MutationRetryLedger()
        ledger.recordSuccess(apple)

        precondition(ledger.pendingKeys(from: [apple, homeAssistant]) == [homeAssistant])
    }

    private static func changedReplacementValueIsANewMutation() {
        var ledger = MutationRetryLedger()
        ledger.recordSuccess("rename:apple-accessory:first-name")

        precondition(ledger.pendingKeys(from: ["rename:apple-accessory:second-name"]) == [
            "rename:apple-accessory:second-name",
        ])
    }

    private static func rejectedAttemptDoesNotInvalidateTheActivePreview() {
        var generation = CommandAttemptGeneration()
        guard let accepted = generation.accept("first-token") else {
            preconditionFailure("a granted token must advance preview generation")
        }
        precondition(generation.isCurrent(accepted.generation))
        precondition(generation.accept(nil as String?) == nil)
        precondition(generation.isCurrent(accepted.generation))
    }

    private static func roomRetrySurvivesViewRecreationAndRejectsLateResults() {
        let key = RoomLightRetryKey(homeID: "home", displayRoomID: "room", kind: .power)
        var registry = RoomLightRetryRegistry()
        guard let oldToken = registry.begin(key: key, requestedValue: .power(true)) else {
            preconditionFailure("first room command must acquire its scope")
        }
        precondition(registry.begin(key: key, requestedValue: .power(false)) == nil)
        registry.clear(key)
        guard let newToken = registry.begin(key: key, requestedValue: .power(false)) else {
            preconditionFailure("scope must be reusable after explicit cancellation")
        }

        precondition(!registry.finish(
            key: key,
            token: oldToken,
            requestedValue: .power(true),
            result: BatchMutationResult(
                total: 1,
                succeeded: 0,
                failedTargets: [.init(source: .appleHome, id: "old-light")]
            )
        ))
        precondition(registry.finish(
            key: key,
            token: newToken,
            requestedValue: .power(false),
            result: BatchMutationResult(
                total: 2,
                succeeded: 1,
                failedTargets: [.init(source: .homeAssistant, id: "light.current")]
            )
        ))

        // A recreated root/detail view reads the same store-owned registry.
        let restored = registry.transactions[key]
        precondition(restored?.requestedValue == .power(false))
        precondition(restored?.failedAppleAccessoryIDs == [])
        precondition(restored?.failedHomeAssistantEntityIDs == ["light.current"])
        precondition(BatchRetryScope.currentTargetIDs(
            failedIDs: restored?.failedHomeAssistantEntityIDs ?? [],
            currentIDs: []
        ).isEmpty)
    }

    private static func managementRetrySurvivesReopenWithItsDesiredDestination() {
        let scope = DeviceManagementRetryScope(
            kind: .moveAppleHome,
            homeID: "home",
            appleAccessoryIDs: ["a", "b"],
            homeAssistantDeviceID: nil
        )
        let keys = ["move:apple:a:kitchen", "move:apple:b:kitchen"]
        var registry = DeviceManagementRetryRegistry()
        guard let first = registry.begin(
            scope: scope,
            actionKeys: keys,
            draft: .destinationID("kitchen")
        ) else { preconditionFailure("first management attempt must acquire its scope") }
        precondition(registry.finish(
            scope: scope,
            attempt: first,
            succeededKeys: [keys[0]],
            failedKeys: [keys[1]]
        ))

        precondition(registry.plan(for: scope)?.draft == .destinationID("kitchen"))
        let splitCard = DeviceManagementRetryScope(
            kind: .moveAppleHome,
            homeID: "home",
            appleAccessoryIDs: ["b"],
            homeAssistantDeviceID: nil
        )
        precondition(registry.resumableScope(matching: splitCard) == scope)
        guard let reopened = registry.begin(
            scope: scope,
            actionKeys: keys,
            draft: .destinationID("kitchen")
        ) else { preconditionFailure("completed attempt must release its scope") }
        precondition(reopened.pendingKeys == [keys[1]])
        precondition(registry.finish(
            scope: scope,
            attempt: reopened,
            succeededKeys: [keys[1]],
            failedKeys: []
        ))
        precondition(registry.plan(for: scope) == nil)
        precondition(registry.ledger.succeededKeys.isEmpty)
    }

    private static func managementMutationSurvivesViewRecreation() {
        var gate = MutationTargetGate()
        precondition(gate.begin("ha:device"))
        // A recreated sheet receives the same stable target key and cannot
        // race a second value ahead of the first callback.
        precondition(!gate.begin("ha:device"))
        gate.end("ha:device")
        precondition(gate.begin("ha:device"))
    }

    private static func sceneCaptureExcludesHomeAssistantProxyWhenDirectLightExists() {
        let directAndProxy = SceneLightDeviceCandidates(
            hasHomeAssistantDevice: true,
            accessories: [
                .init(id: "direct", isHomeAssistantProxy: false, isReachable: true, isLighting: true),
                .init(id: "proxy", isHomeAssistantProxy: true, isReachable: true, isLighting: true),
            ]
        )
        let proxyWithoutHA = SceneLightDeviceCandidates(
            hasHomeAssistantDevice: false,
            accessories: [
                .init(id: "fallback", isHomeAssistantProxy: true, isReachable: true, isLighting: true),
            ]
        )
        let proxyWithHAOnly = SceneLightDeviceCandidates(
            hasHomeAssistantDevice: true,
            accessories: [
                .init(id: "ha-exported", isHomeAssistantProxy: true, isReachable: true, isLighting: true),
            ]
        )
        precondition(SceneLightTargetAuthority.accessoryIDs(in: [
            directAndProxy, proxyWithoutHA, proxyWithHAOnly,
        ]) == [
            "direct", "fallback",
        ])
    }

    private static func sceneCaptureRejectsAStalePartialTargetSet() {
        precondition(SceneTargetRevalidation.accepts(
            requestedIDs: ["light-a", "light-b"],
            resolvedIDs: ["light-a", "light-b"]
        ))
        precondition(!SceneTargetRevalidation.accepts(
            requestedIDs: ["light-a", "light-b"],
            resolvedIDs: ["light-a"]
        ))
    }

    private static func sceneCreationGateSurvivesViewRecreation() {
        let first = SceneCreationKey(
            homeID: "home",
            sceneName: "  ÉVENING   Glow ",
            targetAccessoryIDs: ["light-b", "light-a"]
        )!
        let recreatedViewRequest = SceneCreationKey(
            homeID: "home",
            sceneName: "evening glow",
            targetAccessoryIDs: ["light-a", "light-b"]
        )!
        precondition(first == recreatedViewRequest)
        precondition(first != SceneCreationKey(
            homeID: "other-home",
            sceneName: "evening glow",
            targetAccessoryIDs: ["light-a", "light-b"]
        ))
        precondition(first != SceneCreationKey(
            homeID: "home",
            sceneName: "morning glow",
            targetAccessoryIDs: ["light-a", "light-b"]
        ))
        precondition(first != SceneCreationKey(
            homeID: "home",
            sceneName: "evening glow",
            targetAccessoryIDs: ["light-a"]
        ))

        var gate = SceneCreationGate()
        precondition(gate.begin(first))
        precondition(gate.isPending(homeID: "home", targetAccessoryIDs: ["light-a", "light-b"]))
        precondition(!gate.begin(recreatedViewRequest))
        gate.end(first)
        precondition(gate.begin(recreatedViewRequest))
    }

    private static func batchMutationReportsPartialSuccess() {
        let partial = BatchMutationResult(total: 3, succeeded: 2)
        precondition(partial.failed == 1)
        precondition(!partial.isCompleteSuccess)

        let complete = BatchMutationResult(total: 3, succeeded: 3)
        precondition(complete.failed == 0)
        precondition(complete.isCompleteSuccess)

        let noTargets = BatchMutationResult(total: 0, succeeded: 0)
        precondition(!noTargets.isCompleteSuccess)

        let failedOnlyRetry = BatchMutationResult(
            total: 2,
            succeeded: 1,
            failedTargets: [.init(source: .appleHome, id: "lamp-b")]
        )
        precondition(failedOnlyRetry.failedTargetIDs(for: .appleHome) == ["lamp-b"])
        precondition(failedOnlyRetry.failedTargetIDs(for: .homeAssistant).isEmpty)
    }

    private static func retryCannotActuateATargetThatLeftTheRoom() {
        precondition(BatchRetryScope.currentTargetIDs(
            failedIDs: ["lamp-b"],
            currentIDs: ["lamp-a"]
        ).isEmpty)
    }

    private static func dashboardDistinguishesLoadingPermissionAndEmptyStates() {
        precondition(DashboardRootPresentation.resolve(
            appleInventoryReady: false,
            appleAuthorizationDetermined: false,
            appleAuthorized: false,
            homeAssistantInitialLoadSettled: false,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 0
        ) == .loading)
        precondition(DashboardRootPresentation.resolve(
            appleInventoryReady: true,
            appleAuthorizationDetermined: true,
            appleAuthorized: false,
            homeAssistantInitialLoadSettled: true,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 0
        ) == .permissionDenied)
        precondition(DashboardRootPresentation.resolve(
            appleInventoryReady: true,
            appleAuthorizationDetermined: true,
            appleAuthorized: true,
            homeAssistantInitialLoadSettled: true,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 0
        ) == .empty)
        precondition(DashboardRootPresentation.resolve(
            appleInventoryReady: true,
            appleAuthorizationDetermined: false,
            appleAuthorized: false,
            homeAssistantInitialLoadSettled: true,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 0
        ) == .loading)
        precondition(DashboardRootPresentation.resolve(
            appleInventoryReady: true,
            appleAuthorizationDetermined: true,
            appleAuthorized: false,
            homeAssistantInitialLoadSettled: false,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 0
        ) == .loading)
    }

    private static func homeAssistantInventoryCanPresentWithoutAppleHome() {
        precondition(DashboardRootPresentation.resolve(
            appleInventoryReady: false,
            appleAuthorizationDetermined: false,
            appleAuthorized: false,
            homeAssistantInitialLoadSettled: false,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 1
        ) == .dashboard)
    }

    private static func emptyAppleHomeDoesNotCreateAnEmptyDashboard() {
        precondition(DashboardRootPresentation.resolve(
            appleInventoryReady: true,
            appleAuthorizationDetermined: true,
            appleAuthorized: true,
            homeAssistantInitialLoadSettled: true,
            visibleAppleDeviceCount: 0,
            visibleHomeAssistantDeviceCount: 0
        ) == .empty)
    }

    private static func integrationScopeRefusesTwoBridgeBackedHomes() {
        precondition(IntegrationHomeResolver.resolve([
            .init(id: "primary", hasBridgeEvidence: true),
            .init(id: "vacation", hasBridgeEvidence: true),
        ], persistedID: nil) == nil)
        precondition(IntegrationHomeResolver.resolve([
            .init(id: "primary", hasBridgeEvidence: true),
            .init(id: "vacation", hasBridgeEvidence: false),
        ], persistedID: nil) == "primary")
        precondition(IntegrationHomeResolver.resolve([
            .init(id: "vacation", hasBridgeEvidence: false),
            .init(id: "primary", hasBridgeEvidence: false),
        ], persistedID: "primary") == "primary")
        precondition(IntegrationHomeResolver.resolve([
            .init(id: "only-home", hasBridgeEvidence: false),
        ], persistedID: nil) == "only-home")
    }

    private static func sourceProvenanceAndTopologyOverridesArePortable() {
        precondition(SourceProvenanceClassifier.isNativeAppleHomeDevice(
            name: "Living Room HomePod mini",
            manufacturer: "Apple",
            model: "HomePod Mini"
        ))
        precondition(!SourceProvenanceClassifier.isNativeAppleHomeDevice(
            name: "Living Room Sonos Era 100",
            manufacturer: "Sonos",
            model: "Era 100"
        ))
        precondition(!SourceProvenanceClassifier.isNativeAppleHomeDevice(
            name: "HomePod-compatible speaker",
            manufacturer: "Third Party",
            model: "Speaker"
        ))
        precondition(SourceProvenanceClassifier.hasHomeAssistantProvenance(
            hasLinkedDevice: false,
            hasHomeAssistantProxyAccessory: true,
            isNativeAppleHomeDevice: false
        ))
        precondition(SourceProvenanceClassifier.hasHomeAssistantProvenance(
            hasLinkedDevice: true,
            hasHomeAssistantProxyAccessory: false,
            isNativeAppleHomeDevice: false
        ))
        precondition(!SourceProvenanceClassifier.hasHomeAssistantProvenance(
            hasLinkedDevice: false,
            hasHomeAssistantProxyAccessory: false,
            isNativeAppleHomeDevice: false
        ))
        precondition(!SourceProvenanceClassifier.hasHomeAssistantProvenance(
            hasLinkedDevice: true,
            hasHomeAssistantProxyAccessory: false,
            isNativeAppleHomeDevice: true
        ))

        let canonicalAppleID = "00000000-0000-0000-0000-000000000001"
        let links = TopologyOverrideStore.validatedLinks([
            canonicalAppleID.lowercased(): "ha_device-1",
            "not-a-uuid": "ha_device-2",
            "00000000-0000-0000-0000-000000000002": "invalid.entity.id",
        ])
        precondition(links == [canonicalAppleID: "ha_device-1"])

        let duplicateSame = "00000000-0000-0000-0000-00000000000A"
        precondition(TopologyOverrideStore.validatedLinks([
            duplicateSame: "ha_device-1",
            duplicateSame.lowercased(): "ha_device-1",
        ]).isEmpty)
        let duplicateDifferent = "00000000-0000-0000-0000-00000000000B"
        precondition(TopologyOverrideStore.validatedLinks([
            duplicateDifferent: "ha_device-1",
            duplicateDifferent.lowercased(): "ha_device-2",
        ]).isEmpty)
    }

    private static func timedOutEventStillCarriesDisconnectedHealth() {
        let decision = HomeAssistantEventPolicy.decide(
            connected: false,
            stale: true,
            timedOut: true,
            didRestart: false
        )
        precondition(decision.isStale)
        precondition(!decision.shouldRefreshDashboard)
    }

    private static func healthyTimeoutDoesNotTriggerAnInventoryRead() {
        let decision = HomeAssistantEventPolicy.decide(
            connected: true,
            stale: false,
            timedOut: true,
            didRestart: false
        )
        precondition(!decision.isStale)
        precondition(!decision.shouldRefreshDashboard)
    }

    private static func lateHomeAssistantSnapshotCannotAuthorizeTheNewStream() {
        precondition(HomeAssistantSnapshotAuthority.accepts(
            responseStreamID: "current",
            currentStreamID: "current"
        ))
        precondition(!HomeAssistantSnapshotAuthority.accepts(
            responseStreamID: "old",
            currentStreamID: "current"
        ))
    }

    private static func normalHomeAssistantEventKeepsPresentationOnlineWhileMutationsPause() {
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
        precondition(refreshing.presentation)
        precondition(!refreshing.mutation)

        let disconnected = HomeAssistantEventPolicy.decide(
            connected: false,
            stale: true,
            timedOut: false,
            didRestart: false
        )
        precondition(
            refreshing.applying(event: disconnected, didRestart: false) == .unavailable
        )
    }

    private static func eventStreamHealthIsRequiredForHomeAssistantMutations() {
        precondition(!HomeAssistantSnapshotAuthority.isFreshForMutation(
            streamAccepted: true,
            eventHealthKnown: false,
            eventStreamStale: false
        ))
        precondition(!HomeAssistantSnapshotAuthority.isFreshForMutation(
            streamAccepted: true,
            eventHealthKnown: true,
            eventStreamStale: true
        ))
        precondition(HomeAssistantSnapshotAuthority.isFreshForMutation(
            streamAccepted: true,
            eventHealthKnown: true,
            eventStreamStale: false
        ))
    }

    private static func staleHomeAssistantSnapshotIsReadOnly() {
        precondition(!HomeAssistantMutationAuthority.permits(
            snapshotFresh: false,
            deviceAvailable: true,
            controlAvailable: true
        ))
        precondition(HomeAssistantMutationAuthority.permits(
            snapshotFresh: true,
            deviceAvailable: true,
            controlAvailable: true
        ))
    }
}

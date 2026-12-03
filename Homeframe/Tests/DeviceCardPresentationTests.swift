import Foundation

@main
enum DeviceCardPresentationTests {
    static func main() {
        offlineWinsOverEveryOtherSignal()
        poweredActuatorIsActive()
        onlineSensorIsAvailableEvenWhenItExposesPowerState()
        onlineBridgeIsAvailableEvenWhenItExposesPowerState()
        onlinePassiveDeviceIsAvailable()
        onlyActiveLightsUseLightingColour()
        anyLiveLinkedSourceKeepsCardOnline()
        everyLinkedSourceMustBeOffline()
        appleOnlyCardUsesAppleReachability()
        homeAssistantProxyCannotMaskUnavailableDevice()
        directAppleSourceAndHomeAssistantAreIndependentHealthSources()
        knownHomeAssistantAvailabilityOverridesItsReachableProxy()
        unmatchedProxyIsAReachabilityFallback()
        knownHomeAssistantProxyFailsClosedWithoutFreshInventory()
        availabilityTruthTableCoversEveryProviderDisagreement()
        directAppleStateBeatsStaleHomeAssistantMirror()
        homeAssistantStateBeatsItsHomeKitProxy()
        proxyStateIsFallbackWithoutHomeAssistant()
        homeAssistantBrightnessDoesNotAverageWithItsProxy()
        unreachableDirectAppleLightCannotSuppressHealthyHomeAssistantState()
        hueRoomAggregateIsNotADeviceCard()
        scenesOnlyAppearInLightingRooms()
        allOffLightingCannotBeSavedAsAScene()
        sensorOnlyDashboardRoomsUseACompactHeader()
        sceneAccentsUseSavedAppleValues()
        fallbackSceneAccentIsStable()
        print("DeviceCardPresentationTests passed")
    }

    private static func offlineWinsOverEveryOtherSignal() {
        let state = DeviceCardPresentation.resolve(
            isOffline: true,
            isSensor: false,
            isBridge: false,
            hasActivePower: true
        )
        precondition(state == .offline)
    }

    private static func poweredActuatorIsActive() {
        let state = DeviceCardPresentation.resolve(
            isOffline: false,
            isSensor: false,
            isBridge: false,
            hasActivePower: true
        )
        precondition(state == .active)
    }

    private static func onlineSensorIsAvailableEvenWhenItExposesPowerState() {
        let state = DeviceCardPresentation.resolve(
            isOffline: false,
            isSensor: true,
            isBridge: false,
            hasActivePower: true
        )
        precondition(state == .available)
    }

    private static func onlineBridgeIsAvailableEvenWhenItExposesPowerState() {
        let state = DeviceCardPresentation.resolve(
            isOffline: false,
            isSensor: false,
            isBridge: true,
            hasActivePower: true
        )
        precondition(state == .available)
    }

    private static func onlinePassiveDeviceIsAvailable() {
        let state = DeviceCardPresentation.resolve(
            isOffline: false,
            isSensor: false,
            isBridge: false,
            hasActivePower: false
        )
        precondition(state == .available)
    }

    private static func onlyActiveLightsUseLightingColour() {
        precondition(DeviceCardPresentation.shouldUseLightingColour(
            presentation: .active,
            hasActiveLight: true
        ))
        precondition(!DeviceCardPresentation.shouldUseLightingColour(
            presentation: .available,
            hasActiveLight: true
        ))
        precondition(!DeviceCardPresentation.shouldUseLightingColour(
            presentation: .active,
            hasActiveLight: false
        ))
        precondition(!DeviceCardPresentation.shouldUseLightingColour(
            presentation: .offline,
            hasActiveLight: true
        ))
    }

    private static func anyLiveLinkedSourceKeepsCardOnline() {
        // Hue remotes can briefly appear unreachable through HomeKit while
        // their Home Assistant integration remains healthy and controllable.
        precondition(!DeviceCardPresentation.isOffline(
            appleReachability: [false],
            homeAssistantAvailable: true,
            hasIndependentAppleSource: true
        ))
        precondition(!DeviceCardPresentation.isOffline(
            appleReachability: [true],
            homeAssistantAvailable: false,
            hasIndependentAppleSource: true
        ))
    }

    private static func everyLinkedSourceMustBeOffline() {
        precondition(DeviceCardPresentation.isOffline(
            appleReachability: [false, false],
            homeAssistantAvailable: false,
            hasIndependentAppleSource: true
        ))
        precondition(DeviceCardPresentation.isOffline(
            appleReachability: [],
            homeAssistantAvailable: false,
            hasIndependentAppleSource: false
        ))
    }

    private static func appleOnlyCardUsesAppleReachability() {
        precondition(DeviceCardPresentation.isOffline(
            appleReachability: [false],
            homeAssistantAvailable: nil,
            hasIndependentAppleSource: true
        ))
        precondition(!DeviceCardPresentation.isOffline(
            appleReachability: [true],
            homeAssistantAvailable: nil,
            hasIndependentAppleSource: true
        ))
    }

    private static func homeAssistantProxyCannotMaskUnavailableDevice() {
        // A HomeKit accessory published by Home Assistant stays reachable as
        // long as the bridge is alive. It is not an independent device source.
        precondition(DeviceCardPresentation.isOffline(
            appleReachability: [true],
            homeAssistantAvailable: false,
            hasIndependentAppleSource: false
        ))
    }

    private static func directAppleSourceAndHomeAssistantAreIndependentHealthSources() {
        precondition(!DeviceCardPresentation.isOffline(
            independentAppleReachability: [true],
            homeAssistantAvailable: false,
            proxyAppleReachability: [false],
            requiresHomeAssistantHealth: false
        ))
        precondition(!DeviceCardPresentation.isOffline(
            independentAppleReachability: [false],
            homeAssistantAvailable: true,
            proxyAppleReachability: [false],
            requiresHomeAssistantHealth: false
        ))
        precondition(DeviceCardPresentation.isOffline(
            independentAppleReachability: [false],
            homeAssistantAvailable: false,
            proxyAppleReachability: [true],
            requiresHomeAssistantHealth: false
        ))
    }

    private static func knownHomeAssistantAvailabilityOverridesItsReachableProxy() {
        precondition(DeviceCardPresentation.isOffline(
            independentAppleReachability: [],
            homeAssistantAvailable: false,
            proxyAppleReachability: [true],
            requiresHomeAssistantHealth: true
        ))
        precondition(!DeviceCardPresentation.isOffline(
            independentAppleReachability: [],
            homeAssistantAvailable: true,
            proxyAppleReachability: [false],
            requiresHomeAssistantHealth: true
        ))
    }

    private static func unmatchedProxyIsAReachabilityFallback() {
        precondition(!DeviceCardPresentation.isOffline(
            independentAppleReachability: [],
            homeAssistantAvailable: nil,
            proxyAppleReachability: [true],
            requiresHomeAssistantHealth: false
        ))
        precondition(DeviceCardPresentation.isOffline(
            independentAppleReachability: [],
            homeAssistantAvailable: nil,
            proxyAppleReachability: [false],
            requiresHomeAssistantHealth: false
        ))
    }

    private static func knownHomeAssistantProxyFailsClosedWithoutFreshInventory() {
        precondition(DeviceCardPresentation.isOffline(
            independentAppleReachability: [],
            homeAssistantAvailable: nil,
            proxyAppleReachability: [true],
            requiresHomeAssistantHealth: true
        ))
        precondition(!DeviceCardPresentation.hasActivePower(
            independentApplePowerStates: [],
            homeAssistantPowerStates: [],
            homeAssistantAvailable: nil,
            homeAssistantProxyPowerStates: [true],
            requiresHomeAssistantHealth: true
        ))
        precondition(DeviceCardPresentation.authoritativeLightingValues(
            hasReachableIndependentAppleLight: false,
            independentAppleValues: [],
            homeAssistantAvailable: nil,
            homeAssistantValues: [],
            homeAssistantProxyValues: [100],
            requiresHomeAssistantHealth: true
        ).isEmpty)
    }

    private static func availabilityTruthTableCoversEveryProviderDisagreement() {
        let cases: [(
            name: String,
            direct: [Bool],
            homeAssistant: Bool?,
            proxy: [Bool],
            requiresHomeAssistant: Bool,
            expectedOffline: Bool
        )] = [
            ("direct Apple wins over unavailable HA", [true], false, [true], true, false),
            ("healthy HA wins over unreachable direct Apple", [false], true, [true], true, false),
            ("unavailable HA wins over reachable proxy", [], false, [true], true, true),
            ("missing HA inventory fails closed for known proxy", [], nil, [true], true, true),
            ("healthy HA wins even while proxy is unreachable", [], true, [false], true, false),
            ("unreachable direct Apple-only device is offline", [false], nil, [], false, true),
            ("reachable direct Apple-only device is online", [true], nil, [], false, false),
            ("unknown unlinked proxy retains legacy reachability", [], nil, [true], false, false),
        ]

        for testCase in cases {
            let actual = DeviceCardPresentation.isOffline(
                independentAppleReachability: testCase.direct,
                homeAssistantAvailable: testCase.homeAssistant,
                proxyAppleReachability: testCase.proxy,
                requiresHomeAssistantHealth: testCase.requiresHomeAssistant
            )
            precondition(actual == testCase.expectedOffline, testCase.name)
        }
    }

    private static func directAppleStateBeatsStaleHomeAssistantMirror() {
        precondition(!DeviceCardPresentation.hasActivePower(
            independentApplePowerStates: [false],
            homeAssistantPowerStates: [true],
            homeAssistantAvailable: true,
            homeAssistantProxyPowerStates: [],
            requiresHomeAssistantHealth: false
        ))
    }

    private static func homeAssistantStateBeatsItsHomeKitProxy() {
        precondition(!DeviceCardPresentation.hasActivePower(
            independentApplePowerStates: [],
            homeAssistantPowerStates: [false],
            homeAssistantAvailable: true,
            homeAssistantProxyPowerStates: [true],
            requiresHomeAssistantHealth: true
        ))
    }

    private static func proxyStateIsFallbackWithoutHomeAssistant() {
        precondition(DeviceCardPresentation.hasActivePower(
            independentApplePowerStates: [],
            homeAssistantPowerStates: [],
            homeAssistantAvailable: nil,
            homeAssistantProxyPowerStates: [true],
            requiresHomeAssistantHealth: false
        ))
    }

    private static func homeAssistantBrightnessDoesNotAverageWithItsProxy() {
        precondition(DeviceCardPresentation.authoritativeLightingValues(
            hasReachableIndependentAppleLight: false,
            independentAppleValues: [],
            homeAssistantAvailable: true,
            homeAssistantValues: [100],
            homeAssistantProxyValues: [0],
            requiresHomeAssistantHealth: true
        ) == [100])
        precondition(DeviceCardPresentation.authoritativeLightingValues(
            hasReachableIndependentAppleLight: true,
            independentAppleValues: [40],
            homeAssistantAvailable: true,
            homeAssistantValues: [100],
            homeAssistantProxyValues: [0],
            requiresHomeAssistantHealth: false
        ) == [40])
    }

    private static func unreachableDirectAppleLightCannotSuppressHealthyHomeAssistantState() {
        precondition(DeviceCardPresentation.hasActivePower(
            independentApplePowerStates: [],
            homeAssistantPowerStates: [true],
            homeAssistantAvailable: true,
            homeAssistantProxyPowerStates: [false],
            requiresHomeAssistantHealth: true
        ))
        precondition(DeviceCardPresentation.authoritativeLightingValues(
            hasReachableIndependentAppleLight: false,
            independentAppleValues: [],
            homeAssistantAvailable: true,
            homeAssistantValues: [100],
            homeAssistantProxyValues: [40],
            requiresHomeAssistantHealth: true
        ) == [100])
    }

    private static func hueRoomAggregateIsNotADeviceCard() {
        precondition(DeviceCardPresentation.isHueRoomAggregate(
            manufacturer: "Signify Netherlands B.V.",
            model: "Room"
        ))
        precondition(!DeviceCardPresentation.isHueRoomAggregate(
            manufacturer: "Signify Netherlands B.V.",
            model: "Hue color lamp"
        ))
        precondition(!DeviceCardPresentation.isHueRoomAggregate(
            manufacturer: "Another vendor",
            model: "Room"
        ))
    }

    private static func scenesOnlyAppearInLightingRooms() {
        precondition(!RoomScenePresentation.shouldShowScenes(appleLightingCount: 0, homeAssistantLightingCount: 0))
        precondition(RoomScenePresentation.shouldShowScenes(appleLightingCount: 1, homeAssistantLightingCount: 0))
        precondition(RoomScenePresentation.shouldShowScenes(appleLightingCount: 0, homeAssistantLightingCount: 1))
    }

    private static func allOffLightingCannotBeSavedAsAScene() {
        precondition(!SceneSavePresentation.canSaveCurrentLighting(powerStates: []))
        precondition(!SceneSavePresentation.canSaveCurrentLighting(powerStates: [false, false]))
        precondition(SceneSavePresentation.canSaveCurrentLighting(powerStates: [false, true]))
    }

    private static func sensorOnlyDashboardRoomsUseACompactHeader() {
        precondition(!RoomHeaderPresentation.requiresExpandedHeader(
            isDetail: false,
            showsScenes: false,
            hasLightingControls: false
        ))
        precondition(RoomHeaderPresentation.requiresExpandedHeader(
            isDetail: true,
            showsScenes: false,
            hasLightingControls: false
        ))
        precondition(RoomHeaderPresentation.requiresExpandedHeader(
            isDetail: false,
            showsScenes: true,
            hasLightingControls: false
        ))
    }

    private static func sceneAccentsUseSavedAppleValues() {
        precondition(SceneAccent.apple(hue: 180, saturation: 80, colorTemperature: nil) == SceneAccent(hue: 0.5, saturation: 0.8, brightness: 0.92))
        precondition(SceneAccent.apple(hue: nil, saturation: nil, colorTemperature: 500)?.hue ?? 1 < 0.2)
        let blue = SceneAccent(hue: 0.6, saturation: 0.8, brightness: 0.9)
        let violet = SceneAccent(hue: 0.75, saturation: 0.7, brightness: 0.9)
        precondition(SceneAccent.palette(saved: [blue, violet, blue], fallbackName: "Ignored") == [blue, violet])
        precondition(SceneAccent.palette(saved: [], fallbackName: "Quiet evening") == [SceneAccent.fallback(named: "Quiet evening")])
        precondition(blue.adjustedForTheme(isDark: true).brightness > blue.brightness)
        precondition(blue.adjustedForTheme(isDark: false).brightness < blue.brightness)
    }

    private static func fallbackSceneAccentIsStable() {
        precondition(SceneAccent.fallback(named: "Quiet evening") == SceneAccent.fallback(named: "Quiet evening"))
        precondition(SceneAccent.fallback(named: "Quiet evening") != SceneAccent.fallback(named: "Morning focus"))
    }
}

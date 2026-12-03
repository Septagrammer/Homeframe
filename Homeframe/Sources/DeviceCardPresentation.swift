import Foundation

/// Framework-independent scene colour data. SwiftUI converts this to a Color
/// only at the rendering boundary, which keeps the palette deterministic and
/// directly testable.
struct SceneAccent: Codable, Equatable, Hashable {
    let hue: Double
    let saturation: Double
    let brightness: Double

    static func apple(hue: Double?, saturation: Double?, colorTemperature: Double?) -> Self? {
        if let hue, let saturation, saturation > 5 {
            return Self(hue: bounded(hue / 360), saturation: bounded(saturation / 100), brightness: 0.92)
        }
        if let colorTemperature {
            let warmth = bounded((colorTemperature - 153) / 347)
            return Self(hue: 0.58 - 0.49 * warmth, saturation: 0.32 + 0.28 * warmth, brightness: 0.94)
        }
        return nil
    }

    static func fallback(named name: String) -> Self {
        // FNV-1a, not Swift's per-process Hasher: a custom scene has the same
        // accent after every relaunch.
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).lowercased().utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return Self(hue: Double(hash % 360) / 360, saturation: 0.62, brightness: 0.92)
    }

    /// Preserves the complete scene palette for rendering. Duplicates are
    /// removed while retaining the bridge/HomeKit action order, so a scene
    /// with several lamps can become a readable, stable gradient instead of
    /// being reduced to its first lamp colour.
    static func palette(saved accents: [Self], fallbackName: String) -> [Self] {
        let unique = accents.reduce(into: [Self]()) { result, accent in
            if !result.contains(accent) { result.append(accent) }
        }
        return unique.isEmpty ? [fallback(named: fallbackName)] : unique
    }

    /// Scene palettes need different luminance on opposite app themes. Keep
    /// hue and saturation intact so the rendered gradient remains faithful to
    /// the saved scene, changing only enough brightness for contrast.
    func adjustedForTheme(isDark: Bool) -> Self {
        Self(
            hue: hue,
            saturation: saturation,
            brightness: min(max(brightness * (isDark ? 1.12 : 0.88), 0), 1)
        )
    }

    private static func bounded(_ value: Double) -> Double { min(max(value, 0), 1) }
}

/// The dashboard card state is deliberately independent of the UI framework.
/// This makes the visual status deterministic and keeps sensors and bridges
/// from being presented as switched-on actuators.
enum DeviceCardPresentation: Equatable {
    case offline
    case available
    case active

    static func resolve(
        isOffline: Bool,
        isSensor: Bool,
        isBridge: Bool,
        hasActivePower: Bool
    ) -> Self {
        guard !isOffline else { return .offline }
        guard !isSensor, !isBridge, hasActivePower else { return .available }
        return .active
    }

    /// Colour is a live lighting reading, not a generic "available" accent.
    /// Sensors, bridges, plugs and other actuators must remain neutral even if
    /// they expose an on-like characteristic through one provider.
    static func shouldUseLightingColour(
        presentation: Self,
        hasActiveLight: Bool
    ) -> Bool {
        presentation == .active && hasActiveLight
    }

    /// A merged card represents one usable device, even when a stale status
    /// leaks in from one of its source backends.  It is offline only if every
    /// represented source explicitly reports it unavailable.
    static func isOffline(
        appleReachability: [Bool],
        homeAssistantAvailable: Bool?,
        hasIndependentAppleSource: Bool
    ) -> Bool {
        let hasAppleSource = hasIndependentAppleSource && !appleReachability.isEmpty
        let appleIsAvailable = hasAppleSource && appleReachability.contains(true)
        let hasHomeAssistantSource = homeAssistantAvailable != nil
        let homeAssistantIsAvailable = homeAssistantAvailable == true

        guard hasAppleSource || hasHomeAssistantSource else { return false }
        return !appleIsAvailable && !homeAssistantIsAvailable
    }

    /// A HomeKit accessory exported by Home Assistant is not another
    /// independent health source. Prefer the matching HA device when it is
    /// known; use proxy reachability only as a safe fallback for an unmatched
    /// Apple Home card.
    static func isOffline(
        independentAppleReachability: [Bool],
        homeAssistantAvailable: Bool?,
        proxyAppleReachability: [Bool],
        requiresHomeAssistantHealth: Bool
    ) -> Bool {
        if !independentAppleReachability.isEmpty {
            let directAvailable = independentAppleReachability.contains(true)
            guard let homeAssistantAvailable else { return !directAvailable }
            return !directAvailable && !homeAssistantAvailable
        }
        if let homeAssistantAvailable { return !homeAssistantAvailable }
        guard !proxyAppleReachability.isEmpty else { return false }
        if requiresHomeAssistantHealth { return true }
        return !proxyAppleReachability.contains(true)
    }

    /// Selects a single truth source for a merged device state. A direct Apple
    /// Home accessory is authoritative for its own card. An accessory exposed
    /// by Home Assistant Bridge is only a proxy, so the matching Home
    /// Assistant state wins whenever it exists.
    static func hasActivePower(
        independentApplePowerStates: [Bool],
        homeAssistantPowerStates: [Bool],
        homeAssistantAvailable: Bool?,
        homeAssistantProxyPowerStates: [Bool],
        requiresHomeAssistantHealth: Bool
    ) -> Bool {
        if !independentApplePowerStates.isEmpty {
            return independentApplePowerStates.contains(true)
        }
        if let homeAssistantAvailable {
            return homeAssistantAvailable && homeAssistantPowerStates.contains(true)
        }
        if requiresHomeAssistantHealth { return false }
        return homeAssistantProxyPowerStates.contains(true)
    }

    /// Selects, rather than combines, readings from mirrored lighting sources.
    /// Averaging a stale HA-exported HomeKit proxy with its authoritative HA
    /// entity creates a value that no physical light actually has.
    static func authoritativeLightingValues(
        hasReachableIndependentAppleLight: Bool,
        independentAppleValues: [Double],
        homeAssistantAvailable: Bool?,
        homeAssistantValues: [Double],
        homeAssistantProxyValues: [Double],
        requiresHomeAssistantHealth: Bool
    ) -> [Double] {
        if hasReachableIndependentAppleLight { return independentAppleValues }
        if let homeAssistantAvailable {
            return homeAssistantAvailable ? homeAssistantValues : []
        }
        if requiresHomeAssistantHealth { return [] }
        return homeAssistantProxyValues
    }

    /// Philips Hue exposes every Hue room as a Home Assistant light device.
    /// Homeframe already renders the room and its room-wide control, so that
    /// synthetic aggregate must never appear as another device card.
    static func isHueRoomAggregate(manufacturer: String?, model: String?) -> Bool {
        manufacturer?.localizedCaseInsensitiveContains("signify") == true
            && model?.localizedCaseInsensitiveCompare("room") == .orderedSame
    }
}

/// Scene controls describe lighting states, so they only belong to rooms that
/// actually contain at least one lighting device. A room must never acquire a
/// Scenes affordance merely because the app knows about a global scene.
enum RoomScenePresentation {
    static func shouldShowScenes(appleLightingCount: Int, homeAssistantLightingCount: Int) -> Bool {
        appleLightingCount > 0 || homeAssistantLightingCount > 0
    }
}

/// Saving a scene records the current lighting composition. An all-off room
/// has no composition to preserve, so its save action is intentionally
/// unavailable instead of producing an empty-looking scene.
enum SceneSavePresentation {
    static func canSaveCurrentLighting(powerStates: [Bool]) -> Bool {
        powerStates.contains(true)
    }
}

/// A sensor-only dashboard room needs only its compact, navigable title.  It
/// must not reserve the control/header stack used by lighting rooms, even when
/// the current device inventory is changing underneath a lazy grid.
enum RoomHeaderPresentation {
    static func requiresExpandedHeader(
        isDetail: Bool,
        showsScenes: Bool,
        hasLightingControls: Bool
    ) -> Bool {
        isDetail || showsScenes || hasLightingControls
    }
}

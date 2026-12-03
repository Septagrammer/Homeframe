import Foundation

/// Resolves the identity relationship between one Apple Home accessory and one
/// Home Assistant device. A link is accepted only when it is structurally
/// explicit, when display name plus room/area is a unique exact match, or when
/// a unique manufacturer/model/room identity confirms a split service from an
/// already verified physical device. Generic capabilities and a missing room
/// are never enough to join two control targets.
enum DeviceLinkReconciler {
    struct AppleDevice: Hashable {
        let id: String
        let name: String
        let room: String?
        let manufacturer: String?
        let model: String?
        /// True only when this Apple Home accessory is an entity fragment
        /// exported by Home Assistant Bridge. It is stronger topology evidence
        /// than a display name, but never applies to direct HomeKit devices or
        /// accessories behind another bridge.
        let isHomeAssistantProxy: Bool
        /// True only when HomeKit reports this accessory behind the physical
        /// Philips Hue bridge. This is provider-topology evidence, not an
        /// inference from the accessory's display name.
        let isPhilipsHueBridgeAccessory: Bool

        init(
            id: String,
            name: String,
            room: String?,
            manufacturer: String? = nil,
            model: String? = nil,
            isHomeAssistantProxy: Bool = false,
            isPhilipsHueBridgeAccessory: Bool = false
        ) {
            self.id = id
            self.name = name
            self.room = room
            self.manufacturer = manufacturer
            self.model = model
            self.isHomeAssistantProxy = isHomeAssistantProxy
            self.isPhilipsHueBridgeAccessory = isPhilipsHueBridgeAccessory
        }
    }

    struct HomeAssistantDevice: Hashable {
        let id: String
        let name: String
        let area: String?
        let manufacturer: String?
        let model: String?
        /// Derived only from the stable `hue` namespace in Home Assistant's
        /// device-registry identifiers.
        let isPhilipsHueDevice: Bool

        init(
            id: String,
            name: String,
            area: String?,
            manufacturer: String? = nil,
            model: String? = nil,
            isPhilipsHueDevice: Bool = false
        ) {
            self.id = id
            self.name = name
            self.area = area
            self.manufacturer = manufacturer
            self.model = model
            self.isPhilipsHueDevice = isPhilipsHueDevice
        }
    }

    enum Link: Equatable {
        case verified(homeAssistantDeviceID: String)
        case ambiguous
        case unmatched
    }

    static func resolve(
        appleDevices: [AppleDevice],
        homeAssistantDevices: [HomeAssistantDevice],
        explicitLinks: [String: String] = [:]
    ) -> [String: Link] {
        let appleNameCounts = Dictionary(grouping: appleDevices, by: nameRoomIdentity)
            .mapValues(\.count)
        var resolved: [String: Link] = Dictionary(uniqueKeysWithValues: appleDevices.map { apple -> (String, Link) in
            if let homeAssistantID = explicitLinks[apple.id],
               homeAssistantDevices.contains(where: { $0.id == homeAssistantID }) {
                return (apple.id, .verified(homeAssistantDeviceID: homeAssistantID))
            }

            guard let identity = nameRoomIdentity(apple) else {
                return (apple.id, .ambiguous)
            }
            guard appleNameCounts[identity] == 1 else { return (apple.id, .ambiguous) }
            let candidates = homeAssistantDevices.filter {
                nameRoomIdentity($0) == identity
            }
            switch candidates.count {
            case 0: return (apple.id, .unmatched)
            case 1: return (apple.id, .verified(homeAssistantDeviceID: candidates[0].id))
            default: return (apple.id, .ambiguous)
            }
        })

        let appleByHardware = Dictionary(grouping: appleDevices, by: hardwareRoomIdentity)
        let homeAssistantByHardware = Dictionary(grouping: homeAssistantDevices, by: hardwareRoomIdentity)
        for (hardwareIdentity, appleGroup) in appleByHardware {
            guard let hardwareIdentity,
                  let homeAssistantGroup = homeAssistantByHardware[hardwareIdentity],
                  homeAssistantGroup.count == 1,
                  let homeAssistant = homeAssistantGroup.first else { continue }

            if appleGroup.count == 1, let apple = appleGroup.first {
                resolved[apple.id] = .verified(homeAssistantDeviceID: homeAssistant.id)
                continue
            }

            // Home Assistant Bridge exports services from one HA device as
            // separate HomeKit accessories. Their user-facing names can be
            // unrelated (for example Curtain/Window or Humidity/Temperature),
            // so name-prefix matching cannot reconstruct the physical device.
            // A unique HA registry device plus a complete shared hardware-room
            // identity and proxy-only Apple group is sufficient structural
            // evidence. If HA reports two identical physical devices, the
            // `homeAssistantGroup.count == 1` guard above fails closed.
            if appleGroup.allSatisfy(\.isHomeAssistantProxy) {
                for fragment in appleGroup {
                    resolved[fragment.id] = .verified(homeAssistantDeviceID: homeAssistant.id)
                }
                continue
            }

            let anchors = appleGroup.filter {
                resolved[$0.id] == .verified(homeAssistantDeviceID: homeAssistant.id)
            }
            guard anchors.count == 1, let anchor = anchors.first else { continue }
            for fragment in appleGroup where resolved[fragment.id] != .verified(homeAssistantDeviceID: homeAssistant.id) {
                guard isNamedServiceFragment(fragment.name, of: anchor.name) else { continue }
                resolved[fragment.id] = .verified(homeAssistantDeviceID: homeAssistant.id)
            }
        }

        // A Home Assistant Bridge proxy can remain in an obsolete Apple room
        // after its physical HA device has been moved. Requiring room equality
        // here creates a circular dependency: the verified link is needed to
        // make the HA area authoritative, but the stale Apple room prevents the
        // link from being established. Allow an exact global hardware match
        // only for a one-to-one proxy pair. Repeated hardware on either side
        // fails closed, and direct Apple accessories never use this fallback.
        let unscopedProxyAppleByHardware = Dictionary(
            grouping: appleDevices.filter(\.isHomeAssistantProxy),
            by: unscopedHardwareIdentity
        )
        let unscopedHomeAssistantByHardware = Dictionary(
            grouping: homeAssistantDevices,
            by: unscopedHardwareIdentity
        )
        for (hardwareIdentity, appleGroup) in unscopedProxyAppleByHardware {
            guard let hardwareIdentity,
                  appleGroup.count == 1,
                  let apple = appleGroup.first,
                  let homeAssistantGroup = unscopedHomeAssistantByHardware[hardwareIdentity],
                  homeAssistantGroup.count == 1,
                  let homeAssistant = homeAssistantGroup.first else { continue }
            if case .verified = resolved[apple.id] { continue }
            resolved[apple.id] = .verified(homeAssistantDeviceID: homeAssistant.id)
        }

        // Hue remotes can be assigned to an Apple Home room while their Home
        // Assistant registry record has no area. Room-scoped matching then
        // leaves a second HA-only card in Unassigned. Join that pair only when
        // both providers independently prove Hue topology and the complete
        // name/manufacturer/model identity is globally one-to-one. A repeated
        // remote or any missing identity fails closed rather than selecting an
        // arbitrary control target. Hue exposes the same remote as a hardware
        // code in HomeKit (for example RWL022) and as a product family in HA
        // (for example "Hue dimmer switch"), so provider-owned aliases are
        // canonicalized before comparison.
        let roomlessHueAppleByIdentity = Dictionary(
            grouping: appleDevices.filter(\.isPhilipsHueBridgeAccessory),
            by: roomlessHueIdentity
        )
        let roomlessHueHomeAssistantByIdentity = Dictionary(
            grouping: homeAssistantDevices.filter {
                $0.isPhilipsHueDevice && $0.area.map(normalized)?.isEmpty != false
            },
            by: roomlessHueIdentity
        )
        for (identity, appleGroup) in roomlessHueAppleByIdentity {
            guard let identity,
                  appleGroup.count == 1,
                  let apple = appleGroup.first,
                  let homeAssistantGroup = roomlessHueHomeAssistantByIdentity[identity],
                  homeAssistantGroup.count == 1,
                  let homeAssistant = homeAssistantGroup.first else { continue }
            if case .verified = resolved[apple.id] { continue }
            resolved[apple.id] = .verified(homeAssistantDeviceID: homeAssistant.id)
        }
        return resolved
    }

    /// Returns HA records that duplicate an ambiguous Apple Home multiset for
    /// presentation purposes only. They must not become extra physical-device
    /// cards, but they also must not be attached to an arbitrary Apple device
    /// for control or management.
    ///
    /// A complete name/room/manufacturer/model identity is required. Within
    /// each identity bucket the dashboard presents the larger provider count:
    /// two Apple records plus one HA record therefore remain two cards, while
    /// one Apple record plus two HA records remain two cards. Stable ID order
    /// makes the hidden subset deterministic without claiming a device link.
    static func presentationShadowedHomeAssistantDeviceIDs(
        appleDevices: [AppleDevice],
        homeAssistantDevices: [HomeAssistantDevice],
        links: [String: Link]
    ) -> Set<String> {
        let verifiedHomeAssistantIDs = Set(links.values.compactMap { link -> String? in
            guard case .verified(let id) = link else { return nil }
            return id
        })

        var appleGroups: [PresentationIdentity: [AppleDevice]] = [:]
        for device in appleDevices {
            if case .verified = links[device.id] { continue }
            if let identity = presentationIdentity(
                name: device.name,
                room: device.room,
                manufacturer: device.manufacturer,
                model: device.model
            ) {
                appleGroups[identity, default: []].append(device)
            }
        }

        var homeAssistantGroups: [PresentationIdentity: [HomeAssistantDevice]] = [:]
        for device in homeAssistantDevices where !verifiedHomeAssistantIDs.contains(device.id) {
            guard let identity = presentationIdentity(
                name: device.name,
                room: device.area,
                manufacturer: device.manufacturer,
                model: device.model
            ) else { continue }
            homeAssistantGroups[identity, default: []].append(device)
        }

        var shadowed = Set<String>()
        for (identity, appleGroup) in appleGroups {
            guard let homeAssistantGroup = homeAssistantGroups[identity] else { continue }
            let duplicateCount = min(appleGroup.count, homeAssistantGroup.count)
            shadowed.formUnion(homeAssistantGroup.map(\.id).sorted().prefix(duplicateCount))
        }
        return shadowed
    }

    private struct NameRoomIdentity: Hashable {
        let name: String
        let room: String
    }

    private struct HardwareRoomIdentity: Hashable {
        let manufacturer: String
        let model: String
        let room: String
    }

    private struct UnscopedHardwareIdentity: Hashable {
        let manufacturer: String
        let model: String
    }

    private struct PresentationIdentity: Hashable {
        let name: String
        let room: String
        let manufacturer: String
        let model: String
    }

    private struct RoomlessHueIdentity: Hashable {
        let name: String
        let manufacturer: String
        let modelFamily: String
    }

    private static func nameRoomIdentity(_ device: AppleDevice) -> NameRoomIdentity? {
        nameRoomIdentity(name: device.name, room: device.room)
    }

    private static func nameRoomIdentity(_ device: HomeAssistantDevice) -> NameRoomIdentity? {
        nameRoomIdentity(name: device.name, room: device.area)
    }

    private static func nameRoomIdentity(name: String, room: String?) -> NameRoomIdentity? {
        guard let room = room.map(normalized), !room.isEmpty else { return nil }
        let name = normalized(name)
        guard !name.isEmpty else { return nil }
        return NameRoomIdentity(name: name, room: room)
    }

    private static func hardwareRoomIdentity(_ device: AppleDevice) -> HardwareRoomIdentity? {
        hardwareRoomIdentity(
            manufacturer: device.manufacturer,
            model: device.model,
            room: device.room
        )
    }

    private static func hardwareRoomIdentity(_ device: HomeAssistantDevice) -> HardwareRoomIdentity? {
        hardwareRoomIdentity(
            manufacturer: device.manufacturer,
            model: device.model,
            room: device.area
        )
    }

    private static func hardwareRoomIdentity(
        manufacturer: String?,
        model: String?,
        room: String?
    ) -> HardwareRoomIdentity? {
        guard let manufacturer = manufacturer.map(normalized), !manufacturer.isEmpty,
              let model = model.map(normalized), !model.isEmpty,
              let room = room.map(normalized), !room.isEmpty else { return nil }
        return HardwareRoomIdentity(manufacturer: manufacturer, model: model, room: room)
    }

    private static func unscopedHardwareIdentity(_ device: AppleDevice) -> UnscopedHardwareIdentity? {
        unscopedHardwareIdentity(manufacturer: device.manufacturer, model: device.model)
    }

    private static func unscopedHardwareIdentity(_ device: HomeAssistantDevice) -> UnscopedHardwareIdentity? {
        unscopedHardwareIdentity(manufacturer: device.manufacturer, model: device.model)
    }

    private static func unscopedHardwareIdentity(
        manufacturer: String?,
        model: String?
    ) -> UnscopedHardwareIdentity? {
        guard let manufacturer = manufacturer.map(normalized), !manufacturer.isEmpty,
              let model = model.map(normalized), !model.isEmpty else { return nil }
        return UnscopedHardwareIdentity(manufacturer: manufacturer, model: model)
    }

    private static func presentationIdentity(
        name: String,
        room: String?,
        manufacturer: String?,
        model: String?
    ) -> PresentationIdentity? {
        let name = normalized(name)
        guard !name.isEmpty,
              let room = room.map(normalized), !room.isEmpty,
              let manufacturer = manufacturer.map(normalized), !manufacturer.isEmpty,
              let model = model.map(normalized), !model.isEmpty else { return nil }
        return PresentationIdentity(
            name: name,
            room: room,
            manufacturer: manufacturer,
            model: model
        )
    }

    private static func roomlessHueIdentity(_ device: AppleDevice) -> RoomlessHueIdentity? {
        roomlessHueIdentity(
            name: device.name,
            manufacturer: device.manufacturer,
            model: device.model
        )
    }

    private static func roomlessHueIdentity(_ device: HomeAssistantDevice) -> RoomlessHueIdentity? {
        roomlessHueIdentity(
            name: device.name,
            manufacturer: device.manufacturer,
            model: device.model
        )
    }

    private static func roomlessHueIdentity(
        name: String,
        manufacturer: String?,
        model: String?
    ) -> RoomlessHueIdentity? {
        let name = normalized(name)
        guard !name.isEmpty,
              let manufacturer = manufacturer.map(normalized), !manufacturer.isEmpty,
              let modelFamily = hueRemoteModelFamily(model) else { return nil }
        return RoomlessHueIdentity(
            name: name,
            manufacturer: manufacturer,
            modelFamily: modelFamily
        )
    }

    /// Philips Hue uses an RWL hardware code in HomeKit while Home Assistant's
    /// Hue registry reports the marketing family. Only this provider-owned
    /// alias is broadened; every other model remains an exact normalized value.
    private static func hueRemoteModelFamily(_ value: String?) -> String? {
        guard let value else { return nil }
        let model = normalized(value)
        guard !model.isEmpty else { return nil }
        let compact = model.replacingOccurrences(of: " ", with: "")
        let rwlSuffix = compact.dropFirst(3)
        if model.contains("dimmer switch")
            || (compact.hasPrefix("rwl") && !rwlSuffix.isEmpty && rwlSuffix.allSatisfy(\.isNumber)) {
            return "hue-dimmer-switch"
        }
        return "exact:\(model)"
    }

    private static func isNamedServiceFragment(_ candidate: String, of anchor: String) -> Bool {
        let candidate = normalized(candidate)
        let anchor = normalized(anchor)
        guard candidate != anchor, !anchor.isEmpty else { return false }
        return candidate.hasPrefix(anchor + " ")
    }

    static func normalized(_ value: String) -> String {
        value.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

/// Converts provider records into a stable, provider-neutral presentation
/// topology before any room filtering happens. The tagged key namespaces are
/// part of the correctness contract: an HA identifier can never collide with
/// an Apple accessory identifier and accidentally merge unrelated hardware.
enum PhysicalDevicePresentationResolver {
    struct AppleFragment: Equatable {
        let id: String
        let isHomeAssistantProxy: Bool
        let liveHomeAssistantDeviceID: String?
        let persistedPhysicalGroupID: String?
    }

    struct Group: Equatable {
        let id: String
        let appleAccessoryIDs: [String]
        /// Live authority only. Persisted topology may group fragments but
        /// must never manufacture a control or a provider badge.
        let liveHomeAssistantDeviceID: String?
        /// HomeKit reachability for an HA-exported accessory describes the
        /// bridge, not the physical device. Preserve that provenance even
        /// while the live HA inventory is absent so presentation and control
        /// cannot silently promote the proxy into a healthy direct source.
        let requiresHomeAssistantHealth: Bool
    }

    static func resolve(_ fragments: [AppleFragment]) -> [Group] {
        var fragmentsByID: [String: AppleFragment] = [:]
        var conflictingIDs = Set<String>()
        for fragment in fragments {
            guard !fragment.id.isEmpty, !conflictingIDs.contains(fragment.id) else { continue }
            guard fragmentsByID[fragment.id] == nil else {
                fragmentsByID.removeValue(forKey: fragment.id)
                conflictingIDs.insert(fragment.id)
                continue
            }
            fragmentsByID[fragment.id] = fragment
        }

        var grouped: [String: [AppleFragment]] = [:]
        for fragment in fragmentsByID.values {
            let presentationHomeAssistantID = fragment.liveHomeAssistantDeviceID
                ?? (fragment.isHomeAssistantProxy ? fragment.persistedPhysicalGroupID : nil)
            let groupID = presentationHomeAssistantID.map { "home-assistant:\($0)" }
                ?? "apple-home:\(fragment.id)"
            grouped[groupID, default: []].append(fragment)
        }

        return grouped.map { groupID, members in
            let liveIDs = Set(members.compactMap(\.liveHomeAssistantDeviceID))
            return Group(
                id: groupID,
                appleAccessoryIDs: members.map(\.id).sorted(),
                liveHomeAssistantDeviceID: liveIDs.count == 1 ? liveIDs.first : nil,
                requiresHomeAssistantHealth: members.contains(where: \.isHomeAssistantProxy)
            )
        }.sorted { $0.id < $1.id }
    }
}

/// A canonical physical-device group is placed once. Direct Apple Home room
/// ownership wins; otherwise the room containing the strongest control
/// fragment wins, followed by cardinality and a stable ID tie-break. This
/// fallback is used only when no live linked HA area is available.
enum PhysicalDeviceRoomResolver {
    struct Candidate: Equatable {
        let accessoryID: String
        let roomID: String?
        let isDirectAppleHome: Bool
        let controlWeight: Int
    }

    static func appleRoomID(for candidates: [Candidate]) -> String? {
        let unique = Dictionary(grouping: candidates, by: \.accessoryID)
            .compactMap { _, values -> Candidate? in
                guard values.count == 1 else { return nil }
                return values[0]
            }
        let direct = unique.filter(\.isDirectAppleHome)
        let eligible = direct.isEmpty ? unique : direct
        let rooms = Dictionary(grouping: eligible.compactMap { candidate -> Candidate? in
            guard candidate.roomID?.isEmpty == false else { return nil }
            return candidate
        }, by: { $0.roomID! })
        return rooms.map { roomID, members in
            (
                roomID: roomID,
                count: members.count,
                controlWeight: members.reduce(0) { $0 + max(0, $1.controlWeight) }
            )
        }.sorted {
            if $0.controlWeight != $1.controlWeight { return $0.controlWeight > $1.controlWeight }
            if $0.count != $1.count { return $0.count > $1.count }
            return $0.roomID < $1.roomID
        }.first?.roomID
    }
}

/// One production boundary owns physical-card placement. A linked HA-only
/// proxy follows the stable HA area; direct Apple Home hardware keeps Apple
/// room ownership. ContentView must not reproduce these precedence rules.
enum PhysicalDevicePlacementResolver {
    struct Candidate: Equatable {
        let accessoryID: String
        let appleRoomID: String?
        let isHomeAssistantProxy: Bool
        let controlWeight: Int
    }

    enum Placement: Equatable {
        case appleHome(String)
        case homeAssistant(String)
    }

    static func resolve(
        accessories: [Candidate],
        linkedHomeAssistantAreaID: String?
    ) -> Placement? {
        guard !accessories.isEmpty else {
            return linkedHomeAssistantAreaID.map(Placement.homeAssistant)
        }
        if accessories.allSatisfy(\.isHomeAssistantProxy),
           let linkedHomeAssistantAreaID {
            return .homeAssistant(linkedHomeAssistantAreaID)
        }
        return PhysicalDeviceRoomResolver.appleRoomID(for: accessories.map { accessory in
            PhysicalDeviceRoomResolver.Candidate(
                accessoryID: accessory.accessoryID,
                roomID: accessory.appleRoomID,
                isDirectAppleHome: !accessory.isHomeAssistantProxy,
                controlWeight: accessory.controlWeight
            )
        }).map(Placement.appleHome)
    }
}

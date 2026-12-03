import Foundation

/// Chooses the presentation room for one Apple Home accessory. Home Assistant
/// Bridge can leave different service fragments of a single physical device
/// in stale Apple rooms. Once a proxy fragment has a verified HA device with
/// an assigned area, that stable registry area is authoritative for dashboard
/// placement. Direct Apple Home devices and unlinked proxies keep using their
/// Apple room so a provider outage never makes them disappear.
enum LinkedDeviceRoomPlacement {
    static func belongs(
        appleRoomID: String?,
        isHomeAssistantProxy: Bool,
        linkedHomeAssistantAreaID: String?,
        appleRoomIDs: Set<String>,
        homeAssistantAreaIDs: Set<String>
    ) -> Bool {
        if isHomeAssistantProxy, let linkedHomeAssistantAreaID {
            return homeAssistantAreaIDs.contains(linkedHomeAssistantAreaID)
        }
        guard let appleRoomID else { return false }
        return appleRoomIDs.contains(appleRoomID)
    }

    static func isUnassigned(
        appleRoomID: String?,
        isHomeAssistantProxy: Bool,
        linkedHomeAssistantAreaID: String?
    ) -> Bool {
        if isHomeAssistantProxy, linkedHomeAssistantAreaID != nil { return false }
        return appleRoomID == nil
    }
}

/// Reconciles Apple Home rooms and Home Assistant areas without relying on a
/// fixed vocabulary or the current system language. A room pair is accepted
/// only when their normalized names match, or when at least two distinct,
/// uniquely matched physical devices provide evidence that they are the same
/// space. Single device matches deliberately remain separate.
enum RoomReconciler {
    struct AppleRoom: Hashable, Identifiable {
        let id: String
        let name: String
    }

    struct Device: Hashable {
        let id: String
        let roomID: String
        let name: String
        let manufacturer: String?
        let model: String?
    }

    /// Home Assistant area names are presentation only. The registry ID stays
    /// stable across renames and is therefore the only value allowed in room
    /// identity, navigation, filtering, and mutations.
    struct HomeAssistantArea: Hashable, Identifiable {
        let id: String
        let name: String
    }

    struct UnifiedRoom: Hashable, Identifiable {
        let id: String
        let name: String
        let appleRoomIDs: Set<String>
        let homeAssistantAreaIDs: Set<String>
        let homeAssistantAreaNames: Set<String>
    }

    static func reconcile(
        appleRooms: [AppleRoom],
        homeAssistantAreas: [HomeAssistantArea],
        appleDevices: [Device],
        homeAssistantDevices: [Device]
    ) -> [UnifiedRoom] {
        let uniqueAreas = Dictionary(grouping: homeAssistantAreas, by: \.id)
            .compactMap { _, areas in areas.first }
            .sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        let appleNodes = appleRooms.map { "apple:\($0.id)" }
        let areaNodes = uniqueAreas.map { "ha:\($0.id)" }
        var sets = DisjointSets(nodes: appleNodes + areaNodes)

        let appleByNormalizedName = Dictionary(grouping: appleRooms, by: { normalized($0.name) })
        let areaByNormalizedName = Dictionary(grouping: uniqueAreas, by: { normalized($0.name) })
        for (name, rooms) in appleByNormalizedName where rooms.count == 1 {
            guard let areas = areaByNormalizedName[name], areas.count == 1 else { continue }
            sets.union("apple:\(rooms[0].id)", "ha:\(areas[0].id)")
        }

        let deviceEvidence = roomDeviceEvidence(
            appleDevices: appleDevices,
            homeAssistantDevices: homeAssistantDevices
        )
        for (pair, count) in deviceEvidence where count >= 2 {
            sets.union("apple:\(pair.appleRoomID)", "ha:\(pair.homeAssistantAreaID)")
        }

        let devicesByAppleRoom = Dictionary(grouping: appleDevices, by: \.roomID).mapValues(\.count)
        let appleByID = Dictionary(uniqueKeysWithValues: appleRooms.map { ($0.id, $0) })
        var groups: [String: (appleIDs: Set<String>, areaIDs: Set<String>)] = [:]
        for room in appleRooms {
            let root = sets.find("apple:\(room.id)")
            groups[root, default: ([], [])].appleIDs.insert(room.id)
        }
        for area in uniqueAreas {
            let root = sets.find("ha:\(area.id)")
            groups[root, default: ([], [])].areaIDs.insert(area.id)
        }

        let areaByID = Dictionary(uniqueKeysWithValues: uniqueAreas.map { ($0.id, $0) })

        return groups.values.map { group in
            let appleCandidates = group.appleIDs.compactMap { appleByID[$0] }.sorted { left, right in
                let leftCount = devicesByAppleRoom[left.id] ?? 0
                let rightCount = devicesByAppleRoom[right.id] ?? 0
                if leftCount != rightCount { return leftCount > rightCount }
                return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
            }
            let areaNames = Set(group.areaIDs.compactMap { areaByID[$0]?.name })
            let displayName = appleCandidates.first?.name
                ?? areaNames.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }.first
                ?? ""
            return UnifiedRoom(
                id: group.appleIDs.isEmpty
                    ? "ha:" + group.areaIDs.sorted().joined(separator: ":")
                    : "apple:" + group.appleIDs.sorted().joined(separator: ":"),
                name: displayName,
                appleRoomIDs: group.appleIDs,
                homeAssistantAreaIDs: group.areaIDs,
                homeAssistantAreaNames: areaNames
            )
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private struct RoomPair: Hashable {
        let appleRoomID: String
        let homeAssistantAreaID: String
    }

    private static func roomDeviceEvidence(
        appleDevices: [Device],
        homeAssistantDevices: [Device]
    ) -> [RoomPair: Int] {
        let appleByFingerprint = Dictionary(grouping: appleDevices, by: deviceFingerprint)
        let haByFingerprint = Dictionary(grouping: homeAssistantDevices, by: deviceFingerprint)
        var evidence: [RoomPair: Int] = [:]

        for (fingerprint, appleMatches) in appleByFingerprint {
            guard appleMatches.count == 1,
                  let homeAssistantMatches = haByFingerprint[fingerprint],
                  homeAssistantMatches.count == 1 else { continue }
            let apple = appleMatches[0]
            let homeAssistant = homeAssistantMatches[0]
            let pair = RoomPair(
                appleRoomID: apple.roomID,
                homeAssistantAreaID: homeAssistant.roomID
            )
            evidence[pair, default: 0] += 1
        }
        return evidence
    }

    private static func deviceFingerprint(_ device: Device) -> String {
        [normalized(device.name), normalized(device.manufacturer ?? ""), normalized(device.model ?? "")]
            .joined(separator: "\u{1F}")
    }

    private static func normalized(_ value: String) -> String {
        value.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private struct DisjointSets {
        private var parents: [String: String]

        init(nodes: [String]) {
            parents = Dictionary(uniqueKeysWithValues: nodes.map { ($0, $0) })
        }

        mutating func find(_ node: String) -> String {
            guard let parent = parents[node] else { return node }
            guard parent != node else { return node }
            let root = find(parent)
            parents[node] = root
            return root
        }

        mutating func union(_ left: String, _ right: String) {
            let leftRoot = find(left)
            let rightRoot = find(right)
            guard leftRoot != rightRoot else { return }
            parents[rightRoot] = leftRoot
        }
    }
}

/// Hue scenes carry the name of their Hue room, whereas a dashboard room can
/// have a preferred Apple Home name and one or more reconciled HA area names.
/// Matching against that complete, evidence-based alias set keeps a Hue room
/// such as "Computer" attached to its merged Apple Home room "Кабинет"
/// without a device- or language-specific lookup table.
enum HueSceneRoomMatcher {
    static func matches(
        hueRoomName: String?,
        displayRoomName: String,
        homeAssistantAreaNames: Set<String>,
        linkedHueRoomNames: Set<String> = []
    ) -> Bool {
        guard let hueRoomName else { return false }
        let hueName = normalized(hueRoomName)
        guard !hueName.isEmpty else { return false }
        let aliases = homeAssistantAreaNames
            .union(linkedHueRoomNames)
            .union([displayRoomName])
        return aliases.contains { normalized($0) == hueName }
    }

    private static func normalized(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

/// Persists the first unambiguous name-based association between a stable Hue
/// group ID and a stable unified-room ID. Later display-name changes cannot
/// orphan the group. An ambiguous bootstrap remains deliberately unlinked.
enum HueGroupRoomLinkReconciler {
    struct SceneGroup: Hashable {
        let id: String
        let roomName: String?
    }

    struct CandidateRoom: Hashable {
        let id: String
        let displayName: String
        let homeAssistantAreaNames: Set<String>
        let linkedHueRoomNames: Set<String>
    }

    static func reconcile(
        existing: [String: String],
        sceneGroups: [SceneGroup],
        candidateRooms: [CandidateRoom],
        preserveMissingAppleRooms: Bool = false,
        preserveMissingHomeAssistantAreas: Bool = false
    ) -> [String: String] {
        let validRoomIDs = Set(candidateRooms.map(\.id))
        var result = existing.filter { link in
            if validRoomIDs.contains(link.value) { return true }
            if preserveMissingAppleRooms && link.value.hasPrefix("apple:") { return true }
            if preserveMissingHomeAssistantAreas && link.value.hasPrefix("ha:") { return true }
            return false
        }
        let namesByGroup = Dictionary(grouping: sceneGroups, by: \.id)

        for (groupID, scenes) in namesByGroup where result[groupID] == nil {
            let matches = Set(candidateRooms.compactMap { room -> String? in
                let matches = scenes.contains { scene in
                    HueSceneRoomMatcher.matches(
                        hueRoomName: scene.roomName,
                        displayRoomName: room.displayName,
                        homeAssistantAreaNames: room.homeAssistantAreaNames,
                        linkedHueRoomNames: room.linkedHueRoomNames
                    )
                }
                return matches ? room.id : nil
            })
            if matches.count == 1 { result[groupID] = matches.first }
        }
        return result
    }
}

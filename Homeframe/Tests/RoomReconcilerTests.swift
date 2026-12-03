import Foundation

@main
enum RoomReconcilerTests {
    static func main() {
        mergesRoomsWithMatchingNames()
        mergesRoomsWithMultipleUniqueDeviceMatches()
        doesNotMergeRoomsOnOneWeakPieceOfEvidence()
        keepsHomeAssistantIdentityStableAcrossRename()
        keepsDuplicateHomeAssistantRoomNamesSeparate()
        matchesHueScenesToEveryReconciledRoomAlias()
        doesNotMatchHueScenesToAnUnrelatedRoom()
        preservesStableHueGroupLinkAcrossRoomRename()
        doesNotBootstrapAnAmbiguousHueGroupLink()
        preservesHueLinksWhileProviderInventoryIsUnavailable()
        preservesHueGroupLinkAcrossAnEmptySceneLibrary()
        placesLinkedProxyFragmentsInTheirHomeAssistantArea()
        print("RoomReconcilerTests passed")
    }

    private static func mergesRoomsWithMatchingNames() {
        let rooms = RoomReconciler.reconcile(
            appleRooms: [.init(id: "apple-bedroom", name: "Bedroom")],
            homeAssistantAreas: [.init(id: "ha-bedroom", name: "Bedroom")],
            appleDevices: [],
            homeAssistantDevices: []
        )
        precondition(rooms.count == 1)
        precondition(rooms[0].appleRoomIDs == ["apple-bedroom"])
        precondition(rooms[0].homeAssistantAreaIDs == ["ha-bedroom"])
        precondition(rooms[0].homeAssistantAreaNames == ["Bedroom"])
    }

    private static func mergesRoomsWithMultipleUniqueDeviceMatches() {
        let appleDevices = [
            RoomReconciler.Device(id: "a1", roomID: "apple-office", name: "Hue Play Left", manufacturer: "Signify", model: "Hue Play"),
            RoomReconciler.Device(id: "a2", roomID: "apple-office", name: "Hue Play Right", manufacturer: "Signify", model: "Hue Play"),
        ]
        let haDevices = [
            RoomReconciler.Device(id: "h1", roomID: "ha-computer", name: "Hue Play Left", manufacturer: "Signify", model: "Hue Play"),
            RoomReconciler.Device(id: "h2", roomID: "ha-computer", name: "Hue Play Right", manufacturer: "Signify", model: "Hue Play"),
        ]
        let rooms = RoomReconciler.reconcile(
            appleRooms: [
                .init(id: "apple-office", name: "Кабинет"),
                .init(id: "apple-computer", name: "Computer"),
            ],
            homeAssistantAreas: [
                .init(id: "ha-office", name: "Кабинет"),
                .init(id: "ha-computer", name: "Computer"),
            ],
            appleDevices: appleDevices,
            homeAssistantDevices: haDevices
        )
        precondition(rooms.count == 1)
        precondition(rooms[0].name == "Кабинет")
        precondition(rooms[0].appleRoomIDs == ["apple-office", "apple-computer"])
        precondition(rooms[0].homeAssistantAreaIDs == ["ha-office", "ha-computer"])
        precondition(rooms[0].homeAssistantAreaNames == ["Кабинет", "Computer"])
    }

    private static func doesNotMergeRoomsOnOneWeakPieceOfEvidence() {
        let rooms = RoomReconciler.reconcile(
            appleRooms: [.init(id: "apple-kitchen", name: "Кухня")],
            homeAssistantAreas: [.init(id: "ha-kitchen", name: "Kitchen")],
            appleDevices: [.init(id: "a", roomID: "apple-kitchen", name: "Smoke Detector", manufacturer: "Tuya", model: "Smoke sensor")],
            homeAssistantDevices: [.init(id: "h", roomID: "ha-kitchen", name: "Smoke Detector", manufacturer: "Tuya", model: "Smoke sensor")]
        )
        precondition(rooms.count == 2)
    }

    private static func keepsHomeAssistantIdentityStableAcrossRename() {
        let beforeRename = RoomReconciler.reconcile(
            appleRooms: [],
            homeAssistantAreas: [.init(id: "area-bedroom", name: "Bedroom")],
            appleDevices: [],
            homeAssistantDevices: []
        )
        let afterRename = RoomReconciler.reconcile(
            appleRooms: [],
            homeAssistantAreas: [.init(id: "area-bedroom", name: "Спальня")],
            appleDevices: [],
            homeAssistantDevices: []
        )

        precondition(beforeRename.count == 1)
        precondition(afterRename.count == 1)
        precondition(beforeRename[0].id == "ha:area-bedroom")
        precondition(afterRename[0].id == beforeRename[0].id)
        precondition(afterRename[0].homeAssistantAreaIDs == ["area-bedroom"])
        precondition(afterRename[0].name == "Спальня")
    }

    private static func keepsDuplicateHomeAssistantRoomNamesSeparate() {
        let rooms = RoomReconciler.reconcile(
            appleRooms: [.init(id: "apple-office", name: "Office")],
            homeAssistantAreas: [
                .init(id: "area-office-left", name: "Office"),
                .init(id: "area-office-right", name: "Office"),
            ],
            appleDevices: [],
            homeAssistantDevices: []
        )

        precondition(rooms.count == 3)
        precondition(rooms.filter { $0.appleRoomIDs == ["apple-office"] }.count == 1)
        precondition(rooms.filter { $0.homeAssistantAreaIDs == ["area-office-left"] }.count == 1)
        precondition(rooms.filter { $0.homeAssistantAreaIDs == ["area-office-right"] }.count == 1)
    }

    private static func matchesHueScenesToEveryReconciledRoomAlias() {
        precondition(HueSceneRoomMatcher.matches(
            hueRoomName: "Computer",
            displayRoomName: "Кабинет",
            homeAssistantAreaNames: ["Computer", "Кабинет"]
        ))
    }

    private static func doesNotMatchHueScenesToAnUnrelatedRoom() {
        precondition(!HueSceneRoomMatcher.matches(
            hueRoomName: "Kitchen",
            displayRoomName: "Кабинет",
            homeAssistantAreaNames: ["Computer", "Кабинет"]
        ))
    }

    private static func preservesStableHueGroupLinkAcrossRoomRename() {
        let initial = HueGroupRoomLinkReconciler.reconcile(
            existing: [:],
            sceneGroups: [.init(id: "hue-living", roomName: "Living Room")],
            candidateRooms: [.init(
                id: "apple-living",
                displayName: "Living Room",
                homeAssistantAreaNames: [],
                linkedHueRoomNames: []
            )]
        )
        let renamed = HueGroupRoomLinkReconciler.reconcile(
            existing: initial,
            sceneGroups: [.init(id: "hue-living", roomName: "Salon")],
            candidateRooms: [.init(
                id: "apple-living",
                displayName: "Зал",
                homeAssistantAreaNames: [],
                linkedHueRoomNames: []
            )]
        )
        precondition(initial == ["hue-living": "apple-living"])
        precondition(renamed == initial)
    }

    private static func doesNotBootstrapAnAmbiguousHueGroupLink() {
        let links = HueGroupRoomLinkReconciler.reconcile(
            existing: [:],
            sceneGroups: [.init(id: "hue-office", roomName: "Office")],
            candidateRooms: [
                .init(id: "office-a", displayName: "Office", homeAssistantAreaNames: [], linkedHueRoomNames: []),
                .init(id: "office-b", displayName: "Office", homeAssistantAreaNames: [], linkedHueRoomNames: []),
            ]
        )
        precondition(links.isEmpty)
    }

    private static func preservesHueLinksWhileProviderInventoryIsUnavailable() {
        let links = HueGroupRoomLinkReconciler.reconcile(
            existing: ["hue-bedroom": "apple:bedroom"],
            sceneGroups: [.init(id: "hue-bedroom", roomName: "Renamed Hue room")],
            candidateRooms: [],
            preserveMissingAppleRooms: true
        )
        precondition(links == ["hue-bedroom": "apple:bedroom"])
    }

    private static func preservesHueGroupLinkAcrossAnEmptySceneLibrary() {
        let links = HueGroupRoomLinkReconciler.reconcile(
            existing: ["hue-bedroom": "apple:bedroom"],
            sceneGroups: [],
            candidateRooms: [.init(
                id: "apple:bedroom",
                displayName: "Bedroom",
                homeAssistantAreaNames: [],
                linkedHueRoomNames: []
            )]
        )
        precondition(links == ["hue-bedroom": "apple:bedroom"])
    }

    private static func placesLinkedProxyFragmentsInTheirHomeAssistantArea() {
        precondition(!LinkedDeviceRoomPlacement.belongs(
            appleRoomID: "apple-office",
            isHomeAssistantProxy: true,
            linkedHomeAssistantAreaID: "ha-bedroom",
            appleRoomIDs: ["apple-office"],
            homeAssistantAreaIDs: ["ha-office"]
        ))
        precondition(LinkedDeviceRoomPlacement.belongs(
            appleRoomID: "apple-office",
            isHomeAssistantProxy: true,
            linkedHomeAssistantAreaID: "ha-bedroom",
            appleRoomIDs: ["apple-bedroom"],
            homeAssistantAreaIDs: ["ha-bedroom"]
        ))
        precondition(LinkedDeviceRoomPlacement.belongs(
            appleRoomID: "apple-office",
            isHomeAssistantProxy: false,
            linkedHomeAssistantAreaID: "ha-bedroom",
            appleRoomIDs: ["apple-office"],
            homeAssistantAreaIDs: ["ha-office"]
        ))
        precondition(LinkedDeviceRoomPlacement.belongs(
            appleRoomID: "apple-office",
            isHomeAssistantProxy: true,
            linkedHomeAssistantAreaID: nil,
            appleRoomIDs: ["apple-office"],
            homeAssistantAreaIDs: []
        ))
        precondition(!LinkedDeviceRoomPlacement.isUnassigned(
            appleRoomID: nil,
            isHomeAssistantProxy: true,
            linkedHomeAssistantAreaID: "ha-bedroom"
        ))
        precondition(LinkedDeviceRoomPlacement.isUnassigned(
            appleRoomID: nil,
            isHomeAssistantProxy: true,
            linkedHomeAssistantAreaID: nil
        ))
    }
}

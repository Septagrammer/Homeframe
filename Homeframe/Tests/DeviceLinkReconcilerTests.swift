import Foundation

@main
enum DeviceLinkReconcilerTests {
    static func main() {
        linksOnlyUniqueExactNameAndRoom()
        neverLinksPrefixOrMissingRoom()
        marksRepeatedNamesAmbiguous()
        linksRepeatedNamesWhenRoomsDisambiguateThem()
        joinsNamedServiceFragmentsToTheirPhysicalDevice()
        joinsDifferentlyNamedHomeAssistantProxyFragments()
        linksUniqueHardwareIdentityAcrossDifferentNames()
        linksOneUniqueProxyAcrossAStaleAppleRoom()
        linksOneRoomlessHueRemoteThroughVerifiedProviderTopology()
        neverLinksRoomlessHueRemoteWithoutUniqueProviderTopology()
        neverJoinsAmbiguousIdenticalHardware()
        coalescesAmbiguousProviderMultisetsForPresentationOnly()
        preservesTheLargerProviderCardinality()
        keepsExplicitStructuralLink()
        canonicalizesFragmentsBeforeRoomPlacement()
        namespacesProviderIdentifiersAndRejectsDuplicateInput()
        resolvesOneDeterministicRoomForThePhysicalDevice()
        print("DeviceLinkReconcilerTests passed")
    }

    private static func linksOnlyUniqueExactNameAndRoom() {
        let links = DeviceLinkReconciler.resolve(
            appleDevices: [.init(id: "apple", name: "Desk Lamp", room: "Office")],
            homeAssistantDevices: [.init(id: "ha", name: "Desk Lamp", area: "Office")]
        )
        precondition(links["apple"] == .verified(homeAssistantDeviceID: "ha"))
    }

    private static func neverLinksPrefixOrMissingRoom() {
        let prefix = DeviceLinkReconciler.resolve(
            appleDevices: [.init(id: "apple", name: "Desk", room: "Office")],
            homeAssistantDevices: [.init(id: "ha", name: "Desk Lamp", area: "Office")]
        )
        precondition(prefix["apple"] == .unmatched)

        let missingRoom = DeviceLinkReconciler.resolve(
            appleDevices: [.init(id: "apple", name: "Desk Lamp", room: nil)],
            homeAssistantDevices: [.init(id: "ha", name: "Desk Lamp", area: "Office")]
        )
        precondition(missingRoom["apple"] == .ambiguous)
    }

    private static func marksRepeatedNamesAmbiguous() {
        let links = DeviceLinkReconciler.resolve(
            appleDevices: [
                .init(id: "left", name: "Lamp", room: "Office"),
                .init(id: "right", name: "Lamp", room: "Office"),
            ],
            homeAssistantDevices: [.init(id: "ha", name: "Lamp", area: "Office")]
        )
        precondition(links["left"] == .ambiguous)
        precondition(links["right"] == .ambiguous)
    }

    private static func linksRepeatedNamesWhenRoomsDisambiguateThem() {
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
        precondition(links["hall"] == .verified(homeAssistantDeviceID: "ha-hall"))
        precondition(links["kitchen"] == .verified(homeAssistantDeviceID: "ha-kitchen"))
    }

    private static func joinsNamedServiceFragmentsToTheirPhysicalDevice() {
        let links = DeviceLinkReconciler.resolve(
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
        precondition(links["door"] == .verified(homeAssistantDeviceID: "ha-door"))
        precondition(links["tamper"] == .verified(homeAssistantDeviceID: "ha-door"))
    }

    private static func linksUniqueHardwareIdentityAcrossDifferentNames() {
        let links = DeviceLinkReconciler.resolve(
            appleDevices: [
                .init(
                    id: "apple-purifier",
                    name: "Vital 200S Series",
                    room: "Bedroom",
                    manufacturer: "VeSync",
                    model: "LAP-V201S-AEUR"
                ),
            ],
            homeAssistantDevices: [
                .init(
                    id: "ha-purifier",
                    name: "Air Purifier",
                    area: "Bedroom",
                    manufacturer: "VeSync",
                    model: "LAP-V201S-AEUR"
                ),
            ]
        )
        precondition(links["apple-purifier"] == .verified(homeAssistantDeviceID: "ha-purifier"))
    }

    private static func linksOneUniqueProxyAcrossAStaleAppleRoom() {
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
        precondition(links[apple.id] == .verified(homeAssistantDeviceID: homeAssistant.id))
        precondition(PhysicalDevicePlacementResolver.resolve(
            accessories: [.init(
                accessoryID: apple.id,
                appleRoomID: "apple-office",
                isHomeAssistantProxy: true,
                controlWeight: 1
            )],
            linkedHomeAssistantAreaID: "ha-bedroom"
        ) == .homeAssistant("ha-bedroom"))

        let directApple = DeviceLinkReconciler.resolve(
            appleDevices: [.init(
                id: "direct",
                name: apple.name,
                room: apple.room,
                manufacturer: apple.manufacturer,
                model: apple.model,
                isHomeAssistantProxy: false
            )],
            homeAssistantDevices: [homeAssistant]
        )
        precondition(directApple["direct"] == .unmatched)

        let ambiguousHomeAssistant = DeviceLinkReconciler.resolve(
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
        precondition(ambiguousHomeAssistant[apple.id] != .verified(homeAssistantDeviceID: homeAssistant.id))
        precondition(ambiguousHomeAssistant[apple.id] != .verified(homeAssistantDeviceID: "ha-shelly-2"))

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
        precondition(ambiguousApple[apple.id] != .verified(homeAssistantDeviceID: homeAssistant.id))
        precondition(ambiguousApple[secondProxy.id] != .verified(homeAssistantDeviceID: homeAssistant.id))
    }

    private static func joinsDifferentlyNamedHomeAssistantProxyFragments() {
        let links = DeviceLinkReconciler.resolve(
            appleDevices: [
                .init(
                    id: "humidity",
                    name: "humidity",
                    room: "Bedroom",
                    manufacturer: "SONOFF",
                    model: "Temperature and humidity sensor",
                    isHomeAssistantProxy: true
                ),
                .init(
                    id: "temperature",
                    name: "Humidity sensor Temperature",
                    room: "Bedroom",
                    manufacturer: "SONOFF",
                    model: "Temperature and humidity sensor",
                    isHomeAssistantProxy: true
                ),
            ],
            homeAssistantDevices: [
                .init(
                    id: "ha-climate",
                    name: "Humidity sensor",
                    area: "Bedroom",
                    manufacturer: "SONOFF",
                    model: "Temperature and humidity sensor"
                ),
            ]
        )
        precondition(links["humidity"] == .verified(homeAssistantDeviceID: "ha-climate"))
        precondition(links["temperature"] == .verified(homeAssistantDeviceID: "ha-climate"))

        let ambiguousPhysicalDevices = DeviceLinkReconciler.resolve(
            appleDevices: [
                .init(
                    id: "window",
                    name: "Window",
                    room: "Bedroom",
                    manufacturer: "Aqara",
                    model: "Roller shade driver E1",
                    isHomeAssistantProxy: true
                ),
                .init(
                    id: "curtain",
                    name: "Curtain",
                    room: "Bedroom",
                    manufacturer: "Aqara",
                    model: "Roller shade driver E1",
                    isHomeAssistantProxy: true
                ),
            ],
            homeAssistantDevices: [
                .init(id: "ha-left", name: "Left", area: "Bedroom", manufacturer: "Aqara", model: "Roller shade driver E1"),
                .init(id: "ha-right", name: "Right", area: "Bedroom", manufacturer: "Aqara", model: "Roller shade driver E1"),
            ]
        )
        precondition(ambiguousPhysicalDevices["window"] != .verified(homeAssistantDeviceID: "ha-left"))
        precondition(ambiguousPhysicalDevices["window"] != .verified(homeAssistantDeviceID: "ha-right"))
        precondition(ambiguousPhysicalDevices["curtain"] != .verified(homeAssistantDeviceID: "ha-left"))
        precondition(ambiguousPhysicalDevices["curtain"] != .verified(homeAssistantDeviceID: "ha-right"))
    }

    private static func linksOneRoomlessHueRemoteThroughVerifiedProviderTopology() {
        let links = DeviceLinkReconciler.resolve(
            appleDevices: [.init(
                id: "apple-dimmer",
                name: "Hue dimmer switch 3",
                room: "Bedroom",
                manufacturer: "Signify Netherlands B.V.",
                model: "RWL022",
                isPhilipsHueBridgeAccessory: true
            )],
            homeAssistantDevices: [.init(
                id: "ha-dimmer",
                name: "Hue dimmer switch 3",
                area: nil,
                manufacturer: "Signify Netherlands B.V.",
                model: "Hue dimmer switch",
                isPhilipsHueDevice: true
            )]
        )

        precondition(links["apple-dimmer"] == .verified(homeAssistantDeviceID: "ha-dimmer"))
        precondition(PhysicalDevicePlacementResolver.resolve(
            accessories: [.init(
                accessoryID: "apple-dimmer",
                appleRoomID: "apple-bedroom",
                isHomeAssistantProxy: false,
                controlWeight: 0
            )],
            linkedHomeAssistantAreaID: nil
        ) == .appleHome("apple-bedroom"))
    }

    private static func neverLinksRoomlessHueRemoteWithoutUniqueProviderTopology() {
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

        let nonHue = DeviceLinkReconciler.resolve(
            appleDevices: [.init(
                id: apple.id,
                name: apple.name,
                room: apple.room,
                manufacturer: apple.manufacturer,
                model: apple.model
            )],
            homeAssistantDevices: [homeAssistant]
        )
        precondition(nonHue[apple.id] != .verified(homeAssistantDeviceID: homeAssistant.id))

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
        precondition(incompatibleModel[apple.id] != .verified(homeAssistantDeviceID: homeAssistant.id))

        let repeated = DeviceLinkReconciler.resolve(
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
        precondition(repeated[apple.id] != .verified(homeAssistantDeviceID: homeAssistant.id))
        precondition(repeated[apple.id] != .verified(homeAssistantDeviceID: "ha-dimmer-duplicate"))
    }

    private static func neverJoinsAmbiguousIdenticalHardware() {
        let links = DeviceLinkReconciler.resolve(
            appleDevices: [
                .init(id: "left", name: "Left", room: "Office", manufacturer: "Acme", model: "Plug"),
                .init(id: "right", name: "Right", room: "Office", manufacturer: "Acme", model: "Plug"),
            ],
            homeAssistantDevices: [
                .init(id: "ha", name: "Desk", area: "Office", manufacturer: "Acme", model: "Plug"),
            ]
        )
        precondition(links["left"] == .unmatched)
        precondition(links["right"] == .unmatched)
    }

    private static func coalescesAmbiguousProviderMultisetsForPresentationOnly() {
        let appleDevices: [DeviceLinkReconciler.AppleDevice] = [
            .init(id: "left", name: "Sonos Era 100", room: "Living Room", manufacturer: "Sonos", model: "Era 100"),
            .init(id: "right", name: "Sonos Era 100", room: "Living Room", manufacturer: "Sonos", model: "Era 100"),
        ]
        let homeAssistantDevices: [DeviceLinkReconciler.HomeAssistantDevice] = [
            .init(id: "ha", name: "Sonos Era 100", area: "Living Room", manufacturer: "Sonos", model: "Era 100"),
        ]
        let links = DeviceLinkReconciler.resolve(
            appleDevices: appleDevices,
            homeAssistantDevices: homeAssistantDevices
        )
        precondition(links["left"] == .ambiguous)
        precondition(links["right"] == .ambiguous)
        precondition(DeviceLinkReconciler.presentationShadowedHomeAssistantDeviceIDs(
            appleDevices: appleDevices,
            homeAssistantDevices: homeAssistantDevices,
            links: links
        ) == ["ha"])
    }

    private static func preservesTheLargerProviderCardinality() {
        let appleDevices: [DeviceLinkReconciler.AppleDevice] = [
            .init(id: "apple", name: "Smoke Detector", room: "Hallway", manufacturer: "Acme", model: "Smoke 1"),
        ]
        let homeAssistantDevices: [DeviceLinkReconciler.HomeAssistantDevice] = [
            .init(id: "ha-a", name: "Smoke Detector", area: "Hallway", manufacturer: "Acme", model: "Smoke 1"),
            .init(id: "ha-b", name: "Smoke Detector", area: "Hallway", manufacturer: "Acme", model: "Smoke 1"),
        ]
        let links = DeviceLinkReconciler.resolve(
            appleDevices: appleDevices,
            homeAssistantDevices: homeAssistantDevices
        )
        let shadowed = DeviceLinkReconciler.presentationShadowedHomeAssistantDeviceIDs(
            appleDevices: appleDevices,
            homeAssistantDevices: homeAssistantDevices,
            links: links
        )

        // One provider reports one device and the other reports two. Exactly
        // two cards remain; coalescing must neither add to three nor collapse
        // two physical detectors into one.
        precondition(shadowed.count == 1)
        precondition(appleDevices.count + homeAssistantDevices.count - shadowed.count == 2)
    }

    private static func keepsExplicitStructuralLink() {
        let links = DeviceLinkReconciler.resolve(
            appleDevices: [.init(id: "window-proxy", name: "Window", room: "Bedroom")],
            homeAssistantDevices: [.init(id: "curtain", name: "Curtain", area: "Bedroom")],
            explicitLinks: ["window-proxy": "curtain"]
        )
        precondition(links["window-proxy"] == .verified(homeAssistantDeviceID: "curtain"))
    }

    private static func canonicalizesFragmentsBeforeRoomPlacement() {
        let groups = PhysicalDevicePresentationResolver.resolve([
            .init(
                id: "curtain-service",
                isHomeAssistantProxy: true,
                liveHomeAssistantDeviceID: nil,
                persistedPhysicalGroupID: "physical-curtain"
            ),
            .init(
                id: "window-service",
                isHomeAssistantProxy: true,
                liveHomeAssistantDeviceID: nil,
                persistedPhysicalGroupID: "physical-curtain"
            ),
            .init(
                id: "humidity-service",
                isHomeAssistantProxy: true,
                liveHomeAssistantDeviceID: "climate-sensor",
                persistedPhysicalGroupID: "climate-sensor"
            ),
            .init(
                id: "temperature-service",
                isHomeAssistantProxy: true,
                liveHomeAssistantDeviceID: "climate-sensor",
                persistedPhysicalGroupID: "climate-sensor"
            ),
        ])
        precondition(groups == [
            .init(
                id: "home-assistant:climate-sensor",
                appleAccessoryIDs: ["humidity-service", "temperature-service"],
                liveHomeAssistantDeviceID: "climate-sensor",
                requiresHomeAssistantHealth: true
            ),
            .init(
                id: "home-assistant:physical-curtain",
                appleAccessoryIDs: ["curtain-service", "window-service"],
                liveHomeAssistantDeviceID: nil,
                requiresHomeAssistantHealth: true
            ),
        ])
    }

    private static func namespacesProviderIdentifiersAndRejectsDuplicateInput() {
        let groups = PhysicalDevicePresentationResolver.resolve([
            .init(
                id: "same",
                isHomeAssistantProxy: false,
                liveHomeAssistantDeviceID: nil,
                persistedPhysicalGroupID: nil
            ),
            .init(
                id: "proxy",
                isHomeAssistantProxy: true,
                liveHomeAssistantDeviceID: "same",
                persistedPhysicalGroupID: "same"
            ),
            .init(
                id: "duplicate",
                isHomeAssistantProxy: false,
                liveHomeAssistantDeviceID: nil,
                persistedPhysicalGroupID: nil
            ),
            .init(
                id: "duplicate",
                isHomeAssistantProxy: true,
                liveHomeAssistantDeviceID: "other",
                persistedPhysicalGroupID: "other"
            ),
        ])
        precondition(groups.map(\.id) == ["apple-home:same", "home-assistant:same"])
        precondition(groups.allSatisfy { !$0.appleAccessoryIDs.contains("duplicate") })
        precondition(groups.first(where: { $0.id == "apple-home:same" })?.requiresHomeAssistantHealth == false)
        precondition(groups.first(where: { $0.id == "home-assistant:same" })?.requiresHomeAssistantHealth == true)
    }

    private static func resolvesOneDeterministicRoomForThePhysicalDevice() {
        precondition(PhysicalDeviceRoomResolver.appleRoomID(for: [
            .init(accessoryID: "curtain", roomID: "office", isDirectAppleHome: false, controlWeight: 0),
            .init(accessoryID: "window", roomID: "bedroom", isDirectAppleHome: false, controlWeight: 2),
        ]) == "bedroom")
        precondition(PhysicalDeviceRoomResolver.appleRoomID(for: [
            .init(accessoryID: "direct", roomID: "living-room", isDirectAppleHome: true, controlWeight: 1),
            .init(accessoryID: "proxy", roomID: "office", isDirectAppleHome: false, controlWeight: 3),
        ]) == "living-room")
    }
}

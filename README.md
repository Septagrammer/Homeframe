# Homeframe

Homeframe is one shared SwiftUI dashboard for iPhone, iPad and Mac Catalyst,
covering Apple Home, Home Assistant and Philips Hue. All three integrations
run natively inside the application;
there is no companion daemon, Python service, MCP server or external bridge
process to install or keep alive.

## Integrations

- Apple Home uses HomeKit and the application's Home entitlement.
- Home Assistant uses native REST and WebSocket clients. Homeframe verifies a
  local URL and long-lived token before replacing its Keychain record.
- Philips Hue uses local discovery, physical-button pairing and certificate-
  pinned HTTPS. Scene reads and activation go directly to the Hue Bridge.

The first-launch flow offers each provider separately. A provider may be
skipped and connected later from Settings. A saved credential is not reported
as connected until the provider has answered a live verification request.

## Security

Credentials stay in application-owned Keychain records. Never commit Home
Assistant tokens, account passwords, Home Assistant configuration, Hue keys,
certificates or Keychain exports. See [SECURITY.md](SECURITY.md) for the exact
credential boundary.

The historical bundle identifier `dev.pavlo.AppleHomeCompanion` is retained
only to preserve HomeKit entitlement and permission continuity. The product
name and user-facing identity are Homeframe.

## Build and test

```sh
xcodebuild -project Homeframe/Homeframe.xcodeproj -scheme Homeframe \
  -destination 'platform=macOS,variant=Mac Catalyst' test CODE_SIGNING_ALLOWED=NO

swiftc Homeframe/Sources/RoomReconciler.swift Homeframe/Tests/RoomReconcilerTests.swift \
  -o /tmp/room-reconciler-tests && /tmp/room-reconciler-tests
swiftc Homeframe/Sources/DeviceCardPresentation.swift Homeframe/Tests/DeviceCardPresentationTests.swift \
  -o /tmp/device-card-presentation-tests && /tmp/device-card-presentation-tests
swiftc Homeframe/Sources/DeviceLinkReconciler.swift Homeframe/Tests/DeviceLinkReconcilerTests.swift \
  -o /tmp/device-link-tests && /tmp/device-link-tests
swiftc Homeframe/Sources/HomeframeLogic.swift Homeframe/Tests/HomeframeLogicTests.swift \
  -o /tmp/homeframe-logic-tests && /tmp/homeframe-logic-tests
swiftc Homeframe/Sources/AdaptivePresentation.swift Homeframe/Tests/AdaptivePresentationTests.swift \
  -o /tmp/adaptive-presentation-tests && /tmp/adaptive-presentation-tests

xcodebuild -project Homeframe/Homeframe.xcodeproj -scheme Homeframe \
  -destination 'platform=iOS Simulator,name=iPhone 16' test CODE_SIGNING_ALLOWED=NO
```

A runnable build on a physical Apple device must retain its normal Apple
Development signature; an unsigned test product cannot access HomeKit.

## Contracts

- [First-launch integration setup](docs/first-launch-setup.md)
- [Native integration lifecycle](docs/native-integrations.md)
- [UI and product logic contract](docs/homeframe-ui-contract.md)

The contracts define provider authority, duplicate prevention, room merging,
stale-state behavior, retry boundaries and visual release checks. Changes to
those behaviors require regression coverage at the shared domain boundary.

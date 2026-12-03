# Homeframe UI contract

This is a release gate for every change to the Homeframe dashboard. It exists to
prevent device cards, controls, and source badges from overflowing or changing
their geometry unpredictably.

## Non-negotiable layout invariants

1. Every device card has the same `cardHeight` within a dashboard grid and is
   clipped to its rounded-card shape. No child view may draw into a neighbouring
   card or outside the dashboard.
2. The grid, not an individual card, owns card width. A card must use the
   proposed grid width; it must never expand the column because of its content.
3. Device names are one line and may tighten or truncate, but must not move,
   resize, or overlap controls.
4. Source badges never shrink, truncate, or wrap their own text. The badge row
   uses one line when it fits and at most two lines otherwise; the card height
   remains fixed and no badge may overflow its bounds.
   Source colours are muted provenance markers: low-opacity background and
   border, restrained semantic-colour text. They must never compete with an
   active light's colour or a scene palette.
   In the two-column compact iPhone grid, provenance uses fixed-size provider
   icon chips with full accessibility labels instead of text badges. This is
   the only compact exception; it preserves every source without clipping or
   forcing variable card geometry.
5. A control has a fixed visual container. Flexible shapes such as `Capsule`
   and `Circle` must be clipped to that container so a parent card cannot make
   their drawing area larger than intended.
6. Interactive controls stay inside their own card and reserve enough room for
   labels. Controls must never be positioned by an unconstrained `Spacer` that
   can place them beyond the card edge.
7. A dashboard room with neither lighting controls nor a scene affordance uses
   the compact clickable room title directly above its grid. It must not render
   a hidden expanded header or reserve vertical space for absent controls.
8. An iPhone compact dashboard uses two equal-width device-card columns at all
   supported portrait widths. It falls back to one column only when two 136 pt
   cards plus the documented spacing cannot fit. iPad and Catalyst keep their
   regular adaptive minimums. Accessibility Dynamic Type sizes use one
   full-width card so readable labels and controls take priority over density.
   Compact cards are 100 pt tall, making them visibly wider than tall on the
   standard iPhone 16 Pro viewport. Source provenance, readings, brightness,
   and availability share one bounded bottom row. Power controls overlay the
   title side of the card and keep a 44 pt tap target without increasing the
   card height.
9. Room-brightness values are one atomic, monospaced label from `0%` through
   `100%`. The numeric value and percent sign must never wrap onto separate
   lines at any supported window width or compact presentation.

## Prohibited patterns

- Do not use `.fixedSize(horizontal: true, ...)` on an entire card row that can
  contain a variable number of badges, labels, or scene buttons. An individual
  badge may keep its intrinsic one-line width only inside the documented
  one-line/two-line `ViewThatFits` layout.
- Do not rely on `.background(..., in: RoundedRectangle(...))` as clipping. It
  paints a background only; add `.clipShape(RoundedRectangle(...))` when child
  content must be contained.
- Do not let a flexible `Shape` inherit the height of a card when the intended
  control size is smaller. Give the control an explicit frame and clip it.
- Do not make a card's height depend on its content. Add content to a details
  sheet when it does not fit the stable card design.

## Device availability states

Every card has one presentation state, resolved before SwiftUI chooses its
colours. This keeps the dashboard readable without turning sensor metadata
into a false on/off state. Bridge accessories are filtered before cards are
built.

| State | Rule | Appearance |
| --- | --- | --- |
| `offline` | Every independent Apple Home and Home Assistant source reports the device unavailable, or an HA-exported proxy has no fresh HA health state. One live independent source keeps a merged card online. | Standard card, muted red `offline` label. |
| `available` | The device is online but inactive, or is a sensor. | Slightly lighter neutral card with a thin neutral border. |
| `active` | An online non-sensor actuator reports active power. | Subtle selected-accent background and border. |

Resolution priority is strict: `offline` wins only after all linked sources are
offline, then `available` for every sensor, then `active` for powered
actuators. A sensor must never receive the active appearance merely because
its integration exposes a technical power/active characteristic.

### Active-light colour treatment

An active light card may echo the lamp's current colour, not the app accent.
Use only a powered Apple Home light with current hue/saturation, or its colour
temperature when it has no saturated colour. Preserve the hue but soften the
result: reduce saturation, clamp brightness, and apply it as a low-opacity
card background without an outline. In dark theme the colour treatment
should be visibly stronger than the neutral card, while retaining text and
badge contrast. Do not colour cards for sensors,
bridges, plugs, Home Assistant-only lights without a verified current colour,
or inactive lamps. A scene that changes colour while a lamp stays on must
animate this visual treatment locally.

An active lighting card with a verified brightness value shows a compact
sun-icon percentage beneath its source badges. Do not show a remembered
brightness for an off lamp, and never show this value on a plug, switch,
sensor, bridge, or non-light actuator.

HomeKit colour temperature is stored in mired, the inverse of kelvin. The
control must reverse that transport value only at the UI boundary: the visible
slider runs from lower, warmer Kelvin on the left to higher, cooler Kelvin on
the right, while writes continue to use the original HomeKit mired value.

### Availability-source invariant

Availability is a property of the **merged card**, not an individual badge.
Apple Home and Home Assistant can disagree temporarily: HomeKit may retain a
stale `isReachable == false` value for a Hue remote while its Home Assistant
device is still online and usable. The dashboard must therefore use this exact
truth table:

| Apple Home sources | Home Assistant source | Card is offline? |
| --- | --- | --- |
| At least one reachable | any state | No |
| All unreachable | `available == true` | No |
| All unreachable | `available == false` | Yes |
| No Apple source | `available == false` | Yes |
| Apple-only, all unreachable | no Home Assistant source | Yes |

An accessory bridged by **Home Assistant Bridge** is not an independent Apple
Home source. Its HomeKit reachability only shows that the bridge itself is
connected to Apple Home; it must not conceal an unavailable Home Assistant
device or control. Only a direct Apple Home accessory or one behind an
independent bridge (for example Philips Hue Bridge) may keep a merged card
online when Home Assistant reports the linked device unavailable.

The UI must use presentation freshness for availability, sensor readings,
active-state emphasis and displayed brightness. Mutation freshness is stricter:
every ordinary HA event pauses controls until the event-triggered REST snapshot
arrives. That temporary read-only interval is not an outage and must never make
all HA sensors flash or remain `offline`. It must also never remove confirmed
secondary telemetry, including a curtain's current-position label and slider,
when an unrelated room-light command starts the refresh. Secondary HomeKit
proxy controls are selected with presentation freshness and independently made
read-only with mutation freshness. A real stream disconnect/restart or a
failed/rejected snapshot invalidates both freshness tracks.

Source provenance is independent of live control availability. Any Apple Home
accessory explicitly identified as a Home Assistant Bridge proxy keeps both
`Apple Home` and `Home Assistant` badges while the direct HA inventory is
loading, stale, or reconnecting. This topology evidence may affect badges but
must not by itself authorize HA control, management, or arbitrary card merges.
Native Apple devices discovered separately by HA remain Apple-only.

Safety-sensor details must also survive a provider reconnect. Snapshot the
readable HomeKit smoke, carbon-monoxide/gas, contact, leak, motion, occupancy,
tamper, low-battery, temperature and humidity characteristics and subscribe to
their updates. Fresh HA details are authoritative per device class; HomeKit
fills only missing classes. Reject binary values other than the documented
`0`/`1` enum, deduplicate repeated service characteristics, and never replace
an unknown value with a fabricated all-clear state. A device-details sheet
must not become empty merely because the direct HA inventory is reconnecting.

For dashboard room placement, a verified Home Assistant proxy follows its
linked HA registry area's stable ID even when the corresponding Apple Home
service fragment is still assigned to an old room. This is presentation only:
it must not silently mutate either provider. Direct Apple Home accessories and
unlinked proxies remain owned by their Apple room. This rule keeps all service
fragments of one physical HA device on one card and prevents a stale proxy
fragment from moving the merged card into the wrong room. A linked proxy whose
Apple room is missing belongs only to its HA area and must not also appear in
the Unassigned section.

Verified physical-device links between Home Assistant and its Apple Home
proxy fragments are durable local topology. Persist every unique automatic
match after a fresh HA inventory and use the last verified device ID to group
proxy fragments while HA reconnects. This offline grouping is presentation
evidence only: it must not create HA controls, badges on direct Apple devices,
or management authority. A fresh unique HA match may replace a stale saved
link; a missing/failed refresh must not erase it. This keeps split services
such as Curtain/Window and Temperature/Humidity on one physical-device card
across relaunches.

Persistence has two deliberately separate scopes. Provider authority is keyed
by the exact HA configuration generation plus Apple Home ID and may participate
in matching only while that generation is current. Physical presentation
groups are keyed by Apple Home ID alone because the physical accessory does not
become two devices when HA is unavailable. A presentation group is consumed
only by the canonical card projection; it may not create a provider badge,
control route, availability result, sensor value, rename, move, or delete
authority. Never clear presentation groups merely because an HA refresh failed
or returned an empty inventory.

Never implement this as “any source says unavailable.” A red `offline` label
means that **no linked source can currently operate or report the device**.
An accessory exported to Apple Home by Home Assistant is not a linked health
source: its HomeKit `reachable` bit proves only that the HA bridge is reachable.
The exact HA entity/device state is authoritative. If the app knows a card is
an HA proxy but has no fresh HA inventory, it must fail closed: render the card
offline, suppress remembered proxy power/brightness, and expose no proxy
control. A direct Apple Home accessory on the same physical card remains an
independent source and may keep that card online.
The `requiresHomeAssistantHealth` / `homeAssistantHealthRequired` argument is
mandatory at every presentation and control boundary; it must never acquire a
default value. This makes a new caller choose its authority explicitly instead
of silently restoring bridge reachability as physical-device health.
When modifying card reconciliation or availability, the pure
`DeviceCardPresentationTests` suite must cover both disagreement directions:
Apple unavailable / Home Assistant available, direct Apple available / Home
Assistant unavailable, Home Assistant Bridge proxy available / underlying Home
Assistant device unavailable, and missing HA inventory for a known proxy. Keep
the availability and control-authority truth tables in both the pure Swift
suite and XCTest so provider-loss permutations remain release-gating tests.

## Virtual room aggregates

Philips Hue publishes each Hue room to Home Assistant as a synthetic light
device with a Signify manufacturer and `Room` model. It is not an additional
physical device: Homeframe already renders that room and provides a room-wide
light control in its header. These aggregates must be excluded from the device
grid, regardless of their generated name or availability. Do not filter by a
room-name string; use the stable manufacturer/model signature and keep a pure
test for both the aggregate and an ordinary Hue light.

## Window-level controls

The settings action is a window-level control, not room content. It is pinned
with a `topTrailing` viewport overlay so its location is independent of the
first room header and of scroll position. Do not move it into a system toolbar:
Catalyst can reserve, hide, or truncate that toolbar in a restored narrow
window.

`SettingsControlLayout` in `Homeframe/Sources/ContentView.swift` is the only
source of truth for this control's visual geometry:

| Metric | Meaning | Current value |
| --- | --- | --- |
| `glyphSize` | SF Symbol point size, independent of the hit target. | 21 pt |
| `diameter` | Circular visible target and hit area. | 48 pt |
| `topInset` / `trailingInset` | Symmetric insets from the viewport corner. | 16 pt |
| `horizontalNudge` / `verticalNudge` | Final Catalyst calibration after the insets. | +2 / −45 pt |

Never scatter a new `.padding` or `.offset` for this button through the view.
If it needs a visual adjustment, change the relevant named metric once, state
the requested delta in the commit, and validate the result at all target window
sizes. The control must remain fully inside the visible window, clear of the
title-bar edge and scroll indicator, with an accessible 44 pt-or-larger hit
target.

### Product title

Mac Catalyst owns the system title-bar typography; it does not provide a safe
API for changing the title's font size or weight. `HomeframeApp` therefore
hides that unstyleable native title and the dashboard renders the sole product
title itself, centred in the free title-bar area. `WindowTitleLayout` owns the
title's independent vertical calibration. The `Homeframe` heading is 22 pt bold and is
deliberately larger and stronger than a room header (`title3`, semibold).
Never show both titles at the same time, and do not put this label in the
scrolling room content.

## Device-management contract

Device cards are a presentation layer, not an identity authority. A card can
combine several Apple Home services and one Home Assistant device. The source
targets are therefore fixed from the card's stable identifiers when its
management panel opens; they must never be rediscovered from display text.

1. Rename and room assignment use stable identifiers only: Apple Home UUIDs,
   Home Assistant `device_id`, and Home Assistant `area_id`. A name, room
   label, manufacturer, or fuzzy match is never accepted as a write target.
2. Rename applies to every source already linked to that exact card. The UI
   must not offer redundant source toggles or infer an additional target from
   a name match while saving.
3. Moving a card never creates rooms implicitly. Apple Home accessories are
   assigned only to an existing room UUID; Home Assistant devices are assigned
   only to an existing area ID.
4. Apple Home removal requires a destructive confirmation and calls only
   `HMHome.removeAccessory`. It must name the source and state that it does
   not erase the physical device.
5. Home Assistant has no generic, safe equivalent of deleting one device: a
   device may belong to an integration entry shared with other devices.
   Homeframe must never remove a config entry or integration as a substitute
   for device deletion. The management UI explains that removal belongs in the
   source integration until a future integration-specific operation explicitly
   proves that it is single-device and safe.
6. Apple Home accessory pairing is unavailable to this Mac Catalyst target.
   Do not ship a non-functional add button. Pair an accessory on iPhone/iPad
   or add it through the relevant Home Assistant integration, then Homeframe
   will discover it on refresh.

When adding a management action, test its bridge payload separately and test
the rejected/unsupported path. A build is not proof that a destructive action
is safe.

## Apple Home inventory synchronisation

`HMHomeManagerDelegate` alone is insufficient for keeping an existing home's
card grid current. `HomeStore` must register itself as the `HMHomeDelegate` of
every current home after a manager update and during refresh. Accessory add,
accessory removal, and room assignment changes each schedule a debounced
refresh. A card removed from Apple Home must disappear without requiring an
application restart; a stale Apple Home snapshot must never keep its badge or
control visible.

`HomeStore` must also register as `HMAccessoryDelegate` for every discovered
accessory and enable notifications for power, position, brightness, hue,
saturation, and colour-temperature characteristics that support them. A value
or reachability callback replaces the Apple Home snapshot after a short
coalescing delay. It must not launch a Home Assistant request or a full
characteristic polling cycle. For a merged card, a direct Apple Home accessory
is authoritative for power. A Home Assistant Bridge accessory is only a proxy:
when a matching Home Assistant device exists, use the Home Assistant state and
never allow the proxy's stale `on` to override it.

Home Assistant state has the same live-update guarantee. Homeframe itself owns
one durable, authenticated WebSocket subscription to `state_changed`,
`area_registry_updated`, `device_registry_updated`, and
`entity_registry_updated`. There is no external process in the application's
read or control path. The in-process stream exposes a `(stream_id, revision)`
cursor to `HomeStore`; a revision is valid only within one stream identity.
Never add periodic UI polling or one WebSocket per card. Coalesce event bursts
and rate-limit complete dashboard reads to at most one per second. The native
client reconnects after a Home Assistant or network restart without an app
relaunch.

The subscription is healthy only after Home Assistant acknowledges all four
event subscriptions. Result frames are correlated by subscription ID; valid
events interleaved with the setup acknowledgements are retained and coalesced
into the connection's one mandatory snapshot. A disconnect, successful
reconnect, or committed credential reload starts a new stream
identity and wakes outstanding long polls. A reconnect also emits a refresh
revision even if no state event follows, so changes made during the gap cannot
remain invisible. Callbacks from an older credential generation are ignored.
Dashboard snapshots always consume the complete `/api/states` response; the
bounded entity-list CLI is not a valid dashboard data source.

All WebSocket commands, including registry reads performed on short-lived
connections, draw IDs from the same locked process-wide allocator. No caller
may hard-code or locally restart command IDs. This invariant prevents
overlapping refreshes or transport connection reuse from producing Home
Assistant's `id_reuse` response and a false stale-data banner.

Every dashboard snapshot captures the native stream ID and opaque Keychain
configuration generation before registry/state reads. Homeframe may commit it
only if the same stream is still connected to that generation afterward. A
normal state revision changing during the reads does not by itself reject the
snapshot; doing so could starve publication in a busy home. A credential
reload, disconnect, or reconnect changes the stream identity and makes a late
response harmless.

A matching REST dashboard is necessary but not sufficient to authorize a
write. Homeframe keeps the cache read-only until it has also observed a known,
healthy event stream for that stream ID. A disconnected or stale subscription
immediately revokes mutation authority; a later successful REST read must not
silently re-enable controls while the event stream is still stale. Cached cards
remain visible with an actionable stale-data state until both authorities are
current again.

Dashboard publication is fail-closed across the registry and state reads.
Every area, device, entity and state item must be an object with its required
typed ID; IDs are unique; device/area references resolve; every entity registry
record explicitly contains `device_id` (which may be null); and duplicate state
records are forbidden. A malformed member rejects the complete snapshot and
retains the last confirmed cache. Skipping one bad item and presenting the rest
as authoritative is forbidden.

If a dashboard snapshot fails, retain the last confirmed data and present the
recovery owned by that failure. A transient disconnect gets Retry and at most
three automatic attempts with bounded backoff. A macOS local-network denial,
confirmed by the app-owned Bonjour authorization browser rather than inferred
from an ambiguous URLSession route error, gets Open System Settings and
suspends both dashboard and event-stream retry until the user explicitly
retries. Authentication or malformed protocol data
gets Reconnect and never loops in the background. Never clear an HA snapshot
merely because one background request failed, and never label a permission
denial or rejected token as generic stale data.

HA URL and token form one credential generation and are committed as one
Homeframe-owned Keychain record. Reconfiguration is copy-verify-switch: the app
authenticates the candidate through both HTTP and WebSocket before replacing
the current record. It then cancels the old socket, rotates stream identity,
and establishes the committed generation. Failure leaves the previous record,
socket and confirmed dashboard recoverable. Tokens never enter UserDefaults,
logs, command arguments, errors or repository files. A legacy CLI Keychain
record is accepted only through the explicitly invoked copy-only migration
tool. Homeframe runtime and diagnostic paths never query that namespace, so a
normal launch cannot display a Keychain authorization prompt for the CLI
record.

Removing a legacy credential source is a migration, not a code-cleanup step.
Before deletion, the replacement Homeframe record must exist, decode, and pass
the real authenticated connection check. If that proof is unavailable, keep
the legacy record untouched and require an explicit in-app reconnect; never
leave a running process with credentials that disappear on the next launch.

The service boundary validates the complete command. Each domain has an exact
service allowlist. `service_data` always requires `entity_id`, accepts one ID
from that same domain, and rejects arrays, area/device targets, nested objects
and unknown keys. A call may target exactly one entity because the HA REST
success response cannot confirm individual targets in a batch. Only
`light.turn_on` may additionally carry integer `brightness_pct` from 0 through
100; only
`cover.set_cover_position` may carry integer `position` in the same range.
Validation happens before the authenticated HA client sends any request.
Every mutation also carries `expected_generation` from the dashboard snapshot
or exact `control_state` response. The native client compares it with its
current Keychain generation and healthy stream before mutation. This prevents
a card selected under one HA instance from being sent to a newly configured
instance.

`control_state` accepts only one validated `entity_id` and returns only its
exact state, availability, optional brightness/cover position, and
`configuration_generation`. It is the confirmation/read-authority endpoint;
the UI must not poll the full dashboard to confirm one actuator.

A successful HA service HTTP response is not completion. After `turn_on`,
`turn_off`, light brightness, or cover position, Homeframe polls that exact
entity for at most 2.5 seconds and returns `outcome: confirmed` only after the
requested state is observed. Timeout or malformed/unavailable confirmation is
`outcome: unknown`. Cover open/close/stop returns `outcome: accepted` because
there is no exact immediate terminal state to prove. `brightness_pct: 0` is
translated to `light.turn_off` and confirmed as off. Unknown/accepted outcomes
must be refreshed before an explicit retry and must never be presented as
completed merely because HA returned HTTP 200.

## Multi-source mutation contract

Apple Home and Home Assistant are separate authorities. A rename or room move
of one merged card may require multiple writes, but it is not an atomic
transaction. Every write must use the card's fixed stable IDs and report its
own source outcome. After all writes settle, issue exactly one consolidated
refresh, even if one source failed.

When only a subset succeeds, the management panel must stay open and state the
completed and failed sources together with the source error. It must never say
that the card was changed everywhere, hide a partial failure, or retry a source
that already succeeded. The retry ledger and its desired replacement belong to
`HomeStore`, not to the sheet: closing/reopening the sheet or an automatic card
link split must preserve the exact pending rename/room/area operation. A later
retry targets the current stable IDs only, restores a destination only while
that room/area still exists, and treats a target already at the desired value
as confirmed without issuing a duplicate write. Complete success clears that
operation's ledger; a different desired value creates a new operation.

Retry plans are process-lifetime recovery state. They survive SwiftUI view,
sheet and room-route recreation, including an automatic merged-card split, but
are not replayed after application termination. A new process must first read
fresh provider state so a command that committed immediately before a crash is
not duplicated. Across multiple Homeframe windows there may be only one active
attempt for the same logical management scope; a second attempt is rejected as
already in progress and must not replace the first callback token.

## Home Assistant availability and discovery contract

For an HA device with a power-capable entity (`cover`, `light`, `switch`, `fan`,
or `humidifier`), availability is derived from those controls only. A working
temperature, battery, diagnostic, or other sensor must never turn an
unavailable actuator into an online card. Sensor-only devices may derive
availability from their non-diagnostic state entities. Card-level source
resolution remains governed by the availability-source invariant above.

Every published cover control carries its HA entity state and, when HA reports
a valid `current_position`, an integer `position` from 0 through 100. An
unavailable cover remains present as an unavailable control so a reachable
HomeKit proxy cannot bypass HA authority or show stale position controls.

### Air-purifier telemetry and control

One physical purifier is one card. Its power service, fan entity, air-quality
sensor, PM2.5 sensor and filter diagnostic must be grouped by stable physical
device identity; none of those channels may become a second accessory card.

For a linked purifier, a fresh HA snapshot is authoritative for percentage,
percentage step, current preset and the provider's exact preset list. The card
shows fresh air quality and PM2.5; filter lifetime and other diagnostics belong
in the details sheet. If HA is stale or the physical fan is unavailable, its
cached telemetry is not a live fallback. A direct Apple Home air-quality or
PM2.5 characteristic may be shown instead, but an absent/unknown value is never
rendered as zero or as a healthy reading.

The mode picker contains only `Manual` plus presets advertised by the same fan
entity. Speed is bounded to 0...100 and uses the provider's positive step. A
mode or speed mutation is allowed only while that exact HA control and its
configuration generation are fresh. HTTP acceptance is not success: the app
reads the entity back and updates the UI only after the requested percentage or
preset is confirmed. Malformed percentages, steps, preset lists and current
presets remove only the invalid optional control value. They never publish an
unsafe mutation target and never reject the otherwise valid device or dashboard.

An unmatched HA-only device with no area belongs in the visible `Unassigned`
section unless it is a documented infrastructure device. It must remain
available for room assignment; lack of an area is never a reason to silently
drop a real device from the dashboard.

Infrastructure is classified at the HA registry-to-domain boundary, not by an
`Unassigned` view allow/deny list. Registry records with `entry_type=service`
are integrations or add-ons even when they expose an administrative switch and
must not become cards. Hue, Home Assistant and Zigbee2MQTT bridge records are
also infrastructure and never become cards, regardless of whether Apple Home
or HA reports them. Their lights, sensors, scenes and connection state remain
usable through the integration. A normal product with no area remains visible
for room assignment.

## Development launch and HomeKit entitlement

The runnable Catalyst application must always be built with its normal Apple
Development signature. `CODE_SIGNING_ALLOWED=NO` is valid for the XCTest
command only; launching that unsigned product removes the HomeKit entitlement
at runtime and produces the misleading empty-state message “Waiting for Apple
Home access”. It is not a HomeKit outage and must not be presented to the user
as one.

Before manually relaunching the app, build it without an overriding signing
flag and verify that the built product contains
`com.apple.developer.homekit = true`:

```bash
xcodebuild -project Homeframe/Homeframe.xcodeproj -scheme Homeframe \
  -configuration Debug -destination 'platform=macOS,variant=Mac Catalyst' build
codesign -d --entitlements :- \
  "$HOME/Library/Developer/Xcode/DerivedData/Homeframe-*/Build/Products/Debug-maccatalyst/Homeframe.app"
```

Apple Home state is read directly from the application's `HMHomeManager`.
There is no local socket or companion process whose status may override the
HomeKit authorization and inventory state published by `HomeStore`.

## Command and refresh contract

1. A failed Apple Home, Home Assistant, or Hue command must become a visible,
   dismissible dashboard error. Logging an error internally is not user
   feedback.
2. A room-wide power or brightness action is one logical command. It may issue
   several device writes, but it performs exactly one debounced inventory
   refresh after every write has settled. Never refresh once per lamp.
   That refresh may temporarily suspend mutations but must not change the
   visibility, identity or last confirmed telemetry of unrelated devices in
   the room, such as a curtain's open percentage.
3. A successful Apple Home or Philips Hue scene acknowledgement is not proof
   that every lamp's cached state has already changed. Run one settled Apple
   Home state refresh after the scene (currently 750 ms); this updates the
   dashboard's active cards without issuing a refresh per lamp or per scene
   action.
4. A confirmed scene-state refresh animates card emphasis, power toggles and
   room brightness locally with the shared dashboard state animation. Never
   attach an animation to the complete dashboard snapshot or grid: that makes
   layout and scrolling jump when several lamps change together.
5. `HomeStore` and `ControlState` are main-actor isolated. Socket and network
   work returns immutable values to that actor.
6. Apple Home room UUIDs and Home Assistant area IDs are the room identities.
   A room or area name is display text only; duplicate or renamed names must
   never group accessories or retarget a mutation.

## Root presentation and room identity contract

The dashboard may have two independent inventories, so absence of Apple Home
data is not by itself an empty or permission-denied state.

1. While Apple Home inventory is not ready and neither source has devices,
   show the loading state.
2. After Apple Home inventory is ready, show permission denied only when Home
   access is not authorised and Home Assistant has no visible devices.
3. Show the true empty state only after Apple Home is ready and authorised and
   both inventories are empty.
4. Any Apple Home home or visible Home Assistant device presents the dashboard,
   including an HA-only installation while Apple Home is still unavailable.

Room reconciliation preserves source identity across display-name changes.
Each Home Assistant area enters the model as `(area_id, name)`: `area_id` is
used for filtering, navigation, moves and the unified room ID, while `name` is
used only for display and cautious alias comparison. Two areas with the same
normalised name remain separate and must not be merged with an Apple Home room
by name alone. A unique equal name may reconcile the sources; otherwise the
implementation requires at least two distinct, uniquely matched physical
devices. Renaming an area must not recreate its room route or move its devices.

## Control authority and retry contract

A merged device has exactly one control authority for each command. Resolve it
in this order:

1. A reachable direct Apple Home accessory.
2. The linked Home Assistant entity, preserving its explicit availability.
3. A reachable Apple Home accessory exported by Home Assistant, but only when
   there is no linked Home Assistant entity.
4. No authority.

An unavailable HA entity is still the resolved authority and disables the
control. Its reachable HomeKit proxy must never be used to make a stale command
look available. No unavailable source receives a write.

Fan-out operations report a `BatchMutationResult` with total, succeeded and
failed target counts. Zero targets and partial success are never complete
success. Optimistic UI must reconcile or roll back after this result instead
of treating callback completion as confirmation.

Whole-room power and brightness retries are owned by `HomeStore` and keyed by
the stable `(home_id, display_room_id, command_kind)` tuple. The transaction
keeps the originally requested value and the exact failed Apple Home UUIDs and
Home Assistant entity IDs. Root dashboard and room detail therefore expose the
same retry. Before retrying, each failed-ID set is intersected with the room's
current controllable targets; a device that left the room must never be
actuated. A command may start only when its matching room/kind scope has no
active writer. This rule applies across all app windows: a second attempt is
rejected instead of replacing the first token after an external write may
already have started. An explicit cancellation invalidates the old token;
complete success, or an empty current intersection during a later explicit
retry, clears the transaction. Retry transactions are process-lifetime only
and are never replayed automatically after application termination.
The optimistic UI generation advances only after this gate returns a token. A
rejected overlapping gesture must leave the active command's generation and
rollback callback valid.

For multi-source rename and move, every concrete write has a stable retry key
containing operation, source identifier, target identifier and requested
replacement value. The store-owned retry ledger records only confirmed
successes and retains the desired name/destination across sheet recreation. A
retry sends only keys that have not succeeded; changing the requested name or
room creates a new key and therefore a new operation. Unknown Apple Home
outcomes are not recorded as success and must follow the refresh-before-retry
rule.

## Device-link contract

Apple Home and Home Assistant card grouping is stricter than room
reconciliation. A device link is valid only when it is a validated local
stable-ID override, a unique exact normalized device name in the same exact
room/area, or a unique complete manufacturer/model/room identity. Prefixes,
generic capabilities, and missing room information produce an unmatched or
ambiguous result. Ambiguous sources remain separate cards and are never rename,
move, or control targets for each other.

Name uniqueness is room-scoped: repeated labels in different rooms may each
match the unique same-name HA device in their own room. After a unique exact
name-and-room anchor is verified, Apple Home service fragments whose names
extend that anchor, such as `Door Sensor Tamper`, may join it only when
manufacturer, model and room also match one unique HA device. Multiple
identical accessories in one room remain separate and ambiguous; model identity
alone must never collapse them. When two providers report ambiguous multisets
with the same complete name, room, manufacturer and model, the dashboard shows
the larger provider count rather than adding the counts. The redundant HA
records are presentation shadows only: they do not add an HA badge and never
authorize control, rename, move or removal of an arbitrary Apple accessory.
Missing or differing identity fields must remain visible as separate cards.

Philips Hue remotes are a narrow provider-topology exception to the room
requirement. Home Assistant may leave a Hue remote without `area_id` while the
same physical accessory is assigned to an Apple Home room. Homeframe may join
that pair only when HomeKit proves the accessory is behind Philips Hue Bridge,
the HA device registry carries the stable `hue` identifier namespace, the
normalised name/manufacturer/device-family identity is complete and exactly
one-to-one across the scoped home, and the HA side has no area. Hue's documented
`RWL` HomeKit hardware codes and HA's `Hue dimmer switch` product label are one
provider-owned family; unrelated model labels are not. The merged card keeps
the Apple room. Missing provider evidence, a device-family mismatch, or
repeated identical remotes fails closed; display name alone never creates a
link.

Home Assistant Bridge may export several entities of one HA registry device as
separate Apple Home accessories whose names are unrelated, such as
`Curtain`/`Window` or `Humidity`/`Temperature`. These fragments join one card
without a name-prefix anchor only when every Apple record is explicitly marked
as a Home Assistant proxy, all share the same complete room/manufacturer/model
identity, and exactly one HA registry device has that identity. Two matching HA
devices, a direct Apple accessory, a different bridge, or any missing identity
field fails closed and keeps separate cards. This topology rule belongs in
`DeviceLinkReconciler`, never in a view-level name blacklist.

Stable-ID exceptions belong to the current user's local UserDefaults dictionary
`homeframe.appleHomeAssistantDeviceLinks`, never to Swift source, Git, README
examples or shared defaults. Keys must parse as Apple accessory UUIDs; values
must be non-empty HA device IDs of at most 128 ASCII letters, digits, `_` or
`-`. Invalid entries are ignored before reconciliation, missing devices remain
unmatched, and a clean installation behaves exactly as an empty dictionary.
Two keys that canonicalise to the same UUID are a conflict and remove that
complete link, even when their HA values happen to match; normalization must
never crash or choose a dictionary entry by iteration order.
Recover from a stale override by deleting that key and refreshing; do not
guess a replacement from a display name. HomePod provenance is inferred from
its Apple product identity because Catalyst may omit it from
`HMHome.accessories`; it must not depend on a household-specific registry ID.

With multiple Apple Homes, integration-home selection is fail-closed. A
persisted home UUID may be reused only while that home still exists; otherwise
Homeframe may select a home only when exactly one home contains structural
Home Assistant bridge evidence, or when exactly one Apple Home exists. If the
result remains ambiguous, Home Assistant stays in its separate pseudo-home.
Homeframe must never choose by array order or normalized room/device names.
There is currently no integration-home picker in the UI; adding one requires a
local persisted-ID flow with stale-selection recovery.

```sh
# Add a locally verified exceptional link (placeholder IDs only).
defaults write dev.pavlo.AppleHomeCompanion \
  homeframe.appleHomeAssistantDeviceLinks \
  -dict-add '<APPLE_ACCESSORY_UUID>' '<HA_DEVICE_ID>'

# Recover to automatic fail-closed matching.
defaults delete dev.pavlo.AppleHomeCompanion \
  homeframe.appleHomeAssistantDeviceLinks
```

## Scene-source and colour contract

The Scenes affordance and its shortcuts must be rendered only for rooms with
at least one lighting device sourced from Apple Home or Home Assistant. A
global scene list must never create a Scenes button in a sensor-only room.
Use a continuous rounded rectangle with a 12-point corner radius for the
Scenes button and shortcut buttons. Do not use capsules: scene controls are
actions in the card visual system, not metadata badges. Device cards and scene
buttons use fill only: no decorative outline or gradient stroke around their
rounded rectangle.
Use the shared `wand.and.stars` symbol for a saved scene, regardless of whether
it came from Hue or Apple Home. A lightbulb represents a physical device, not
an applied lighting composition.

`Save current lighting` is enabled only when at least one reachable Apple Home
light in that room reports power on. The same rule is enforced by `HomeStore`
when saving, so a stale or scripted UI action cannot create a scene from an
all-off room. Test both all-off and mixed power-state cases through
`SceneSavePresentation`.

The room scene context owns the exact stable IDs of the Apple light accessories
authorized by the card source rules. When a logical device has both a direct
Apple light and an HA-exported HomeKit proxy, only the direct accessory ID may
be captured; a proxy is a target only when it is the documented fallback for a
device without a direct Apple light or HA entity. `HomeStore` receives that
immutable ID set and the expected Apple room IDs, resolves every target again
before creation and again after `addActionSet`, and aborts if any requested ID
is missing, moved, unreachable, or no longer exposes a writable light power
state. It must never widen the request to every accessory in a room or silently
save only the surviving subset. An empty action set created before failed
revalidation is removed before failure is reported.

Scene creation has one `HomeStore`-owned in-flight gate keyed by Apple Home ID,
case/diacritic/width-insensitive whitespace-normalized scene name, and the
sorted target accessory IDs. The gate is acquired before `addActionSet` and is
released only after every `addAction` succeeds or failure cleanup completes.
Closing and reopening the scene view must not bypass it: duplicate actions and
scene dismissal remain disabled while the matching target set is pending, and
the UI visibly says that the scene is being saved. A cleanup failure keeps its
existing actionable manual-removal error and still ends the gate only after the
cleanup callback settles.

## Room navigation contract

The room name in the dashboard is an action: selecting it replaces the
dashboard with that room's full-screen grid. The dashboard keeps its compact
Scenes button and shortcuts; the room screen has no duplicate Scenes button.
Instead it renders every Philips Hue and Apple Home scene inline, above that
room's device grid, so scenes and devices remain visible and actionable in one
place. When a lit room has no saved scenes, this section is a compact empty
state with an explanation and a Save current lighting action; it must never be
an empty container or a divider followed by a detached button. The room screen puts an
icon-only, accessible Back button at the upper left; it returns to the
dashboard without changing HomeKit or Home Assistant
state. The route uses one directional spring transition: entry moves in from
the trailing edge and Back returns toward that edge. This is in-app navigation,
never a modal sheet.

Scene shortcut ranking is deliberately deferred. Running a scene records its
use immediately, but the visible dashboard, room screen, or scene library
keeps its existing shortcut order until that screen is dismissed. Only then
may the dashboard recalculate its most-used scene shortcuts. A button must
never move while it is being clicked or while the scene that contains it is
visible.

Scene sources are deliberately independent of Home Assistant:

1. Philips Hue scenes are discovered, read, and activated directly through the
   local Hue Bridge API. Their key lives only in the macOS Keychain. Do not
   route a Hue scene through Home Assistant merely because a matching HA entity
   happens to exist.
2. Apple Home scenes are read from `HMActionSet` and activated by HomeKit.
3. Each Philips Hue scene preserves the full palette saved in its Hue actions.
   Every palette colour must be used, in saved action order, as a smooth
   leading-to-trailing gradient on both shortcut and library buttons — never
   collapse a multi-colour scene to its first lamp colour. Apple Home scenes
   derive one palette entry per participating light from their saved
   hue/saturation or colour-temperature action and use the same treatment.
   For visual contrast, brighten every stop by 12% in dark theme and darken
   every stop by 12% in light theme; do not replace the palette with a generic
   accent colour or change its hue.
4. A scene with no colour action uses a deterministic name-derived fallback;
   never use a random or process-seeded colour, or it will change after a
   relaunch.

The first direct Hue connection is explicitly user-mediated: discover only
`_hue._tcp` on the local network, request an application key after the user
presses the physical bridge button, and store that key in Keychain. Pairing
records the bridge certificate's SHA-256 fingerprint. Every request containing
the Hue application key verifies that fingerprint on the same TLS connection
before sending it. A direct Hue API request must never be made to an arbitrary
host or use a broad TLS trust exception for a credentialed request.

The Catalyst app does Bonjour discovery, then passes only the discovered local
hostname and port to the existing user-owned local bridge process. That process
holds the Hue application key in Keychain and performs the direct Hue API
calls. This is a transport boundary, not a Home Assistant dependency: Hue
scene data and commands must never be routed through Home Assistant.

Hue scene placement uses stable source identity, not merely the visible room
name. Every direct-Hue scene record carries the Hue `group_id`, `group_type`,
and current `room_name`. The group ID is the durable reconciliation key; the
name is display metadata that may change. A renamed Hue room must not orphan
its scenes or require a language-specific room-name exception. Both Hue rooms
and Hue zones are resolved; for a zone, the wire-compatible `room_name` field
contains the zone display name.

The local transport returns a verified snapshot envelope:
`{"status":"verified","scenes":[...]}`. A verified snapshot with an empty
`scenes` array means the authenticated bridge genuinely has no scenes and must
replace any old cache. It is not a network failure. Authentication rejection,
pinned-certificate mismatch, permanent protocol errors, and transient
network/5xx failures are separate error categories. A transient error keeps
the last verified snapshot and may be retried at most three times. A permanent
or authentication error must be shown as actionable failure and must never be
reinterpreted as an empty scene library.

`verified` applies to the whole snapshot, never to a parsed subset. Every scene
must have a unique non-empty ID, a valid name and actions array, and a stable
`room` or `zone` reference that resolves against the same response cycle. A
malformed scene or unresolved group rejects the complete snapshot as a
permanent protocol error, preserving the last verified cache and group links.
Silently skipping a bad scene and publishing the remaining records is
forbidden because that partial result looks like authoritative deletion.

Pairing must not rely on manual timing. After one Homeframe connect action,
the local bridge retries a link-button-gated pairing request for 25 seconds;
the user may press the physical Hue Bridge button during that interval. Never
create several application keys concurrently or keep retrying after the window
ends.

Re-pairing is a copy-verify-switch transaction. The newly created application
key and certificate fingerprint are a candidate until pinned room, zone, and
scene reads succeed. Only then may Keychain replace the previous working
endpoint.
If verification or the Keychain write fails, retain the previous endpoint and
revoke the candidate key best-effort. After a verified Keychain commit, revoke
the superseded key best-effort. Cleanup failure is recoverable orphan garbage;
it must never roll back or hide the authoritative committed credential.

After a successful pairing, the settings UI shows a passive connected state,
not a "Reconnect" button. The key persists in Keychain and Hue uses stateless
local HTTPS requests by design; a permanent TCP socket is neither required nor
desirable. Re-pair only after an explicit credential reset or a real bridge
authentication failure.

## Physical-device identity and duplicate prevention

The dashboard projects provider records into physical devices before it
filters, sorts, or partitions anything by room. This ordering is mandatory:

1. Validate every raw provider identifier and reject duplicate input IDs.
2. Resolve Apple Home service fragments and a live or previously verified HA
   registry identity into one canonical physical-device group.
3. Namespace the resulting stable ID (`apple-home:` or `home-assistant:`); IDs
   from two providers must never share an untagged dictionary key.
4. Choose exactly one room for the complete group. A live linked HA area owns
   an HA-proxy-only group; a direct Apple accessory owns its Apple room;
   otherwise one deterministic Apple-room fallback is selected for the entire
   group. Never filter fragments by room before this step.
5. Derive dashboard sections, room detail, Unassigned, source badges, controls,
   details, selection reconciliation, and unmatched-HA suppression from that
   same canonical projection. No screen may rebuild identity independently.

An HA-proxy accessory may outlive a room move and therefore carry an obsolete
Apple Home room. Room equality must not block identity forever. An exact
manufacturer/model match may ignore room only when there is exactly one proxy
accessory and exactly one HA registry device with that hardware identity in the
entire scoped home. Direct Apple accessories and any repeated hardware fail
closed. Once this link is verified, the stable HA `area_id` owns placement;
the stale Apple room remains fallback data only.

The concrete projection boundary is
`HomeStore.dashboardPhysicalGroups(in:)`. Every screen uses that projection.
A test must not reimplement grouping in a second path: that can pass while the
running view is still wrong.

Both the live provider-link map and the persisted physical-presentation map
are observable state. Reconciliation may complete after HomeKit publishes its
first snapshot; changing either map must invalidate SwiftUI immediately rather
than waiting for an unrelated device event or relaunch.

All writers use `replaceLiveHomeAssistantPresentationLinks(_:)` and
`replacePersistedPhysicalPresentationGroups(_:)`. These guarded observable
mutation boundaries are part of the contract: no refresh, reconnect,
configuration change, migration, or test may assign the backing maps through
an independent path. An identical reconciliation produces no publication;
an actual topology change publishes synchronously before the next projection.

One physical device is therefore exactly one card. A card may contain several
provider services and source badges, but a canonical group may never contain
evidence for two conflicting live HA registry IDs. Ambiguous evidence fails
closed into separate, non-cross-controlling groups; display names are never
enough to authorize a mutation.

Persisted Apple↔HA topology has two records with different authority. The
verified provider-link record is atomically scoped by both HA configuration
generation and Apple Home ID; a different server, credential generation, or
Apple Home receives no provider authority from it. The physical-presentation
record is scoped only by Apple Home ID and may keep known HA-proxy service
fragments together while HA is offline, but it cannot create a live badge,
control authority, availability, sensor value, or provider mutation route.
Legacy unscoped topology is copied and read back into the presentation record
before it can be retired from provider matching. Replacing one verified HA
registry ID migrates all persisted sibling fragments together; conflicting
replacements update only their individually verified fragments.

When topology changes while a details sheet is open, re-resolve its stable
Apple and HA members against the canonical projection. Keep it only for one
unambiguous physical-device match. Two absent optional provider IDs are never a
match, and ambiguity closes the sheet instead of mutating a wrong card.

Every identity-related change must cover at least these regressions:

- one physical device whose service fragments claim different Apple rooms;
- live HA, HA unavailable, initial HA load, event reconnect, and app relaunch;
- an unavailable HA configuration generation with a valid Apple-Home-scoped
  presentation record;
- stale persisted topology after HA generation or Apple Home changes;
- provider ID collision and duplicate raw Apple IDs;
- one fragment receiving a replacement HA registry ID;
- an open details selection while the group merges, splits, or disappears;
- duplicate sensor/service names in one room and identical physical devices
  whose correct cardinality is greater than one.

## Adaptive iPhone and iPad presentation

Homeframe uses the same provider and physical-device projection on iPhone,
iPad and Mac Catalyst. Platform presentation may change, but no iOS view may
rebuild, filter or reconcile integration data independently.

- Compact presentation is derived from the proposed container width and
  horizontal size class through `AdaptivePresentation`. It never reads
  `UIScreen.main.bounds` and never admits more than one dashboard column.
- iPhone uses `NavigationStack`, the system back chevron and native sheets.
  A room or modal has exactly one visible title and one explicit close action;
  Catalyst-only floating title/settings offsets must never affect iOS.
- Fixed desktop modal widths are caps, not requirements. Compact content fits
  inside safe horizontal margins, scrolls vertically and remains usable in
  landscape and with the software keyboard visible.
- A Settings-to-setup transition waits for Settings to finish dismissing
  before presenting setup. Two sheets must never compete for presentation.
- Compact interactive controls provide at least a 44 by 44 point hit target.
  Long names, Dynamic Type and accessibility labels must not clip or create a
  second business-logic path.
- iPhone supports portrait and both landscape orientations. iPad additionally
  supports portrait upside down. A desktop minimum window height must never be
  applied to iOS.

Adaptive policy changes require the standalone
`AdaptivePresentationTests.swift` suite. At minimum it covers 320, 375, 390
and 430 point compact widths, a forced compact size class in a wide container,
multi-column regular boundaries, modal clamping and zero Catalyst offsets on
iOS.

## Mandatory visual QA

Before merging a dashboard, card, badge, grid, or control change:

1. Build both Debug and Release Mac Catalyst targets.
2. Open the app and inspect the dashboard at narrow, medium, and wide window
   widths (at least 760 pt, 1024 pt, and 1440 pt).
3. Inspect a stress room containing a long device name, all three source badges,
   an offline label, and a vertical toggle. Confirm that neither the content nor
   the control crosses a card boundary, and that the third badge moves intact to
   a second line instead of shrinking.
4. Verify that every card in the same grid row has the same width and height.
5. For any visible UI change, quit the running debug app, build it, relaunch
   the built `.app`, and inspect the relaunch — a successful build alone is not
   evidence that the user can see the change.
6. Before pushing, fold iterative visual calibration into one logical commit.
   Commit history should describe the completed behaviour and its validation,
   not individual 2–3 pt experiments.
7. Check the room header separately: its light controls are at most one card
   wide and never alter the grid geometry below it.
8. Capture a screenshot for a non-trivial layout change and review it before
   handing the build over.
9. Confirm the settings control is visibly in the upper-right window corner at
   both the restored narrow size and a normal desktop size.
10. Never activate or steal focus from the user's running Homeframe window
   during automated verification. Relaunch only with the user's permission;
   background inspection uses a non-activating launch.
11. Run all pure dashboard-logic test suites:

   ```sh
   swiftc Homeframe/Sources/RoomReconciler.swift Homeframe/Tests/RoomReconcilerTests.swift -o /tmp/room-reconciler-tests && /tmp/room-reconciler-tests
   swiftc Homeframe/Sources/DeviceCardPresentation.swift Homeframe/Tests/DeviceCardPresentationTests.swift -o /tmp/device-card-presentation-tests && /tmp/device-card-presentation-tests
   swiftc Homeframe/Sources/DeviceLinkReconciler.swift Homeframe/Tests/DeviceLinkReconcilerTests.swift -o /tmp/device-link-tests && /tmp/device-link-tests
   swiftc Homeframe/Sources/HomeframeLogic.swift Homeframe/Tests/HomeframeLogicTests.swift -o /tmp/homeframe-logic-tests && /tmp/homeframe-logic-tests
   swiftc Homeframe/Sources/AdaptivePresentation.swift Homeframe/Tests/AdaptivePresentationTests.swift -o /tmp/adaptive-presentation-tests && /tmp/adaptive-presentation-tests
   xcodebuild -project Homeframe/Homeframe.xcodeproj -scheme Homeframe -destination 'platform=macOS,variant=Mac Catalyst' test CODE_SIGNING_ALLOWED=NO
   xcodebuild -project Homeframe/Homeframe.xcodeproj -scheme Homeframe -destination 'platform=iOS Simulator,name=iPhone 16' test CODE_SIGNING_ALLOWED=NO
   ```

The XCTest target covers the native Swift integrations and snapshot
validation. The five
small `@main` suites above are intentionally standalone because they exercise
pure dashboard rules without booting HomeKit. They are release-gate commands,
not optional examples.

The standalone compilation itself is part of the gate: policy files must
accept provider-neutral inputs and must not import or reference a concrete
HomeKit, Hue, socket, or HTTP transport state declared in another source file.
An Xcode build that happens to compile the whole app does not compensate for a
broken pure-policy target.

If an invariant conflicts with a new feature, redesign the component first;
do not relax the invariant locally.

## Apple Home alert setup state

Settings exposes one HomeKit alert setup operation only while a verified Home
Assistant generation is active. Its UI states are explicit: idle,
configuring, verified with counts, and failed with a recoverable error. A late
result from a replaced Home Assistant configuration is discarded and cannot
update the current Settings view.

Success means that Homeframe verified the exact HomeKit Bridge entity
allowlist and observed the single bridge entry return to `loaded`. It does not
mean that an iPhone notification preference was changed. The Settings copy
must always retain the separate manual iPhone step and must never claim that
remote alerts are enabled until the user has configured and tested them.

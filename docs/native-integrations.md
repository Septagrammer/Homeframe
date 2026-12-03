# Native integration lifecycle

Homeframe owns its Apple Home, Home Assistant and Philips Hue connections
inside the app process. No companion daemon, Python service or local IPC
bridge is part of the product lifecycle.

## Home Assistant source of truth

Entity identity, registry relationships and actuator values are validated
strictly. Optional descriptive state metadata such as `device_class` and
`unit_of_measurement` is best-effort: an integration that returns an unexpected
type loses only that label or unit instead of making the entire dashboard
unavailable. This is an availability invariant. Malformed optional control
metadata is omitted from that one control, so the corresponding slider or mode
picker cannot authorize a mutation, while power and every unrelated device
remain available.

Optional device-registry `identifiers` are parsed only into validated provider
namespaces. The `hue` namespace may participate in the documented roomless Hue
remote reconciliation rule; malformed tuples are ignored and never reject the
dashboard or create cross-provider mutation authority.

### Connection diagnostics

#### Development installation invariant

HomeKit requires the installed app to retain a valid provisioning profile.
Development profiles are time-limited and macOS rejects the executable before
Homeframe can present recovery UI after that profile expires. The release
installer therefore decodes and validates the staged profile before stopping
or replacing the running app, and refuses any profile with less than 24 hours
remaining. A successful source build alone is not delivery: renew the signing
profile, produce a signed Release build, run the installer, and verify the
installed process. The installer cannot renew an Apple development profile;
that remains an Xcode signing operation and may require the developer account.

Only `/Applications/Homeframe.app` may remain registered with LaunchServices
under Homeframe's bundle identifier. Xcode registers products from DerivedData
and temporary test directories; leaving those registrations behind can make
macOS associate Local Network privacy with the wrong executable. All verified
local deliveries therefore use `scripts/install-homeframe.sh`, which stages and
verifies the replacement, unregisters duplicate build/test/backup copies,
registers the installed app, launches it without activating it, and retains a
rollback copy until the new process is confirmed running. A successful source
build alone is not a delivered fix.

Homeframe keeps authentication, transient transport and permanent protocol
failures distinct. HTTP `401`/`403` means that the long-lived token was
rejected; retryable HTTP statuses and URL-session failures preserve the last
verified configuration and report a temporary local-network failure; any
other unexpected status is a protocol error. A generic "state request was
rejected" message is forbidden because it hides the recovery action.

The Mac Catalyst target declares outbound-network access and both local
Bonjour service types (`_home-assistant._tcp` and `_hue._tcp`). A build that
can use HomeKit but lacks either local-network declaration is not considered a
valid integration build.

When at least one local integration is configured, Homeframe starts its own
Bonjour authorization browser during application startup. That browser is the
macOS local-network consent trigger; the app never relies on a developer tool,
terminal process or companion bridge to produce the prompt. After the user
allows access and the browser becomes ready, Homeframe resumes a suspended HA
stream and refreshes configured Hue data automatically. Automated tests never
start the browser.

Request paths preserve meaningful trailing slashes. In particular the
authenticated API probe is `/api/`; normalizing it to `/api` produces a real
Home Assistant `404` and must never be misdiagnosed as an offline server.

URLSession and WebSocket errors retain their underlying transport category,
but an ambiguous `notConnectedToInternet` code is never permission evidence:
it can occur for one transient request while other local sockets remain
healthy. Only Bonjour's explicit DNS policy-denied (or POSIX access-denied)
state may produce the Local Network permission recovery. A confirmed macOS
local-network denial must name the Homeframe permission in System Settings; it
must not be flattened to "server unavailable" or "WebSocket interrupted". It
offers Open System Settings and suspends automatic dashboard and event-stream
retries. After changing the permission, the user explicitly retries, which
resumes the single event stream. Permission recovery never deletes the last
verified Keychain configuration or cached dashboard.
Once a permission or configuration failure is visible, unrelated HomeKit and
UI refresh callbacks cannot start another HA request. Only the matching user
recovery action clears that suspension.

- One application-owned Keychain record contains URL, token and an opaque
  generation. UserDefaults may contain presentation preferences but never a
  token.
- One native WebSocket session subscribes to state, area, device and entity
  registry events. Cards do not create sockets or poll independently. The
  event receive has no application deadline: absence of events is never
  interpreted as a disconnect. URLSession reports real transport failure, and
  reconfiguration explicitly cancels the pending receive. Do not add protocol
  or application pings on this Catalyst socket while a receive is pending;
  both variants have been observed to cancel the healthy event connection.
- Every WebSocket command ID comes from one locked, process-wide monotonic
  allocator. Subscription setup, registry reads and management commands must
  never restart their own sequence at `1`; Home Assistant rejects repeated IDs
  with `id_reuse`, which is a client correctness failure rather than a network
  outage.
- A published dashboard belongs to one connected stream ID and one credential
  generation. A disconnect or reconfiguration rotates the stream ID and makes
  an in-flight old snapshot or mutation stale.
- Cached cards survive a network failure but remain read-only until a complete
  registry/state snapshot and the event stream are both current.
- Presentation freshness and mutation freshness are separate state-machine
  outputs. An ordinary connected HA event immediately makes cached controls
  read-only until the matching REST refresh completes, but it must not mark
  sensors or detectors offline or remove confirmed secondary telemetry such as
  a cover position. Provider-proxy presentation is resolved from presentation
  freshness, while the same control's write permission uses mutation freshness.
  Only a stale/disconnected or restarted stream, a rejected snapshot, or a
  failed refresh invalidates presentation health.
- A service HTTP success is only acceptance. Homeframe reads the exact entity
  until the requested power/brightness state is confirmed or reports an
  unknown outcome.
- Fan controls preserve `percentage`, `percentage_step`, `preset_mode` and the
  provider's `preset_modes`. `fan.set_percentage` and
  `fan.set_preset_mode` are sent only for a fresh, unambiguous fan entity and
  are confirmed by reading that same entity back; the UI never invents a mode.
- Air quality and PM2.5 are live card telemetry only while their linked HA
  snapshot is fresh. Filter lifetime remains a diagnostic detail. Cached HA
  values may stay visible in diagnostics but never masquerade as a current card
  reading after the connection becomes stale.
- Apple Home updates arrive through HomeKit delegates and rebuild from
  `HMHomeManager`; no local socket or CLI inventory bridge participates in the
  application lifecycle.

## Automated-test isolation

- The hosted XCTest process sets `HOMEFRAME_AUTOMATED_TESTS=1`. Homeframe
  resolves that mode before reading integration Keychain records, mutating
  onboarding defaults, creating `HMHomeManager`, or starting HA/Hue clients.
- `IntegrationStartupPolicy` is the shared startup boundary. Automated tests
  always resolve to Apple Home off and external integrations off, even if a
  caller accidentally requests them. A direct live-transport integration test
  remains separately opt-in and does not start the application graph.

## HomeKit Bridge export contract

The Home Assistant HomeKit Bridge is an integration boundary, not a second
device registry. Its include filter must list canonical control or primary
sensor entities explicitly. Selecting a complete domain is forbidden because
new diagnostic channels then become Apple Home accessories without review.

- export the canonical Shelly switch, never its physical `Input 0` channel;
- export primary contact, gas, smoke, CO and leak entities, never tamper,
  battery, charging, running or device-temperature diagnostics;
- export the canonical template purifier, never the raw vendor fan alongside
  it; linked air-quality data is not a second standalone accessory;
- export one temperature and one humidity measurement for a combined climate
  sensor, then let Homeframe group those services by stable device identity.

Only the signed Homeframe process may inspect or update this filter. Settings
and the explicit `--configure-apple-home-alerts` support launch both call the
same domain operation and use the app-owned Keychain generation. No helper,
daemon, shell process, URL argument or log receives the Home Assistant token.
Replacing the filter is copy-verify-rollback: capture the current selection,
commit one exact entity list, reopen the options form to verify it, and restore
the captured selection if verification fails. A reload is successful only
when the single HomeKit config entry returns to `loaded`.

The options form initially receives the domains represented by the selected
entities because that scopes its entity picker. Home Assistant persists a
whole domain only when no entity from it was explicitly selected. Therefore
post-commit verification reopens the form and requires both: the exact entity
allowlist, and no domain beyond the domains represented by that list. An extra
domain would silently reintroduce every diagnostic entity in it and forces a
rollback. Config-entry values cannot be used for this check because Home
Assistant deliberately redacts them from its API.

The operation does not create a new bridge, replace a YAML-controlled bridge,
or choose between multiple bridge entries. Those states fail closed and leave
Home Assistant unchanged. It also cannot enable notifications on an iPhone:
after the sensors appear in Apple Home, the user must enable Activity
Notifications for each accessory on each phone. Remote delivery additionally
requires an active Apple Home hub. This per-phone Apple setting is not exposed
by the public HomeKit API and must never be represented as completed by
Homeframe.

## Configuration transaction

Settings uses copy-verify-switch:

1. validate the candidate URL and token without changing current state;
2. authenticate both a REST request and a WebSocket session;
3. atomically write the candidate as a new Keychain generation;
4. read the record back and compare it with the candidate;
5. cancel the old socket, rotate stream identity and refresh the dashboard.

Any failure before step 5 preserves the previous record, live session and
last confirmed dashboard. Errors never contain or log the token. Leaving the
token field empty is allowed only when Homeframe already owns a valid token.

The runtime credential boundary is an exhaustive enum containing only the
Homeframe-owned Home Assistant and Hue records. There is no generic Keychain
lookup API and no automatic legacy import. A normal launch, diagnostic read,
reconnect, empty-token save or Hue refresh therefore cannot query credentials
owned by another tool or trigger an authorization dialog for them.

The current Home Assistant account is `home-assistant-v2` in Homeframe's
declared application Keychain access group. The pre-entitlement v1 account is
never queried: macOS may require user interaction for its old ACL, which would
turn a background reconnect or test run into a password prompt. Migration to
v2 is copy-verify-switch with user-supplied connection data; the old record is
not deleted before v2 has been read back successfully.

New integration records use `AfterFirstUnlockThisDeviceOnly`. They remain on
this Mac, are available to the signed app after login unlock, and support
background reconnect without an authorization dialog. Do not regress to the
implicit accessibility class: Catalyst can return `errSecInteractionNotAllowed`
for a background write even when the application access group is correct.

### Mac-to-iPhone credential transfer

Runtime Home Assistant and Philips Hue records remain
`AfterFirstUnlockThisDeviceOnly`; normal Keychain sync never moves or replaces
them. An explicit **Prepare transfer** action creates a separate, versioned
transfer envelope in the user's end-to-end encrypted iCloud Keychain. It
contains only the two application-owned typed records, expires after one hour,
is size-bounded, and requires the same Apple Account with iCloud Passwords &
Keychain enabled on both devices. Apple Home authorization is a per-device
system permission and is never transferable.

Import treats each provider as an independent copy-verify-switch transaction.
Home Assistant must pass REST and WebSocket authentication; Hue must validate
its pinned certificate and return a complete scene snapshot. Only then is a
new device-local runtime record committed and the live store refreshed. A
failed provider keeps the iPhone's previous record, the UI reports a partial
result, and the transfer remains available for retry. The transfer is deleted
only after every included provider commits. If cleanup itself fails, the
verified connections still become authoritative, but the UI explicitly warns
that the temporary expiring envelope remains. No transfer payload, token, or
application key may enter defaults, logs, screenshots, fixtures, or source.

Deleting a former helper or its Keychain item is allowed only after a
copy-verify-switch migration has proved that the Homeframe-owned record exists
and authenticates. In-memory connection state is not migration evidence: the
installed app must be terminated, the replacement PID verified, and the new
process must restore the record and publish a fresh dashboard. Otherwise the
old credential remains recoverable and Settings must request an explicit
reconnect.

## Philips Hue

Hue discovery, physical-button pairing, scene reads and scene activation are
native HTTPS operations. The application key and certificate fingerprint are
stored in Homeframe's Keychain namespace. A replacement pairing is verified by
reading a complete scene snapshot before it replaces the working endpoint.
Every credentialed request checks the pinned bridge certificate first.

Subsequent launches reuse the application-owned record and never require a
reconnect merely because Homeframe restarted.

## Recovery and testing

- Transient network reconnect uses bounded exponential backoff and can be
  interrupted immediately by a newly committed configuration. Permission,
  authentication and permanent protocol failures never enter that loop.
- Malformed, duplicate or cross-reference-invalid registry/state input rejects
  the complete snapshot. It cannot look like a mass deletion.
- Integration tests are opt-in with `HOMEFRAME_INTEGRATION_TESTS=1`; ordinary
  test runs never contact the real home or require a token.
- Installing a new build and relaunching Homeframe are separate release steps.
  This project's owner has permanently authorized background replacement after
  a verified fix: use `scripts/install-homeframe.sh` immediately, without
  activating the app or taking focus. Opening Homeframe, System Settings, or
  any other window in the foreground still requires an explicit request.

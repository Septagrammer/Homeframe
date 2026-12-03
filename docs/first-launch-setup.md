# First-launch integration setup

Homeframe owns one versioned setup flow for Apple Home, Home Assistant and
Philips Hue. The same `IntegrationSetupView` is presented on a fresh install
and can be opened again from Settings. Provider-specific connection logic
remains in `HomeStore`; the view never writes credentials or invents a
successful state.

## Launch policy

- `homeframe.onboarding.installationMarker` is written before setup appears.
  If the process quits halfway, the next launch resumes the persisted step.
- `homeframe.onboarding.completedVersion` advances only when the user presses
  the final Open Homeframe button. Reaching a provider screen or receiving one
  successful callback is not completion.
- An install that predates onboarding is migrated without blocking its
  dashboard when existing Homeframe preferences or application-owned Home
  Assistant/Hue Keychain records provide durable evidence.
- A fresh or interrupted setup does not start Home Assistant or Philips Hue in
  the background before the user attempts that provider. Untouched steps must
  remain neutral; they must never inherit a synthetic connection failure from
  an unconfigured startup request.
- `homeframe.appleHomePreference` records whether Apple Home was enabled or
  explicitly skipped. Skipping it produces a usable empty dashboard and does
  not trigger the system permission prompt.

## Provider commit boundaries

The welcome screen also exposes the explicit cross-device credential transfer.
On Mac it prepares a one-hour iCloud Keychain envelope; on iPhone it imports
the available envelope. Home Assistant and Hue are verified live before their
device-local records change. Partial success is visible and retryable. Apple
Home remains a separate per-device authorization step.

### Apple Home

`HMHomeManager` is created lazily only after Connect Apple Home. The system
authorization callback is the source of truth. A denied permission remains a
visible failure with a route to System Settings; it is never shown as
connected.

### Home Assistant

The candidate local URL and long-lived token are validated through both REST
and WebSocket before the Keychain record changes. Failed validation preserves
the previous configuration and cache. A stored endpoint is reported as saved,
not verified, until a live request succeeds.

### Philips Hue

Pairing requires local discovery and the physical bridge button. The candidate
application key and certificate fingerprint are verified with a complete scene
read before Keychain commit. A stored but currently unreachable bridge is
reported as saved, not as a newly verified connection.

## Recovery and concurrency

- Provider operations live in the app-level `HomeStore`, so dismissing or
  navigating the setup UI cannot redirect a callback to another provider.
- Home Assistant rejects concurrent reconfiguration attempts. Hue pairing and
  refresh use generation tokens, making late results harmless.
- “Not now” does not disconnect a configured provider, delete credentials or
  clear cached devices. Setup can always be reopened from Settings.
- Settings continuously derives each provider status from the live store:
  verified, connecting, saved-but-unavailable, permission denied, or available
  to connect. A stored credential alone must never render as connected. Each
  provider card opens the shared setup flow directly at that provider.
- The final setup summary uses the same domain status policy as Settings.
  Permission denial and a failed fresh connection are failures, never
  “skipped”; a configured but unverified provider is “saved”; only an
  integration for which no connection was attempted is “skipped”. Transport
  enums are first projected into provider-neutral phases so this policy stays
  independently compilable and exhaustively testable.
- Secrets are stored only in Keychain and must never be copied to
  `UserDefaults`, logs, source files, screenshots or repository fixtures.

## Release checks

Automated tests cover fresh, interrupted, completed and legacy launch
decisions, plus the dashboard state after Apple Home is skipped. Manual release
QA must additionally cover system permission granted/denied, malformed and
offline Home Assistant endpoints, wrong tokens, Hue discovery without a button
press, no premature provider errors, a missing/expired/partially successful
credential transfer, quitting on every step, light/dark themes, narrow windows
and reopening the flow from Settings.

# Homeframe engineering contract

These project rules are release criteria for every agent working in this
repository. Read the linked contracts before changing integration, identity,
reconciliation, availability, permissions, or dashboard UI behavior.

- `docs/native-integrations.md` owns provider, credential, connection, parser,
  retry, and installation invariants.
- `docs/homeframe-ui-contract.md` owns device projection, availability,
  deduplication, card geometry, and interaction invariants.
- `SECURITY.md` owns the credential boundary and pre-commit checks.

## Delivery means installed and verified

A passing source build is not a delivered Homeframe fix. After relevant tests
and a signed Release build pass, use `scripts/install-homeframe.sh` to replace
`/Applications/Homeframe.app` atomically. The script must preserve a verified
rollback copy until the replacement process is running, unregister every other
LaunchServices entry for Homeframe's bundle identifier, and launch with
`open -g` so the user's focus is never taken.

The owner has authorized this background install/restart after every verified
Homeframe fix. That authorization does not permit opening the app, System
Settings, or another window in the foreground. Do not report a fix as ready
until the installed PID, code signature, single LaunchServices registration,
and relevant live logs have been checked.

## Local-network and credential boundaries

- Homeframe itself triggers Local Network authorization through its declared
  Bonjour services. Never reintroduce a helper, daemon, terminal diagnostic, or
  IPC bridge to obtain permission or provide integration data.
- macOS Local Network Privacy is not a TCC permission that can be repaired with
  `tccutil`. A denied permission is an explicit suspended state requiring the
  user to change the Homeframe toggle; retries must not spam dialogs or steal
  focus.
- Only the signed app may read Homeframe's typed Keychain records. Never make a
  diagnostic executable share the app's credential record and never log or
  commit tokens.
- Keep only `/Applications/Homeframe.app` registered for the production bundle
  identifier. DerivedData, test, temporary, backup, and Trash copies can cause
  macOS to associate Local Network permission with the wrong executable.

## External data and device projection

- Validate identity, registry relationships, mutation targets, and provider
  authority strictly. Optional metadata is fail-soft per field or per control:
  one malformed attribute may disable that control but must never hide the
  dashboard or unrelated devices.
- One physical device produces one canonical card. Match and group only from
  stable provider identifiers and verified topology; display names are never
  identity. Provider badges, room ownership, availability, controls, and
  diagnostics are merged independently and must not grant one another
  authority.
- Provider loss, stale callbacks, malformed optional attributes, split HomeKit
  services, duplicate provider records, and empty/reconnecting inventories are
  mandatory regression cases. A known Home Assistant proxy without fresh HA
  health fails closed; an independent live provider may keep a merged device
  online.
- UI success must follow the confirmed provider state. Keep cached data visible
  only when the contract permits it, read-only while stale, and never turn a
  failed refresh into apparent mass deletion or duplication.

For every regression, add a test for the original failure and its valid
counterpart. Review staged changes for secrets, stale UI, duplicate cards,
wrong-room projection, over-broad identity matches, retry loops, and focus
stealing before committing.

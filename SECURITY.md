# Security policy

This is a private personal project. Credentials and Home Assistant state must stay local.

## Never commit

- Home Assistant long-lived access tokens or API keys;
- account passwords and authentication exports;
- `secrets.yaml`, `configuration.yaml`, certificates, private keys, or Keychain exports;
- local sockets, logs, Xcode user data, and build artefacts.

Homeframe stores its Home Assistant configuration in its own Catalyst Keychain
namespace (`dev.pavlo.homeframe.integrations`, account
`home-assistant-v2`) and its Hue endpoint in the application-owned
`homeframe-hue-bridge` service. Both use `AfterFirstUnlockThisDeviceOnly`:
credentials remain local to this Mac and background reconnects do not request
interactive Keychain access. The runtime credential allowlist contains only
those two typed records; callers cannot construct an arbitrary Keychain
service/account pair. Homeframe never writes tokens to UserDefaults, logs,
command arguments, generated projects or repository files.

The only synchronizable credential item is the explicit, short-lived
Mac-to-iPhone transfer envelope under Homeframe's dedicated transfer service.
It is created only after the user presses **Prepare transfer**, is restricted
to the typed Home Assistant and Hue records, expires after one hour, and is
deleted after both providers verify and commit on iPhone. Runtime credentials
on each device remain `ThisDeviceOnly`. Apple Home permission and HomeKit data
are never placed in this envelope. A partial import or cleanup failure is
reported and retains the recoverable envelope until retry or expiry.

Before a commit, review the staged patch with:

```sh
git diff --cached
```

If a credential is ever committed, revoke it immediately in its source service,
then remove it from the repository history before sharing the repository.

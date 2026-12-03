#!/bin/bash

# Shared preflight validation for a Homeframe installation. Keep these checks
# free of application state so the installer can reject an unusable build
# before it stops or replaces the currently installed app.

homeframe_require_profile_lifetime() {
  local expiration_epoch="$1"
  local current_epoch="$2"
  local minimum_lifetime_seconds="$3"

  if [[ ! "$expiration_epoch" =~ ^[0-9]+$ || ! "$current_epoch" =~ ^[0-9]+$ || ! "$minimum_lifetime_seconds" =~ ^[0-9]+$ ]]; then
    echo "Invalid provisioning-profile lifetime input." >&2
    return 1
  fi

  local remaining_seconds=$((expiration_epoch - current_epoch))
  if (( remaining_seconds < minimum_lifetime_seconds )); then
    printf 'Homeframe provisioning profile is expired or expires too soon (%s seconds remaining; %s required).\n' \
      "$remaining_seconds" "$minimum_lifetime_seconds" >&2
    return 1
  fi
}

homeframe_validate_embedded_profile() {
  local app_path="$1"
  local minimum_lifetime_seconds="$2"
  local current_epoch="$3"
  local profile_path="$app_path/Contents/embedded.provisionprofile"
  local decoded_profile

  if [[ ! -f "$profile_path" ]]; then
    echo "Homeframe build has no embedded provisioning profile: $profile_path" >&2
    return 1
  fi

  decoded_profile="$(mktemp -t homeframe-profile.XXXXXX)"
  if ! openssl smime -inform der -verify -noverify -in "$profile_path" -out "$decoded_profile" 2>/dev/null; then
    rm -f "$decoded_profile"
    echo "Homeframe provisioning profile could not be decoded." >&2
    return 1
  fi

  local expiration_iso
  expiration_iso="$(plutil -extract ExpirationDate raw -o - "$decoded_profile" 2>/dev/null || true)"
  rm -f "$decoded_profile"
  if [[ -z "$expiration_iso" ]]; then
    echo "Homeframe provisioning profile has no expiration date." >&2
    return 1
  fi

  local expiration_epoch
  expiration_epoch="$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$expiration_iso" '+%s' 2>/dev/null || true)"
  if [[ -z "$expiration_epoch" ]]; then
    echo "Homeframe provisioning profile has an invalid expiration date: $expiration_iso" >&2
    return 1
  fi

  homeframe_require_profile_lifetime "$expiration_epoch" "$current_epoch" "$minimum_lifetime_seconds"
}

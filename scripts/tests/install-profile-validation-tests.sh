#!/bin/bash

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$script_dir/../lib/homeframe-install-validation.sh"

assert_rejected() {
  local expiration_epoch="$1"
  local current_epoch="$2"
  local minimum_lifetime_seconds="$3"

  if homeframe_require_profile_lifetime "$expiration_epoch" "$current_epoch" "$minimum_lifetime_seconds" 2>/dev/null; then
    echo "Expected provisioning profile to be rejected." >&2
    exit 1
  fi
}

assert_accepted() {
  local expiration_epoch="$1"
  local current_epoch="$2"
  local minimum_lifetime_seconds="$3"

  homeframe_require_profile_lifetime "$expiration_epoch" "$current_epoch" "$minimum_lifetime_seconds"
}

# Regression: the previously installed app remained on disk after its
# seven-day development profile expired, but macOS refused to launch it.
assert_rejected 100 101 1

# A profile that is technically valid but will expire during the next day is
# also not safe to install as the production copy.
assert_rejected 200 100 101

# Counterpart: a freshly signed build with more than the safety window remains
# eligible for atomic installation.
assert_accepted 100000 100 86400

# Malformed profile metadata fails closed.
assert_rejected invalid 100 1

echo "install profile validation tests passed"

#!/bin/bash

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$script_dir/lib/homeframe-install-validation.sh"

source_app="${1:-/private/tmp/homeframe-final.noindex/Build/Products/Release-maccatalyst/Homeframe.app}"
installed_app="/Applications/Homeframe.app"
stage_root="/Applications/.homeframe-install.current"
stage_app="$stage_root/Homeframe.app"
# Keep the rollback bundle outside the `.app` namespace. LaunchServices may
# automatically register a moved `.app` even after an explicit unregister,
# which makes Local Network/HomeKit permissions bind to the wrong copy.
backup_app="/Applications/.Homeframe.install-backup.rollback"
bundle_id="dev.pavlo.AppleHomeCompanion"
lsregister="/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister"

if [[ ! -d "$source_app" ]]; then
  echo "Homeframe build not found: $source_app" >&2
  exit 1
fi

# HomeKit requires a provisioned build. A development app can remain on disk
# after its short-lived profile expires, at which point macOS refuses to start
# it before Homeframe can show an error. Reject an expired or near-expiry build
# before touching the working installation.
homeframe_validate_embedded_profile "$source_app" 86400 "$(date -u '+%s')"

cleanup_exact_path() {
  local path="$1"
  if [[ -e "$path" ]]; then
    find "$path" -depth -delete
  fi
}

registered_homeframe_paths() {
  "$lsregister" -dump | awk -v bundle_id="$bundle_id" '
    /^path:/ {
      path = $0
      sub(/^path:[[:space:]]+/, "", path)
      sub(/[[:space:]]+\(0x[0-9a-f]+\)$/, "", path)
    }
    /^identifier:/ {
      identifier = $0
      sub(/^identifier:[[:space:]]+/, "", identifier)
      if (identifier == bundle_id) print path
    }
  '
}

unregister_other_homeframe_paths() {
  while IFS= read -r registered_app; do
    if [[ -n "$registered_app" && "$registered_app" != "$installed_app" ]]; then
      "$lsregister" -u "$registered_app" >/dev/null 2>&1 || true
    fi
  done < <(registered_homeframe_paths)
}

verify_single_registration() {
  local registration_count=0
  local unexpected_registration=false
  while IFS= read -r registered_app; do
    [[ -z "$registered_app" ]] && continue
    registration_count=$((registration_count + 1))
    if [[ "$registered_app" != "$installed_app" ]]; then
      unexpected_registration=true
      printf 'Unexpected Homeframe LaunchServices registration: %s\n' "$registered_app" >&2
    fi
  done < <(registered_homeframe_paths)
  [[ "$registration_count" -eq 1 && "$unexpected_registration" == false ]]
}

cleanup_exact_path "$stage_root"
mkdir -p "$stage_root"
ditto "$source_app" "$stage_app"
codesign --verify --deep --strict "$stage_app"

old_pid="$(pgrep -x Homeframe || true)"
if [[ -n "$old_pid" ]]; then
  pkill -TERM -x Homeframe
fi
for _ in 1 2 3 4 5; do
  if ! pgrep -x Homeframe >/dev/null; then break; fi
  sleep 1
done
if pgrep -x Homeframe >/dev/null; then
  pkill -KILL -x Homeframe
fi

installed_backed_up=false
replacement_installed=false

rollback() {
  if [[ "$replacement_installed" == true ]]; then
    cleanup_exact_path "$installed_app"
  fi
  if [[ "$installed_backed_up" == true && -e "$backup_app" ]]; then
    mv "$backup_app" "$installed_app"
  fi
  if [[ -d "$installed_app" ]]; then
    "$lsregister" -f -R -trusted "$installed_app" >/dev/null 2>&1 || true
    open -g "$installed_app" || true
  fi
}

cleanup_exact_path "$backup_app"
trap rollback ERR
if [[ -e "$installed_app" ]]; then
  mv "$installed_app" "$backup_app"
  installed_backed_up=true
fi
mv "$stage_app" "$installed_app"
replacement_installed=true

# Multiple registered development copies can make macOS associate Local
# Network privacy with the wrong executable. Keep only the installed app.
unregister_other_homeframe_paths

codesign --verify --deep --strict "$installed_app"
"$lsregister" -f -R -trusted "$installed_app"
open -g "$installed_app"

new_pid=""
for _ in 1 2 3 4 5 6 7 8; do
  new_pid="$(pgrep -x Homeframe || true)"
  if [[ -n "$new_pid" ]]; then break; fi
  sleep 1
done
if [[ -z "$new_pid" ]]; then
  echo "The installed Homeframe did not launch; restoring the previous app." >&2
  false
fi

# Moving the old bundle to the rollback path can make LaunchServices register
# that new path asynchronously after the first cleanup pass. Reconcile again
# only after the replacement is running, while the verified rollback copy is
# still available, and fail the install if the production bundle is not the
# sole remaining registration.
unregister_other_homeframe_paths
"$lsregister" -f -R -trusted "$installed_app" >/dev/null
verify_single_registration

trap - ERR
cleanup_exact_path "$backup_app"
cleanup_exact_path "$stage_root"
printf 'Installed Homeframe PID %s\n' "$new_pid"

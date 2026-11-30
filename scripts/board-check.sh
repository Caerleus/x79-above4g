#!/bin/bash
# Sourced by the scripts that change the boot: refuses to go on unless this machine is the board the profile describes.
# The addresses in memmap_test.sh and x79-realloc.sh are specific to that board and CPU: on another machine they can break the boot.
# FORCE=1 skips only this check, at your own risk (and you must replace the addresses with yours, see the README).
HERE_BC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE="${PROFILE:-$HERE_BC/../profiles/intel-x79-aptio-4.6.5.conf}"
# shellcheck disable=SC1090
source "$PROFILE"
dmi() { cat "${DMI_ROOT:-/sys/class/dmi/id}/$1" 2>/dev/null || true; }   # DMI_ROOT only for tests
check_board() {
  [ "${FORCE:-0}" = 1 ] && return 0
  if [ "$(dmi board_name)" != "$DMI_BOARD_NAME" ] || [ "$(dmi bios_version)" != "$DMI_BIOS_VERSION" ]; then
    echo "error: board '$(dmi board_name)' / BIOS '$(dmi bios_version)' do not match profile '$PROFILE_NAME'." >&2
    echo "       The memory addresses in these scripts are specific to that board and CPU; on another machine they can break the boot." >&2
    echo "       Read the README, put your own addresses (from /proc/iomem) in the scripts, and only then use FORCE=1 at your own risk." >&2
    exit 1
  fi
}

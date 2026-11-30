#!/bin/bash
# x79-setup.sh - read/write selected BIOS options of Chinese X79 boards (AMI Aptio)
# through the NVRAM variable "Setup", from Linux, without entering the BIOS.
#
# Usage:
#   ./x79-setup.sh status                    read-only, no root needed
#   sudo ./x79-setup.sh above on|off         Above 4G Decoding (+ MMIOH size, see profile)
#                                            WARNING: with Above 4G ON, Windows does not boot on this board.
#                                            Run "above off" before you boot Windows.
#   sudo ./x79-setup.sh wol on|off           Wake on LAN from S5 (+ chipset WoL)
#   sudo ./x79-setup.sh set <offset> <0-255> any single byte (expert use)
#   sudo ./x79-setup.sh restore <backup.bin> write back a full backup
# Options:  PROFILE=profiles/other.conf   BACKUP_DIR=/path   FORCE=1 (skip the board check only)
#
# Safety: refuses to write unless the board/BIOS match the profile, the variable has the
# expected length and the canary byte holds an expected value. A full backup of the variable
# is saved before every write. Changes take effect at the next boot.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE="${PROFILE:-$HERE/profiles/intel-x79-aptio-4.6.5.conf}"
# shellcheck disable=SC1090
source "$PROFILE"
VAR="/sys/firmware/efi/efivars/Setup-$SETUP_GUID"
if [ -n "${SUDO_USER:-}" ]; then DEFAULT_BACKUP="$(getent passwd "$SUDO_USER" | cut -d: -f6)/x79-setup-backups"; else DEFAULT_BACKUP="$HOME/x79-setup-backups"; fi
BACKUP_DIR="${BACKUP_DIR:-$DEFAULT_BACKUP}"

die() { echo "error: $*" >&2; exit 1; }
[ -e "$VAR" ] || die "$VAR not found (UEFI boot with efivarfs mounted is required)"

dmi() { cat "/sys/class/dmi/id/$1" 2>/dev/null || true; }

check_board() {
  [ "${FORCE:-0}" = 1 ] && return 0
  [ "$(dmi board_name)" = "$DMI_BOARD_NAME" ] && [ "$(dmi bios_version)" = "$DMI_BIOS_VERSION" ] ||
    die "board '$(dmi board_name)' / BIOS '$(dmi bios_version)' do not match profile '$PROFILE_NAME'. Offsets differ between BIOSes: extract your own (docs/ifr-offsets.md) or use FORCE=1 at your own risk."
}

pyrun() { python3 - "$VAR" "$SETUP_LEN" "$CANARY_OFFSET" "$CANARY_VALUES" "$@" <<'PY'
import os, subprocess, sys
var, length, canary_off, canary_vals = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), [int(x) for x in sys.argv[4].split()]
cmd, args = sys.argv[5], sys.argv[6:]
d = bytearray(open(var, "rb").read())
if len(d) != length + 4:
    sys.exit(f"error: variable is {len(d)-4} bytes, profile expects {length}")
b = lambda o: d[4 + o]
if b(canary_off) not in canary_vals:
    sys.exit(f"error: canary byte {canary_off} = {b(canary_off)}, expected one of {canary_vals}")
if cmd == "get":
    print(" ".join(str(b(int(o))) for o in args)); sys.exit(0)
# cmd == "set": args = offset=value ...
for a in args:
    o, v = (int(x) for x in a.split("="))
    if not (0 <= o < length and 0 <= v <= 255):
        sys.exit("error: offset/value out of range")
    d[4 + o] = v
subprocess.run(["chattr", "-i", var], check=True)
fd = os.open(var, os.O_WRONLY)
os.write(fd, bytes(d))           # one single write: attributes + data
os.close(fd)
e = open(var, "rb").read()
bad = [a for a in args if e[4 + int(a.split("=")[0])] != int(a.split("=")[1])]
sys.exit("error: verification failed for " + " ".join(bad) if bad else 0)
PY
}

get() { pyrun get "$@"; }
need_root() { [ "$EUID" = 0 ] || die "root required (sudo)"; }

backup() {
  mkdir -p "$BACKUP_DIR"
  local f="$BACKUP_DIR/Setup_backup_$(date +%F_%H%M%S).bin"
  cp "$VAR" "$f"; echo "backup: $f"
}

show() { # name offset
  local v; v=$(get "$2"); printf "  %-34s offset %-4s = %s\n" "$1" "$2" "$v"
}

case "${1:-}" in
  status)
    echo "Board: $(dmi board_name) | BIOS $(dmi bios_vendor) $(dmi bios_version) ($(dmi bios_date)) | profile: $PROFILE_NAME"
    [ "$(dmi board_name)" = "$DMI_BOARD_NAME" ] && [ "$(dmi bios_version)" = "$DMI_BIOS_VERSION" ] || echo "WARNING: board/BIOS do not match the profile"
    show "Above 4G Decoding (0/1)" "$OFF_ABOVE4G"
    show "MMIOH size GB (hidden)" "$OFF_MMIOH"
    show "Intel VT-d (0/1)" "$OFF_VTD"
    show "Launch CSM (1=on)" "$OFF_CSM"
    show "Wake on LAN from S5 (0/1)" "$OFF_WOL_S5"
    show "Wake on LAN chipset (0/1)" "$OFF_WOL_CHIPSET"
    show "PCIe Completion Timeout (255=def,0=off)" "$OFF_COMPLETION_TIMEOUT"
    sb=$(cat /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | tail -c1 | od -An -tu1 | tr -d ' ')
    echo "  Secure Boot (read-only, not in Setup)  = ${sb:-unknown} (0 disabled, 1 enabled)"
    ;;
  above)
    need_root; check_board
    case "${2:-}" in on) a=1; m=$MMIOH_ON; c=$CTIMEOUT_ABOVE_ON;; off) a=0; m=0; c=$CTIMEOUT_ABOVE_OFF;; *) die "above on|off";; esac
    backup; pyrun set "$OFF_ABOVE4G=$a" "$OFF_MMIOH=$m" "$OFF_COMPLETION_TIMEOUT=$c"
    echo "Above 4G=$a, MMIOH=$m, Completion Timeout=$c written. Takes effect at the next boot."
    [ "$a" = "1" ] && echo "WARNING: with Above 4G ON, Windows does not boot on this board. Run 'above off' before booting Windows."
    sb=$(cat /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | tail -c1 | od -An -tu1 | tr -d ' ')
    [ "$sb" = "1" ] && echo "WARNING: Secure Boot is enabled; it cannot be changed from Linux (not in Setup). Disable it in the BIOS if the machine stops at boot."
    ;;
  wol)
    need_root; check_board
    case "${2:-}" in on) w=1;; off) w=0;; *) die "wol on|off";; esac
    backup; pyrun set "$OFF_WOL_S5=$w" "$OFF_WOL_CHIPSET=$w"
    echo "Wake on LAN = $w written (S5 and chipset). Takes effect at the next boot; also check the NIC with: ethtool <if> | grep Wake-on"
    ;;
  set)
    need_root; check_board
    [ $# = 3 ] || die "set <offset> <value>"
    backup; pyrun set "$2=$3"; echo "offset $2 = $3 written."
    ;;
  restore)
    need_root; check_board
    [ -f "${2:-}" ] || die "restore <backup.bin>"
    [ "$(stat -c %s "$2")" = "$((SETUP_LEN + 4))" ] || die "backup has the wrong size"
    backup
    chattr -i "$VAR"; python3 -c "import os,sys;fd=os.open(sys.argv[1],os.O_WRONLY);os.write(fd,open(sys.argv[2],'rb').read());os.close(fd)" "$VAR" "$2"
    echo "restored from $2"
    ;;
  *) sed -n '2,15p' "$0"; exit 1;;
esac

#!/bin/bash
# Usage: sudo ./memmap_test.sh on | off | show
# on  = reserve (e820) the whole 64-bit PCI address space except the window
#       0x380000000000-0x380fffffffff (64 GB) that the hardware decodes
# off = restore /etc/default/grub from the backup
set -e
[ "$(id -u)" = 0 ] || { echo "root required"; exit 1; }
# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/board-check.sh"
G=/etc/default/grub
B=/etc/default/grub.x79_orig
[ -f "$B" ] || { [ -f /etc/default/grub.flux_orig ] && mv /etc/default/grub.flux_orig "$B"; } || true   # older name of this backup
TAG='memmap=0x37EFC0000000\\\\\\$0x1040000000 memmap=0x7F000000000\\\\\\$0x381000000000'
case "$1" in
 on)
  check_board
  [ -f $B ] || cp -a $G $B
  cp -a $B $G
  sed -i "s|^GRUB_CMDLINE_LINUX_DEFAULT=\"\(.*\)\"|GRUB_CMDLINE_LINUX_DEFAULT=\"\1 $TAG\"|" $G
  grep '^GRUB_CMDLINE_LINUX_DEFAULT' $G
  update-grub 2>&1 | tail -3
  grep -m1 'memmap' /boot/grub/grub.cfg | cut -c1-250
  echo "DONE. Now: power off, enable Above 4G in the BIOS, power on."
  ;;
 off)
  [ -f $B ] || { echo "no backup"; exit 1; }
  cp -a $B $G; update-grub 2>&1 | tail -2; echo "restored"
  ;;
 show) grep '^GRUB_CMDLINE_LINUX_DEFAULT' $G; cat /proc/cmdline ;;
 *) echo "usage: on|off|show";;
esac

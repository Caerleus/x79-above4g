#!/bin/bash
# pcie-link.sh - list PCIe link speed/width (current vs maximum) from sysfs. Read-only, no root needed.
# Links running below what the device supports are flagged; unconnected devices (width 0) are skipped.
for p in /sys/bus/pci/devices/*; do
  [ -e "$p/max_link_speed" ] || continue
  n=$(basename "$p"); ms=$(cat "$p/max_link_speed" 2>/dev/null); cs=$(cat "$p/current_link_speed" 2>/dev/null)
  mw=$(cat "$p/max_link_width" 2>/dev/null); cw=$(cat "$p/current_link_width" 2>/dev/null)
  [ "$cw" = "0" ] && continue
  flag=""; [ "$ms" != "$cs" ] || [ "$mw" != "$cw" ] && flag="  <-- below maximum (max $ms x$mw)"
  printf "%s  %s x%s%s  %s\n" "$n" "$cs" "$cw" "$flag" "$(lspci -s "$n" 2>/dev/null | cut -d: -f3- | cut -c1-55)"
done

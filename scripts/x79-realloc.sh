#!/bin/bash
# x79-realloc.sh - run at every boot, only when Above 4G is on:
# remove PCI devices that have a BAR above the hardware MMIOH window (>= 0x381000000000) and rescan,
# so the kernel reassigns them inside 0x380000000000-0x380fffffffff (needs the memmap= reservations
# below on the kernel command line).
#
# Kernel command line used on the tested board (escape $ for GRUB):
#   pci=realloc=on memmap=0x37EFC0000000\$0x1040000000 memmap=0x7F000000000\$0x381000000000
# Adjust addresses to your own /proc/iomem; they are board/CPU specific.
V=/sys/firmware/efi/efivars/Setup-ec87d643-eba4-4bb5-a1e5-3f3e36b20da9
OFF_ABOVE4G=1                      # offset in the Setup body; the file has 4 attribute bytes in front
A=$(python3 -c "d=open('$V','rb').read();print(d[4+$OFF_ABOVE4G])" 2>/dev/null || echo x)
# Installed with the board it was made for (the service sets X79_BOARD / X79_BIOS): on any other board it does nothing.
if [ -n "${X79_BOARD:-}" ] && { [ "$(cat /sys/class/dmi/id/board_name 2>/dev/null)" != "$X79_BOARD" ] || [ "$(cat /sys/class/dmi/id/bios_version 2>/dev/null)" != "${X79_BIOS:-}" ]; }; then
  mkdir -p /var/log/x79_realloc; echo "board or BIOS is not the one this was installed for: nothing done" > /var/log/x79_realloc/LOG.txt; exit 0
fi
D=/var/log/x79_realloc
mkdir -p "$D"; rm -f "$D"/*; date > "$D/LOG.txt"
[ "$A" = "1" ] || { echo "Above 4G is off: nothing to do" > "$D/LOG.txt"; exit 0; }
L="$D/LOG.txt"
sleep 15
LIM=$((0x381000000000))
BAD=()
for d in /sys/bus/pci/devices/*; do
  n=$(basename "$d")
  while read -r s e f; do
    s=$((s)); e=$((e))
    if [ "$s" -ge "$LIM" ] && [ "$e" -gt "$s" ]; then BAD+=("$n"); break; fi
  done < "$d/resource"
done
{ echo "Devices beyond the window: ${BAD[*]}"; cat /proc/iomem; } > "$D/before.txt" 2>&1
for n in "${BAD[@]}"; do
  if [ -e "/sys/bus/pci/devices/$n" ]; then echo "remove $n" >> "$L"; echo 1 > "/sys/bus/pci/devices/$n/remove" 2>>"$L"; fi
done
sleep 2
echo "rescan" >> "$L"; echo 1 > /sys/bus/pci/rescan 2>>"$L"
sleep 15
cat /proc/iomem > "$D/after_iomem.txt" 2>&1
dmesg | tail -150 > "$D/after_dmesg.txt" 2>&1
timeout 20 lspci -tv > "$D/after_tree.txt" 2>&1
ip -br addr > "$D/after_ip.txt" 2>&1
# if the network lost its address, kick the network managers
if ! ip -4 route show default | grep -q .; then
  systemctl restart systemd-networkd NetworkManager >> "$L" 2>&1
  sleep 15; ip -br addr >> "$D/after_ip.txt" 2>&1
fi
chmod -R a+rX "$D"; sync
exit 0

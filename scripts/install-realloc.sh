#!/bin/bash
# sudo bash install.sh          -> install and enable for every boot
# sudo bash install.sh remove   -> remove everything
set -e
[ "$EUID" = 0 ] || { echo "root required"; exit 1; }
# the first versions called it flux-realloc: remove that one too, so two services never run together
remove_old() {
  systemctl disable flux-realloc.service 2>/dev/null || true
  rm -f /etc/systemd/system/flux-realloc.service /usr/local/sbin/flux-realloc.sh
  rm -rf /var/log/flux_realloc
}
if [ "${1:-}" = "remove" ]; then
  systemctl disable x79-realloc.service 2>/dev/null || true
  rm -f /etc/systemd/system/x79-realloc.service /usr/local/sbin/x79-realloc.sh
  rm -rf /var/log/x79_realloc
  remove_old
  systemctl daemon-reload; echo "removed"; exit 0
fi
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$HERE/board-check.sh"
check_board
remove_old
install -m 755 "$HERE/x79-realloc.sh" /usr/local/sbin/x79-realloc.sh
ENVLINES=""                                   # the board this is installed for; with FORCE=1 there is no such check at boot either
[ "${FORCE:-0}" = 1 ] || ENVLINES="Environment=\"X79_BOARD=$DMI_BOARD_NAME\" \"X79_BIOS=$DMI_BIOS_VERSION\""
cat > /etc/systemd/system/x79-realloc.service <<U
[Unit]
Description=Reassign PCI BARs inside the MMIOH window (only with Above 4G on)
After=local-fs.target
[Service]
Type=oneshot
$ENVLINES
ExecStart=/usr/local/sbin/x79-realloc.sh
[Install]
WantedBy=multi-user.target
U
systemctl daemon-reload
systemctl enable x79-realloc.service
echo "Installed. With Above 4G on, every boot does remove+rescan; logs in /var/log/x79_realloc/ (the machine is not shut down)."

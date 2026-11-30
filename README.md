# x79-above4g

**Above 4G Decoding and resizable BAR on an X79 clone board, using only Linux. No BIOS flashing.**

<p align="left">
  <img src="https://img.shields.io/badge/Board-X79%20clone%20(AMI%20Aptio)-blue?style=for-the-badge" />
  <img src="https://img.shields.io/badge/Linux-only-green?style=for-the-badge&logo=linux&logoColor=white" />
  <img src="https://img.shields.io/badge/Status-experimental-orange?style=for-the-badge" />
  <img src="https://img.shields.io/badge/License-Apache%202.0-blue?style=for-the-badge" />
</p>

**Jump to:** [Who is this for](#-who-is-this-for) · [The problem](#-the-problem) · [The workaround](#-the-workaround) · [x79-setup.sh](#-reading-and-changing-bios-options-x79-setupsh) · [Wake on LAN](#-wake-on-lan) · [Undo](#-undo) · [Warnings](#-warnings)

---

## 🎯 Who is this for?

This is for you if you run an **X79 board whose BIOS is no longer updated** (or never was) and you **cannot tell exactly which model or revision it is**.
You want Above 4G Decoding, but flashing a BIOS modified by the community is a gamble: if it is not the one made for your exact board, it can leave the board dead.

This project is the other route. It does not flash anything. It changes only the few BIOS options you need, from Linux, through the setup variable stored in NVRAM,
after saving a full backup, and it refuses to write unless the board name, BIOS version and variable layout match a profile. A saved backup can be written back, and a CMOS reset returns the BIOS to its defaults.

Use it **when in doubt**: if you are not sure which modified BIOS is right for your board, start here. It is not risk-free (see "Warnings"), but the worst case is a board you can reset, not a board you have flashed with the wrong firmware.

---

Make **Above 4G Decoding** (and resizable BAR) usable on an X79 clone board with an AMI Aptio BIOS,
using only Linux: no BIOS flashing. Also: read and change selected BIOS options (Above 4G, hidden MMIOH size,
Wake on LAN, ...) from Linux through the UEFI `Setup` variable.

> **Status: experimental, tested on one machine.** A wrong write to NVRAM can leave a board that does not post.
> Every write makes a full backup first; read "Warnings" and "Recovery" before you start.

> **Windows warning.** On this X79 board, with **Above 4G Decoding enabled, Windows does not boot** after a reboot
> (tested 11/11/2026 on the test machine: with Above 4G off Windows starts again). Run `sudo ./x79-setup.sh above off`
> and reboot before you boot Windows; `above on` is only for Linux. The setting is shared by both systems.

Tested on: X79 clone board (DMI board name `Intel X79`, AMI Aptio 4.6.5, 01/30/2021), Xeon E5-2670 v2 (no AVX2),
Q77 PCH, 2x RX 6800, Ubuntu 24.04, kernel 7.0.0-42.

---

## 🧩 The problem

With Above 4G enabled, the NIC, audio, ioatdma, SMBus and the GPU's PSP stop working: their 64-bit BARs read `0xFF`.
The BIOS puts the BARs near `0x3fffffffffff`, but the IIO only decodes `[0x380000000000, +MMIOH]`
(64 GB with `Setup[219] = 64`: `0x380000000000-0x380fffffffff`). The MMIOH_LIMIT register
(00:05.0, 0x118/0x11c) is locked, so it can't be raised at runtime (`scripts/mmioh_limit.sh` shows this).

---

## 🛠️ The workaround

1. `sudo ./x79-setup.sh above on` sets Above 4G = 1 and byte 219 (MMIOH size, GB per CPU) = 64 in the NVRAM
   `Setup` variable, after backing up the whole variable.
2. `scripts/memmap_test.sh on` adds to GRUB: `pci=realloc=on` and two `memmap=...$...` entries that reserve
   every 64-bit PCI address except the hardware window, so the kernel reassigns the GPU BARs inside it.
3. `scripts/install-realloc.sh` installs a systemd service (`x79-realloc`) that, at every boot and only with
   Above 4G on, removes and rescans the PCI devices whose BARs are still above the window.
   It costs about 30 s without network at boot.

Result on the test machine: all BARs inside the window, network, audio and SMBus working, resizable BAR
active (16 GB BAR), no change in inference speed.

Measured effect of Above 4G (one run per state, two RX 6800):
- **llama.cpp Vulkan, model fully in VRAM, layer split over two GPUs** (Qwen3.6-35B-A3B Q4): generation 47 t/s with Above 4G on
  against 20 t/s off (65-75 vs 25-29 with MTP), prefill 1.3-1.5k t/s against 260-330 t/s. VT-d does not matter (same 20 t/s with VT-d on or off).
- **Streaming MoE engines with experts in RAM** (Strata, Avalon, one or two GPUs): the same speed with Above 4G on or off.
- An early run of Strata with Above 4G on ended in a kernel Oops (userptr/pin failures); a later identical run did not.
  With Above 4G on, ROCm engines log `Failed to get user pages` (harmless with `GGML_CUDA_MOE_PIN=0` for Avalon).
  The cause of that single Oops is unknown. With Above 4G off, BARs are 256 MB (no resizable BAR).
- On the tested board the machine went into the BIOS setup screen on the first reboot after enabling Above 4G
  (and after some other `Setup` changes), with a POST code on screen (A2/AA). After the PCIe *Completion Timeout* was set to Disabled
  (byte 18, done by `above on`), two plain `sudo reboot`s with Above 4G on booted straight to Linux with no stop in the BIOS
  and no POST code left on screen. Seen twice on one machine; the exact cause is not proven.

---

## 🎚️ Reading and changing BIOS options: `x79-setup.sh`

```bash
./x79-setup.sh status                 # read-only
sudo ./x79-setup.sh above on|off      # Above 4G + MMIOH + PCIe Completion Timeout (on = 1/64/disabled, off = 0/0/default)
sudo ./x79-setup.sh wol on|off        # Wake on LAN from S5 + chipset WoL
sudo ./x79-setup.sh set 208 1         # any single byte, expert use
sudo ./x79-setup.sh restore ~/x79-setup-backups/Setup_backup_<date>.bin
```

Changes take effect at the next boot. Backups go to `~/x79-setup-backups/` (override with `BACKUP_DIR`).
`PROFILE=profiles/other.conf` selects another profile; `FORCE=1` skips only the board-name check.

How it works: `efivarfs` exposes `Setup-<GUID>` as a file (4 attribute bytes + data). Offsets in this project
**exclude** the 4 attribute bytes. The script clears the immutable flag, does **one single `write()`**
(efivarfs rejects partial writes) and reads the value back. It refuses to write unless board name, BIOS version, variable length
(363 bytes) and a canary byte (VT-d, offset 208, must be 0 or 1) match the profile in `profiles/`.

`scripts/pcie-link.sh` lists PCIe link speed/width, current vs maximum (read-only). On the tested board both GPU slots
already run Gen3 x16, the CPU maximum, and the BIOS defaults (Target Link Speed Auto, port speeds GEN3) are already right.

---

## 🗺️ Offsets and other boards

`docs/ifr-offsets.md` lists the offsets found by parsing the BIOS HII/IFR forms with `tools/ifr_extract.py`
(Above 4G = 1, VT-d = 208, CSM = 351, Wake on LAN = 320 and 348, PCIe link speed per port, ...).
The MMIOH size (219) has **no form** in this BIOS; its offset was found by diffing backups, so treat it as empirical.
For another BIOS, dump the flash, extract the AMI Setup module (`uefi-firmware-parser -e`), run the parser and write your own profile.

---

## ⏰ Wake on LAN

The BIOS has two switches: *Chipset > Wake on LAN* (offset 348, on by default) and
*South Bridge > Wake on Lan from S5* (offset 320, **off by default**). Waking from a software shutdown needs the second one,
plus the NIC armed in Linux (`ethtool -s <if> wol g`, or a udev/NetworkManager rule).
Tested: on the test machine WoL after `poweroff` failed three times with offset 320 = 0; after `./x79-setup.sh wol on` and a reboot,
the machine woke up 30 s after a magic packet sent following a software shutdown (NIC: Realtek, `Wake-on: g`).

---

## ↩️ Undo

- `sudo scripts/memmap_test.sh off` (restores GRUB from the backup)
- `sudo bash scripts/install-realloc.sh remove`
- `sudo ./x79-setup.sh above off` (or `restore` a saved `Setup_backup_*.bin`)

If the network is gone after a reboot with Above 4G on: set Above 4G to Disabled in the BIOS and reboot.

---

## ⚠️ Warnings

- The offsets are for **this** BIOS and variable layout (363 bytes + 4 attribute bytes); check yours before writing.
- The `memmap=` addresses in `scripts/memmap_test.sh` and `scripts/x79-realloc.sh` come from **one** machine (its CPUs, RAM and cards).
  They are not universal: read your own `/proc/iomem` and change them before using the scripts.
- To protect you, `x79-setup.sh`, `memmap_test.sh on` and `install-realloc.sh` refuse to run unless the board name and BIOS version
  match the profile (`profiles/`), and the installed boot service does nothing on a different board.
  `FORCE=1` skips these checks, at your own risk.
- If you installed an early version (service `flux-realloc`), running `scripts/install-realloc.sh` again replaces it with `x79-realloc`
  and removes the old files; `memmap_test.sh` renames the old GRUB backup `grub.flux_orig` to `grub.x79_orig`.
- Writing the `Setup` variable can brick a board. Keep the backups, and a way to reset the CMOS (jumper or battery out for a minute),
  which resets the BIOS to defaults including `Setup`.
- Do not enable a one-shot PCI dump service together with `x79-realloc`: on this machine it powered the PC off.
- On the tested board the machine once came back to the BIOS screen after a software reboot during these experiments; the cause is unknown.
  Keep a keyboard and monitor at hand.

---

## 🪤 Known gotchas

- GRUB: in `/etc/default/grub` the `memmap` value needs a triple backslash (`\\\$`) so that `grub.cfg` shows `\$`.
- llama.cpp with ROCm and Above 4G on: loading with mmap logs `init_user_pages: Failed to get user pages: -1`.
  Use `llama-server -lm none` (this build has no `--no-mmap`).

---

## 📜 License

Apache-2.0, see `LICENSE`. No warranty.

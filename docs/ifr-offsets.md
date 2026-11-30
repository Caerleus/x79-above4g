# Mapping BIOS options to `Setup` offsets (AMI Aptio 4.6.5, Intel X79 board)

Method: dump the SPI flash, extract the AMI Setup module (GUID `899407D7-99FE-43D8-9A21-79EC328CAC21`) with
`uefi-firmware-parser -e`, parse its HII packages (one string package + several form packages) with
`tools/ifr_extract.py`. Each `ONE_OF`/`NUMERIC`/`CHECKBOX` opcode carries the varstore and the byte offset.
Offsets below are inside the body of the variable `Setup` (GUID `ec87d643-eba4-4bb5-a1e5-3f3e36b20da9`, 363 bytes),
**excluding** the 4 attribute bytes that efivarfs adds in front. Defaults marked *.

## Verified
| Offset | Option | Values |
|---|---|---|
| 1 | Above 4G Decoding | 0* Disabled / 1 Enabled |
| 208 | Intel VT-d | 0 / 1* |
| 351 | Launch CSM | 1* / 0 |
| 219 | MMIOH Size (GB per CPU) | **hidden**: the strings exist but no form uses them; offset found by diffing backups (0 -> 64) |

## PCIe
| Offset | Option | Values |
|---|---|---|
| 18 | Completion Timeout | 255 Default* / 85 Shorter / 170 Longer / 0 Disabled (we set 0 together with Above 4G) |
| 26 | Target Link Speed | 55 Auto* / 1 = 2.5 GT/s / 2 = 5.0 GT/s |
| 31 | Hardware Autonomous Speed | 0 Enabled* / 1 Disabled (inverted) |
| 10 | Maximum Read Request | 55 Auto* / 0..5 = 128..4096 B |
| 11 | ASPM Support | 0 Disabled* / 55 Auto |
| 13, 14 | Link Training Retry / Timeout | 0,2,3,5* / 100 us |
| 123, 127 | IOU1 port 1A / 1B link speed | 0 GEN1 / 1 GEN2 / 2 GEN3* |
| 140, 144, 148, 152 | IOU2 ports 2A..2D link speed | same |
| 173, 177, 181, 185 | IOU3 ports 3A..3D link speed | same |
| 122 / 139 / 172 | IOU1 / IOU2 / IOU3 bifurcation | IOU1: 0 x4x4* / 1 x8; IOU2, IOU3: 0 x4x4x4x4 ... 3 x8x8 / 4 x16* |
| 229..233 | Gen3 equalization workarounds | see `ifr.json` |

## Power / boot
| Offset | Option | Values |
|---|---|---|
| 320 | Wake on Lan from S5 (South Bridge) | 0* / 1 |
| 348 | Wake on LAN (Chipset) | 0 / 1* |
| 315, 362 | Restore AC Power Loss (South Bridge / Chipset) | 0 Off* / 1 On / 2 Last (315 only) |
| 45 | Fast Boot | 0* / 1 |
| 352..356 | Boot option filter and OpROM policies | see `ifr.json` |

The full list (514 questions, 356 on `Setup`) is produced by `tools/ifr_extract.py` as `ifr.json`.

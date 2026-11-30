#!/bin/bash
# Test of the IIO MMIOH limit (00:05.0, registers 0x118/0x11c). On the tested board the register is locked.
# sudo ./mmioh_limit.sh test     -> set the limit to 0x3fffffffffff (covers the whole 46-bit space)
# sudo ./mmioh_limit.sh restore  -> put the original value back
# sudo ./mmioh_limit.sh show     -> only print the values
[ "$EUID" = 0 ] || { echo "root required"; exit 1; }
D=00:05.0
S="$(dirname "$(readlink -f "$0")")/mmioh_limit_orig.txt"
show(){ echo "base  = 0x$(setpci -s $D 114.l)$(setpci -s $D 110.l)   limit = 0x$(setpci -s $D 11c.l)$(setpci -s $D 118.l)"; }
case "$1" in
  show) show ;;
  test)
    echo "BEFORE:"; show
    [ -f "$S" ] || { setpci -s $D 11c.l > "$S"; echo "saved the original: $(cat $S)"; }
    setpci -s $D 11c.l=00003fff
    echo "AFTER:";  show
    [ "$(setpci -s $D 11c.l)" = "00003fff" ] && echo "RESULT: the register ACCEPTS the write" || echo "RESULT: the register is LOCKED (value unchanged)"
    ;;
  restore)
    [ -f "$S" ] || { echo "no saved original"; exit 1; }
    setpci -s $D 11c.l=$(cat $S); echo "RESTORED:"; show ;;
  *) echo "usage: $0 test|restore|show"; exit 1 ;;
esac

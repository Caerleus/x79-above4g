#!/usr/bin/env python3
"""Minimal IFR/HII extractor for AMI Aptio Setup modules.
Usage: ifr_extract.py <setup_module.bin>  -> writes ifr.json (question, varstore, offset, options).
The package list is assumed to start at 0x14 (GUID + length header); adjust for other modules."""
import struct, sys, json

d = open(sys.argv[1], "rb").read()

def pkgs(buf, off, total_end):
    """Walk the packets starting at off; return a list of (type, start, length) if it ends exactly with END (0xDF)."""
    out = []
    p = off
    while p + 4 <= total_end:
        w = struct.unpack_from("<I", buf, p)[0]
        ln, t = w & 0xFFFFFF, w >> 24
        if ln < 4 or p + ln > total_end:
            return None
        out.append((t, p, ln))
        p += ln
        if t == 0xDF:
            return out if p == total_end else None
    return None

lists = []
_p=0x14; _r=[]
while _p < len(d)-4:
    _w=struct.unpack_from("<I",d,_p)[0]; _ln=_w&0xFFFFFF
    if _ln<4: break
    _r.append((_w>>24,_p,_ln)); _p+=_ln
lists.append((0,len(d),_r))
for i in range(0, 0):
    pl = struct.unpack_from("<I", d, i + 16)[0]
    if pl < 40 or i + pl > len(d):
        continue
    # first packet right after the header (GUID 16 + length 4)
    w = struct.unpack_from("<I", d, i + 20)[0]
    t = w >> 24
    if t not in (0x01, 0x02, 0x04, 0x03, 0x05, 0x06, 0x07, 0x08, 0x09):
        continue
    r = pkgs(d, i + 20, i + pl)
    if r:
        lists.append((i, pl, r))
print("HII package lists found:", len(lists), file=sys.stderr)

def parse_strings(p, ln):
    hdr = struct.unpack_from("<II", d, p + 4)
    # EFI_HII_STRING_PACKAGE_HDR: Header(4), HdrSize(4), StringInfoOffset(4), LanguageWindow[16]*2, LanguageName(2), Language[]
    hdr_size, info_off = struct.unpack_from("<II", d, p + 4)
    lang_end = d.index(b"\0", p + 4 + 8 + 32 + 2)
    lang = d[p + 4 + 8 + 32 + 2:lang_end].decode()
    q = p + info_off
    end = p + ln
    sid = 1
    tab = {}
    def u16(q):
        e = q
        while e + 1 < len(d) and d[e:e+2] != b"\0\0":
            e += 2
        return d[q:e].decode("utf-16le", "replace"), e + 2
    def u8(q):
        e = d.index(b"\0", q)
        return d[q:e].decode("latin1"), e + 1
    while q < end:
        bt = d[q]; q += 1
        if bt == 0x00:
            break
        elif bt in (0x10, 0x11):
            if bt == 0x11: q += 1
            tab[sid], q = u8(q); sid += 1
        elif bt in (0x12, 0x13):
            if bt == 0x13: q += 1
            n = struct.unpack_from("<H", d, q)[0]; q += 2
            for _ in range(n):
                tab[sid], q = u8(q); sid += 1
        elif bt in (0x14, 0x15):
            if bt == 0x15: q += 1
            tab[sid], q = u16(q); sid += 1
        elif bt in (0x16, 0x17):
            if bt == 0x17: q += 1
            n = struct.unpack_from("<H", d, q)[0]; q += 2
            for _ in range(n):
                tab[sid], q = u16(q); sid += 1
        elif bt == 0x20:
            sid += 1; q += 2
        elif bt == 0x21:
            sid += struct.unpack_from("<H", d, q)[0]; q += 2
        elif bt == 0x22:
            sid += d[q]; q += 1
        else:
            print("unknown string block", hex(bt), file=sys.stderr); break
    return tab, lang

results = []
for i, pl, r in lists:
    strs = {}
    for t, p, ln in r:
        if t == 0x04:
            tab, lang = parse_strings(p, ln)
            if lang.startswith("en"):
                strs.update(tab)
    for t, p, ln in r:
        if t != 0x02:
            continue
        q = p + 4
        end = p + ln
        vs = {}
        cur = None          # current question
        form = None
        while q < end:
            op = d[q]; l = d[q + 1] & 0x7F; scope = d[q + 1] >> 7
            body = q + 2
            if op == 0x01:      # FORM: FormId u16, FormTitle u16
                fid, ft = struct.unpack_from("<HH", d, body)
                form = strs.get(ft, "form%d" % fid)
            elif op == 0x24:    # VARSTORE: guid16, id u16, size u16, name
                vid, size = struct.unpack_from("<HH", d, body + 16)
                nm = d[body + 20:q + l].split(b"\0")[0].decode("ascii", "replace")
                vs[vid] = (nm, size, d[body:body+16].hex())
            elif op == 0x26:    # VARSTORE_EFI: id u16, guid16, attr u32, size u16, name
                vid = struct.unpack_from("<H", d, body)[0]
                size = struct.unpack_from("<H", d, body + 22)[0]
                nm = d[body + 24:q + l].split(b"\0")[0].decode("ascii", "replace")
                vs[vid] = (nm, size, d[body+2:body+18].hex())
            elif op in (0x05, 0x06, 0x07, 0x08, 0x1C, 0x23, 0x2A):  # ONE_OF CHECKBOX NUMERIC ...
                prompt, helpid, qid, vsid, vinfo = struct.unpack_from("<HHHHH", d, body)
                flags = d[body + 10]
                size = None
                extra = {}
                if op == 0x05 or op == 0x07:
                    sz = flags_size = d[body + 11] & 3
                    size = {0: 1, 1: 2, 2: 4, 3: 8}[sz]
                    if op == 0x07:
                        fmt = {1: "<BBB", 2: "<HHH", 4: "<III", 8: "<QQQ"}[size]
                        mn, mx, st = struct.unpack_from(fmt, d, body + 12)
                        extra = {"min": mn, "max": mx}
                elif op == 0x06:
                    size = 1
                cur = {"form": form, "op": hex(op), "prompt": strs.get(prompt, "str%d" % prompt), "varstore": vs.get(vsid, (vsid,))[0],
                       "offset": vinfo, "size": size, "opts": [], **extra}
                results.append(cur)
            elif op == 0x09 and cur is not None:   # ONE_OF_OPTION: option str u16, flags u8, type u8, value
                optstr, fl, ty = struct.unpack_from("<HBB", d, body)
                val = int.from_bytes(d[body + 4:body + 4 + {0:1,1:2,2:4,3:8,4:1}.get(ty,1)], "little")
                cur["opts"].append((strs.get(optstr, "str%d" % optstr), val, "default" if fl & 0x30 else ""))
            q += l if l else 2

json.dump(results, open("ifr.json", "w"), ensure_ascii=False, indent=1)
print("questions:", len(results), file=sys.stderr)

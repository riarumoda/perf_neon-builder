#!/usr/bin/env python3
"""ELF checks for realboot's insmod simulation (vendor/a52sxq/realboot/tools/loadsim.py).

loadsim.py imports this as <tree>/vendor/bsp618/android/check-load.py, a file that lives
only in the 6.12 port's workspace and not in the tree; the builder puts this one there.
It provides what loadsim.py uses:

  read_list(path) -> module file names of a load list, in order
  analyse(path)   -> {'name': modinfo name, 'vermagic': modinfo vermagic,
                      'und': undefined (non-weak) symbols the module needs,
                      'ver': {symbol: CRC} the module was built against
                             (__versions, and __version_ext_crcs/_names with
                             CONFIG_EXTENDED_MODVERSIONS),
                      'exp': {symbol: CRC or None} exported by the module
                             (__ksymtab_<sym>, CRC from __crc_<sym>)}
Pure Python (stdlib only): ELF64 little-endian relocatable objects (arm64 .ko).
"""
import os
import struct

SHN_UNDEF = 0
STB_WEAK = 2


def read_list(path):
    out = []
    for line in open(path):
        s = line.strip()
        if not s or s.startswith('#'):
            continue
        out.append(os.path.basename(s.split()[0].rstrip('&')))
    return out


class _Elf:
    def __init__(self, path):
        self.d = d = open(path, 'rb').read()
        if d[:4] != b'\x7fELF' or d[4] != 2 or d[5] != 1:
            raise ValueError(f'{path}: not an ELF64 little-endian file')
        shoff, = struct.unpack_from('<Q', d, 0x28)
        shentsize, shnum, shstrndx = struct.unpack_from('<HHH', d, 0x3a)
        self.sec = []
        for i in range(shnum):
            name, typ, flags, addr, off, size, link, info, align, entsize = \
                struct.unpack_from('<IIQQQQIIQQ', d, shoff + i * shentsize)
            self.sec.append({'name_off': name, 'type': typ, 'off': off, 'size': size,
                             'link': link, 'entsize': entsize})
        strtab = self.sec[shstrndx]
        for s in self.sec:
            s['name'] = self._str(strtab['off'], s['name_off'])

    def _str(self, base, off):
        end = self.d.index(b'\0', base + off)
        return self.d[base + off:end].decode('utf-8', 'replace')

    def section(self, name):
        for s in self.sec:
            if s['name'] == name:
                return s
        return None

    def data(self, s):
        return self.d[s['off']:s['off'] + s['size']] if s['type'] != 8 else b''   # 8 = SHT_NOBITS

    def symbols(self):
        st = next((s for s in self.sec if s['type'] == 2), None)               # 2 = SHT_SYMTAB
        if st is None:
            return
        strs = self.sec[st['link']]['off']
        for i in range(1, st['size'] // 24):
            name, info, other, shndx, value, size = struct.unpack_from('<IBBHQQ', self.d, st['off'] + i * 24)
            yield self._str(strs, name), info >> 4, shndx, value


def analyse(path):
    e = _Elf(path)
    info = {}
    mi = e.section('.modinfo')
    if mi is not None:
        for kv in e.data(mi).split(b'\0'):
            if b'=' in kv:
                k, v = kv.split(b'=', 1)
                info.setdefault(k.decode('utf-8', 'replace'), v.decode('utf-8', 'replace'))
    name = info.get('name') or os.path.basename(path).rsplit('.ko', 1)[0]

    und, exp, crcs = set(), {}, {}
    for sym, bind, shndx, value in e.symbols():
        if not sym:
            continue
        if shndx == SHN_UNDEF:
            if bind != STB_WEAK:
                und.add(sym)
        elif sym.startswith('__ksymtab_'):
            exp.setdefault(sym[len('__ksymtab_'):], None)
        elif sym.startswith('__crc_') and shndx < len(e.sec):
            s = e.sec[shndx]
            if s['type'] != 8 and value + 4 <= s['size']:
                crcs[sym[len('__crc_'):]] = struct.unpack_from('<I', e.d, s['off'] + value)[0]
    for s in exp:
        exp[s] = crcs.get(s)

    ver = {}
    v = e.section('__versions')
    if v is not None:
        d = e.data(v)
        for o in range(0, len(d) - 63, 64):                 # struct modversion_info: u64 crc + char[56]
            crc, = struct.unpack_from('<Q', d, o)
            n = d[o + 8:o + 64].split(b'\0', 1)[0].decode('utf-8', 'replace')
            if n:
                ver[n] = crc & 0xffffffff
    ec, en = e.section('__version_ext_crcs'), e.section('__version_ext_names')
    if ec is not None and en is not None:
        cd = e.data(ec)
        names = [x.decode('utf-8', 'replace') for x in e.data(en).split(b'\0') if x]
        for i, n in enumerate(names[:len(cd) // 4]):
            ver[n] = struct.unpack_from('<I', cd, i * 4)[0]
    return {'name': name, 'vermagic': info.get('vermagic', ''), 'und': und, 'ver': ver, 'exp': exp}


if __name__ == '__main__':
    import sys
    for p in sys.argv[1:]:
        m = analyse(p)
        print(f"{p}: name={m['name']} vermagic={m['vermagic']!r} und={len(m['und'])} "
              f"ver={len(m['ver'])} exp={len(m['exp'])}")

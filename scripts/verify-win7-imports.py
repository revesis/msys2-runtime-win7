#!/usr/bin/env python3
"""Audit the import tables of a PE file against the export tables of the DLLs it
imports, using the DLLs that are actually installed on the machine.

Typical use on Windows 7: make sure msys-2.0.dll does not statically import any
Windows 8+ API (those would make the DLL fail to load at all, "The procedure
entry point ... could not be located").

    python verify-win7-imports.py path/to/msys-2.0.dll
    python verify-win7-imports.py path/to/msys-2.0.dll --system-dir C:/Windows/System32

Exit code 0 if every import exists, 1 otherwise.  No external tools needed.
"""
import argparse
import os
import struct
import sys


class PE:
    def __init__(self, path):
        with open(path, "rb") as f:
            self.data = f.read()
        d = self.data
        if d[:2] != b"MZ":
            raise ValueError("%s: not a PE file" % path)
        e_lfanew = struct.unpack_from("<I", d, 0x3C)[0]
        if d[e_lfanew:e_lfanew + 4] != b"PE\0\0":
            raise ValueError("%s: not a PE file" % path)
        coff = e_lfanew + 4
        machine, nsec, _, _, _, optsize, _ = struct.unpack_from("<HHIIIHH", d, coff)
        opt = coff + 20
        magic = struct.unpack_from("<H", d, opt)[0]
        self.pe32plus = magic == 0x20B
        dir_off = opt + (108 if self.pe32plus else 92)
        ndirs = struct.unpack_from("<I", d, dir_off)[0]
        dd = dir_off + 4
        self.dirs = [struct.unpack_from("<II", d, dd + 8 * i) for i in range(ndirs)]
        sec = opt + optsize
        self.sections = []
        for i in range(nsec):
            _, vsize, vaddr, rsize, raddr = struct.unpack_from("<8sIIII", d, sec + 40 * i)
            self.sections.append((vaddr, vsize, raddr, rsize))

    def off(self, rva):
        for vaddr, vsize, raddr, rsize in self.sections:
            if vaddr <= rva < vaddr + max(vsize, rsize):
                return raddr + (rva - vaddr)
        raise ValueError("RVA 0x%x not in any section" % rva)

    def cstr(self, off):
        end = self.data.index(b"\0", off)
        return self.data[off:end].decode("ascii", "replace")

    def imports(self):
        """{dll name (lowercase): [imported symbol names]}"""
        imp_rva = self.dirs[1][0] if len(self.dirs) > 1 else 0
        res = {}
        if not imp_rva:
            return res
        size = 8 if self.pe32plus else 4
        fmt = "<Q" if self.pe32plus else "<I"
        off = self.off(imp_rva)
        while True:
            oft, _ts, _fwd, name_rva, ft = struct.unpack_from("<5I", self.data, off)
            if not (oft or name_rva or ft):
                break
            dll = self.cstr(self.off(name_rva)).lower()
            names = []
            t = self.off(oft or ft)
            while True:
                v = struct.unpack_from(fmt, self.data, t)[0]
                if not v:
                    break
                if not v & (1 << (size * 8 - 1)):        # import by name
                    hint_name = self.off(v & 0x7FFFFFFF)
                    names.append(self.cstr(hint_name + 2))   # skip Hint
                t += size
            res[dll] = names
            off += 20
        return res

    def exports(self):
        exp_rva = self.dirs[0][0] if self.dirs else 0
        if not exp_rva:
            return set()
        off = self.off(exp_rva)
        (_flags, _ts, _maj, _min, _name, _base, nfunc, nname,
         addr_funcs, addr_names, addr_ords) = struct.unpack_from("<IIHHIIIIIII", self.data, off)
        out = set()
        for i in range(nname):
            rva = struct.unpack_from("<I", self.data, self.off(addr_names) + 4 * i)[0]
            out.add(self.cstr(self.off(rva)))
        return out


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("dll", help="PE file to audit (DLL or EXE)")
    ap.add_argument("--system-dir", default=os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32"))
    ap.add_argument("--quiet", action="store_true", help="only report problems")
    a = ap.parse_args()

    imports = PE(a.dll).imports()
    bad = 0
    for dll in sorted(imports):
        names = imports[dll]
        path = os.path.join(a.system_dir, dll)
        if not os.path.exists(path):
            # an msys-*/cygwin-* support DLL lives next to the DLL being audited
            path = os.path.join(os.path.dirname(os.path.abspath(a.dll)), dll)
            if not os.path.exists(path):
                print("%-16s %4d imports  -> DLL not found on this system (skipped)" % (dll, len(names)))
                continue
        exps = PE(path).exports()
        missing = [n for n in names if n not in exps]
        if not a.quiet or missing:
            print("%-16s %4d imports  %s" % (dll, len(names),
                                             "all present" if not missing else "MISSING: " + ", ".join(missing)))
        bad += len(missing)
    if bad:
        print("\n%d missing import(s) - this build will not load on this Windows version." % bad)
        return 1
    print("\nOK: every import exists in the DLLs installed on this machine.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

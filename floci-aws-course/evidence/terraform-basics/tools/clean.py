"""Instructor tool: print a captured PowerShell/Terraform output file without PowerShell's
NativeCommandError wrapper lines, the BOM, CRLFs and (optionally) 'Refreshing state' lines.
Usage: python -I clean.py <file> [--keep-refresh]"""
import sys, re
sys.stdout.reconfigure(encoding="utf-8")
t = open(sys.argv[1], encoding="utf-8-sig", errors="replace").read().replace("\r\n", "\n").replace("﻿", "")
out, skip = [], False
for l in t.split("\n"):
    if l.startswith("terraform : ") or l.startswith("At line:"):
        skip = True; continue
    if skip:
        if l.startswith(("+ ", "    + ")) or l.strip().startswith("+"): continue
        skip = False
    if "--keep-refresh" not in sys.argv and "Refreshing state..." in l: continue
    out.append(l.rstrip())
print(re.sub(r"\n{3,}", "\n\n", "\n".join(out)).strip())

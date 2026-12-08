"""Run `terraform fmt` over every ```hcl block of the given chapters, in place.

Instructor tool. Blocks that aren't valid HCL on their own (e.g. with "...") are left as they are.
Usage:  python -I fmt_blocks.py <chapter.md> [...]
"""
import re
import subprocess
import sys
from pathlib import Path

BLOCK = re.compile(r"(```hcl\n)(.*?)(```)", re.S)


def fmt(code: str) -> str:
    r = subprocess.run(["terraform", "fmt", "-"], input=code, capture_output=True, text=True)
    return r.stdout if r.returncode == 0 and r.stdout else code


for name in sys.argv[1:]:
    p = Path(name)
    text = p.read_text(encoding="utf-8")
    new = BLOCK.sub(lambda m: m.group(1) + fmt(m.group(2)) + m.group(3), text)
    if new != text:
        p.write_text(new, encoding="utf-8", newline="\n")
        print(f"formatted {name}")

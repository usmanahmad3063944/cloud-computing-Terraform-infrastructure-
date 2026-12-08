"""Replace <!--OUT:name--> markers in a chapter with real command output.

Instructor tool. The snippets file holds sections:
    === name
    <text>
A section whose text starts with "TEXT:" is inserted as plain text; anything else goes in a ``` block.
Usage:  python -I fill_outputs.py <chapter.md> <snippets.txt>
"""
import sys
from pathlib import Path

chapter, snippets = Path(sys.argv[1]), Path(sys.argv[2]).read_text(encoding="utf-8")
parts = {}
for sec in snippets.split("\n=== ")[0:]:
    sec = sec.removeprefix("=== ")
    name, _, body = sec.partition("\n")
    parts[name.strip()] = body.strip("\n")

text = chapter.read_text(encoding="utf-8")
for name, body in parts.items():
    marker = f"<!--OUT:{name}-->"
    if marker not in text:
        raise SystemExit(f"marker {marker} not found")
    out = body[5:].strip() if body.startswith("TEXT:") else f"```\n{body}\n```"
    text = text.replace(marker, out)
left = [l for l in text.splitlines() if "<!--OUT:" in l]
chapter.write_text(text, encoding="utf-8", newline="\n")
print("filled", len(parts), "markers; left:", left)

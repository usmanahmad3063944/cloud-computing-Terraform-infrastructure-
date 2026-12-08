"""Build a student's lab folder from the Part 2 chapters, exactly as a student would type it.

Instructor tool, used to check that the guide's code works. Students never run it.

Every code block a student must type is announced on the line before it:
    **New file** `modules/network/main.tf`:        -> create (or overwrite) the file
    **Add to** `envs/local/main.tf`:               -> append the block to the file
    **Replace** in `envs/local/main.tf`:           -> replace the top-level block that starts with
                                                      the same first line (up to its closing "}")
Paths are relative to labs/todo-app.

Usage:  python -I extract_code.py <target folder> <chapter.md> [<chapter.md> ...]
"""
import re
import sys
from pathlib import Path

MARK = re.compile(r"^\*\*(New file|Add to|Replace)\*\* (?:in )?`([^`]+)`")


def blocks(md: str):
    lines = md.splitlines()
    i = 0
    while i < len(lines):
        m = MARK.match(lines[i])
        if m:
            j = i + 1
            while not lines[j].startswith("```"):
                j += 1
            k = j + 1
            while not lines[k].startswith("```"):
                k += 1
            yield m.group(1), m.group(2), "\n".join(lines[j + 1:k]) + "\n"
            i = k
        i += 1


def replace_block(text: str, new: str, path: str) -> str:
    first = new.splitlines()[0]
    lines = text.splitlines()
    start = next((n for n, line in enumerate(lines) if line == first), None)
    if start is None:
        raise SystemExit(f"Replace: '{first}' not found in {path}")
    end = next(n for n in range(start + 1, len(lines)) if lines[n] == "}")
    return "\n".join(lines[:start] + new.rstrip("\n").splitlines() + lines[end + 1:]) + "\n"


def main():
    target = Path(sys.argv[1])
    for chapter in sys.argv[2:]:
        for action, rel, code in blocks(Path(chapter).read_text(encoding="utf-8")):
            path = target / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            if action == "New file":
                path.write_text(code, encoding="utf-8", newline="\n")
            elif action == "Add to":
                old = path.read_text(encoding="utf-8") if path.exists() else ""
                sep = "" if not old or old.endswith("\n\n") else "\n"
                path.write_text(old + sep + code, encoding="utf-8", newline="\n")
            else:
                path.write_text(replace_block(path.read_text(encoding="utf-8"), code, rel), encoding="utf-8", newline="\n")
            print(f"{action:9} {rel}")


if __name__ == "__main__":
    main()

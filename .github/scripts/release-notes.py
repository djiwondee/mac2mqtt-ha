#!/usr/bin/env python3
"""Release notes for one version from CHANGELOG.md.

A beta (version with a pre-release part, such as v2.2.0-beta.1 or the older 1.1b2) gets its own section. A final release (1.1) also
collects every beta of the same version (1.1b, 1.1b2, ...), so its notes list everything that
changed since the last final release. Entries are merged by their group (**New**, **Changed**,
**Fixed**, **Please note**), oldest first, so the large features of the first beta lead and the
final release's own section comes last.

Usage: release-notes.py VERSION [CHANGELOG.md]  -> prints Markdown, exit 1 if nothing was found
"""
import re
import sys

version = sys.argv[1]
path = sys.argv[2] if len(sys.argv) > 2 else "CHANGELOG.md"

sections, current = [], None
for line in open(path, encoding="utf-8").read().splitlines():
    match = re.match(r"^## (\S+)\s*$", line)
    if match:
        current = (match.group(1), [])
        sections.append(current)
    elif line.startswith("# "):
        current = None
    elif current is not None:
        current[1].append(line)

def belongs(name):
    if name == version:
        return True
    is_final = not re.search(r"[A-Za-z]", version.lstrip("vV"))
    # 1.1 takes 1.1b, 1.1b2, 1.1-beta.3, but not 1.10 or 1.1.1; v2.2.0 takes v2.2.0-beta.1
    return is_final and re.fullmatch(re.escape(version) + r"[-.]?[A-Za-z][A-Za-z0-9.]*", name) is not None

wanted = [lines for name, lines in sections if belongs(name)]
if not any(l.strip() for lines in wanted for l in lines):
    sys.exit(1)
if len(wanted) == 1:
    print("\n".join(wanted[0]).strip())
    sys.exit(0)

intro, groups, order = [], {}, []
# CHANGELOG.md lists the newest version first; the notes read from the first beta onwards.
for lines in reversed(wanted):
    group = None
    for line in lines:
        header = re.fullmatch(r"\*\*([^*]+)\*\*\s*", line.strip())
        if header:
            group = header.group(1)
            if group not in groups:
                groups[group] = []
                order.append(group)
        elif line.strip():
            (groups[group] if group else intro).append(line)

out = []
if intro:
    out += intro + [""]
preferred = ["New", "Changed", "Fixed", "Please note"]
order.sort(key=lambda g: preferred.index(g) if g in preferred else len(preferred))
for group in order:
    out += [f"**{group}**"] + groups[group] + [""]
print("\n".join(out).strip())

#!/usr/bin/env python3
"""Check static localization keys without reading user data or external files."""
import json
from pathlib import Path
import re

root = Path(__file__).resolve().parent.parent
definition = (root / "Sources/YerAcCore/Localization.swift").read_text()
literal = r'"(?:\\.|[^"\\])*"'
keys = {json.loads(m.group(1)) for m in re.finditer(r'(' + literal + r')\s*:', definition)}
missing = []
for file in (root / "Sources").rglob("*.swift"):
    if file.name == "Localization.swift":
        continue
    for match in re.finditer(r'\bL\(\s*(' + literal + r')', file.read_text()):
        key = json.loads(match.group(1))
        if key not in keys:
            missing.append(f"{file.relative_to(root)}: {key}")
if missing:
    raise SystemExit("Missing translations:\n" + "\n".join(missing))
print(f"Localization keys verified: {len(keys)}")

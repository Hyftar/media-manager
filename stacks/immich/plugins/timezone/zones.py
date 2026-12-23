"""Print the tz database as a JavaScript constant, for index.js.

The plugin runtime (QuickJS) has no time zone data. Usage: zones.py <zoneinfo>

ZONES.names maps a zone to an index in ZONES.data, whose entries are
[transitions, offsets]: offsets[i] (minutes) applies before transitions[i]
(Unix seconds), and the last one after every transition.
"""

import json
import struct
import sys
from pathlib import Path


def parse(raw):
    def header(at):
        return struct.unpack(">6l", raw[at + 20 : at + 44])

    isut, isstd, leap, times, types, chars = header(0)
    at = 44 + times * 5 + types * 6 + chars + leap * 8 + isstd + isut
    times, types = header(at)[3:5]
    at += 44

    transitions = struct.unpack(f">{times}q", raw[at : at + times * 8])
    at += times * 8
    indexes = raw[at : at + times]
    at += times
    offsets = [
        round(struct.unpack(">l", raw[at + i * 6 : at + i * 6 + 4])[0] / 60)
        for i in range(types)
    ]

    result = ([], [offsets[0]])
    for transition, index in zip(transitions, indexes):
        if offsets[index] != result[1][-1]:
            result[0].append(transition)
            result[1].append(offsets[index])
    return result


root = Path(sys.argv[1])
names, data = {}, []
for path in sorted(root.rglob("*")):
    name = path.relative_to(root)
    if not path.is_file() or name.parts[0] in ("posix", "right"):
        continue
    raw = path.read_bytes()
    if raw[:4] != b"TZif":
        continue
    zone = parse(raw)
    if zone not in data:
        data.append(zone)
    names[str(name)] = data.index(zone)

print("const ZONES =", json.dumps({"names": names, "data": data}, separators=(",", ":")), ";")

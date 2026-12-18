#!/usr/bin/env python3
"""Prune an avrdude.conf down to what QMK Toolbox can actually use.

The app passes -p only part names from common/mcu-list.txt (11 ATmega/
AT90USB parts) and -c only usbasp/usbtiny/avr109/avrisp, so a conf limited
to those parts (plus their inherited ancestors) and programmers behaves
identically for every code path in the app while being ~12x smaller.

Usage:
    scripts/prune-avrdude-conf.py <full-avrdude.conf> <pruned-avrdude.conf>

avrdude resolves -p against both the part id and the part description
(case-insensitive), so matching uses id or desc, not just the entry name.
"""

import os
import re
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MCU_LIST = os.path.join(REPO, "common", "mcu-list.txt")
PROGRAMMERS = {"usbasp", "usbtiny", "avr109", "avrisp"}

ENTRY_HEAD = re.compile(r'(?m)^(part|programmer)(?: parent "([^"]+)")? # (\S+)')


def field(entry, name):
    m = re.search(r'(?m)^\s*%s\s*=\s*"([^"]*)"' % name, entry)
    return m.group(1) if m else None


def norm(s):
    return s.lower().replace(" ", "") if s else ""


def main(argv):
    if len(argv) != 3:
        sys.exit(__doc__)
    src, dst = argv[1], argv[2]
    conf = open(src).read()

    with open(MCU_LIST) as f:
        wanted = {ln.split(":", 1)[0].strip() for ln in f if ln.strip()}

    lines = conf.splitlines(keepends=True)
    first = next(i for i, ln in enumerate(lines)
                 if re.match(r"^(part|programmer)\b", ln))
    prelude = "".join(lines[:first])

    entries, cur = [], []
    for ln in lines[first:]:
        cur.append(ln)
        if ln.rstrip("\n") == ";":
            entries.append("".join(cur))
            cur = []
    tail = "".join(cur)

    def kind(entry):
        m = ENTRY_HEAD.search(entry)
        return (m.group(1), m.group(3), m.group(2)) if m else (None, None, None)

    by_key, name_of = {}, {}
    for e in entries:
        t, n, par = kind(e)
        if not t or not n:
            continue
        name_of[n] = par
        for v in (field(e, "id"), field(e, "desc")):
            if v:
                by_key.setdefault(norm(v), n)

    keep = set()

    def add(name, depth=0):
        if not name or name in keep or depth > 30:
            return
        keep.add(name)
        add(name_of.get(name), depth + 1)

    missing = []
    for w in sorted(wanted):
        n = by_key.get(norm(w))
        if n:
            add(n)
        else:
            missing.append(w)
    if missing:
        sys.exit("error: no conf part matches: %s" % ", ".join(missing))

    kept = []
    for e in entries:
        t, n, _ = kind(e)
        if t == "programmer" and n in PROGRAMMERS:
            kept.append(e)
        elif t == "part" and n in keep:
            kept.append(e)

    with open(dst, "w") as f:
        f.write(prelude + "".join(kept) + tail)
    print("kept %d entries (%d parts incl. ancestors + %d programmers); "
          "%d -> %d bytes" % (len(kept), len(keep), len(PROGRAMMERS),
                              len(conf), len(prelude) + sum(map(len, kept)) + len(tail)))


if __name__ == "__main__":
    main(sys.argv)
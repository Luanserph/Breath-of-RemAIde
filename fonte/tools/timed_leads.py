"""Collect port/src/qol/timed_leads.txt from the logs of scripted battles.

Run battles with an autoplay script (BOF4_AUTO; `battle AREA 0` and `pulse on`):
every blow whose timing was not known is logged as a TEMPO line.

    python tools/timed_leads.py log.txt ... > port/src/qol/timed_leads.txt
"""
import re
import sys

leads = {}
for path in sys.argv[1:]:
    for line in open(path, encoding="latin1"):
        m = re.match(r"TEMPO ([0-9a-f]{16})((?: \d+)+) # ?([\x20-\x7e]{0,8})", line.replace("\0", " "))
        if m:
            leads.setdefault(m[1], (m[2], m[3].strip()))
print("# When each blow lands: its key, and the game frames (30 a second) from the")
print("# start of the action to each hit. Collected by tools/timed_leads.py.")
for key, (hits, name) in sorted(leads.items()):
    print(f"{key}{hits} # {name}")

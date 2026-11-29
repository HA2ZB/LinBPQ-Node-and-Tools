#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 || ! "$1" =~ ^[1-9][0-9]*$ ]]; then
    echo "Usage: nodelog.sh HOURS [-a]"
    exit 1
fi

if [[ $# -eq 2 && "$2" != "-a" ]]; then
    echo "Unknown option: $2"
    exit 1
fi

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
exec python3 -I -B - "$script_dir" "$@" <<'PYTHON'
import sys
import re
from datetime import datetime, timedelta, timezone

sys.path.insert(0, sys.argv[1])
from bpq_config import base_callsign, log_directory

try:
    hours = int(sys.argv[2])
    alien = "-a" in sys.argv[3:]
    cutoff = datetime.now(timezone.utc) - timedelta(hours=hours)
    logdir = log_directory()
    own = re.compile(rf"^{re.escape(base_callsign())}(?:-\d+)?$", re.I)
except (OSError, ValueError, OverflowError) as error:
    sys.exit(f"nodelog.sh: {error}")

events = []

for path in sorted(logdir.glob("NodeDebuglog_*.log")):
    try:
        day = datetime.strptime(
            path.stem.split("_")[-1], "%y%m%d"
        ).date()
    except ValueError:
        continue

    active = None

    for line in path.read_text(errors="replace").splitlines():
        m = re.match(r"^(\d{2}:\d{2}:\d{2}) (.*)$", line)
        if not m:
            continue

        stamp = datetime.fromisoformat(
            f"{day}T{m[1]}"
        ).replace(tzinfo=timezone.utc)

        msg = m[2]
        fields = msg.split()

        if msg.startswith("CONNECTED ") and len(fields) >= 3:
            src, dst = fields[1:3]
            active = (src, dst)
            if stamp >= cutoff and not (alien and own.fullmatch(src)):
                events.append((stamp, "HF", src, dst, "CONNECTED"))

        elif msg.strip() == "DISCONNECTED" and active:
            src, dst = active
            if stamp >= cutoff and not (alien and own.fullmatch(src)):
                events.append((stamp, "HF", src, dst, "DISCONNECTED"))
            active = None

        elif msg.startswith("KISS Session Stats Port "):
            if len(fields) < 8:
                continue
            port, src, dst, duration = fields[4:8]

            if alien and own.fullmatch(src) and own.fullmatch(dst):
                continue

            if stamp >= cutoff:
                events.append((
                    stamp, f"P{port}", src, dst,
                    f"SESSION END ({duration}s)"
                ))

print(f"Node connection log - last {hours} hours")
print(f"Filter: {'Alien calls only' if alien else 'All calls'}")
print()
print(f"{'DATE / TIME (UTC)':19} {'PORT':5} "
      f"{'FROM':10} {'TO':10} EVENT")
print("-" * 75)

for stamp, port, src, dst, event in sorted(events):
    print(f"{stamp:%Y-%m-%d %H:%M:%S} {port:5} "
          f"{src:10} {dst:10} {event}")

if not events:
    print("No matching events.")
PYTHON

#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "Usage: sudo bash qsy.sh FREQUENCY_KHZ (e.g. 3615)" >&2
    exit 2
fi

if [[ $EUID -ne 0 ]]; then
    echo "Run with sudo: sudo bash qsy.sh $1" >&2
    exit 2
fi

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
exec python3 -I -B - "$1" "$script_dir" <<'PYTHON'
import fcntl
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile
from decimal import Decimal

sys.path.insert(0, sys.argv[2])
from bpq_config import config_path

def update_config(original, khz):
    display = f"{khz:,f}".encode("ascii")
    mhz = format(khz / 1000, ".6f").rstrip("0").rstrip(".").encode("ascii")

    updated, comments = re.subn(
        rb"(?im)^([ \t]*MAPCOMMENT[ \t]*=[ \t]*Mercury HF BBS[ \t]+)[0-9][0-9.,]*(?=[ \t]+kHz\b)",
        lambda match: match[1] + display,
        original,
    )
    ports = list(re.finditer(rb"(?ims)^[ \t]*PORT[ \t]*\r?$\n.*?^[ \t]*ENDPORT[ \t]*\r?$", updated))
    targets = [
        port for port in ports
        if re.search(rb"(?im)^[ \t]*PORTNUM[ \t]*=[ \t]*1[ \t]*(?:;[^\r\n]*)?\r?$", port[0])
    ]
    if comments != 1 or len(targets) != 1:
        raise ValueError("Expected exactly one Mercury HF BBS MAPCOMMENT and one PORTNUM=1 block.")

    port = targets[0]
    new_port, entries = re.subn(
        rb"(?im)^([ \t]*M0LTEMapInfo[ \t]*=[ \t]*RF[ \t]*,[ \t]*)[0-9]+(?:\.[0-9]+)?(?=[ \t]*,[ \t]*Mercury[ \t]*,)",
        lambda match: match[1] + mhz,
        port[0],
    )
    if entries != 1:
        raise ValueError("Expected exactly one RF/Mercury M0LTEMapInfo in port 1.")
    return updated[:port.start()] + new_port + updated[port.end():]


def atomic_write(path, content, metadata):
    fd, name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as stream:
            os.fchown(stream.fileno(), metadata.st_uid, metadata.st_gid)
            os.fchmod(stream.fileno(), stat.S_IMODE(metadata.st_mode))
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(name, path)
    finally:
        Path(name).unlink(missing_ok=True)


RECOMMENDED_SEGMENTS_KHZ = (
    (3600, 3620),
    (7050, 7060),
    (14101, 14125),
    (21110, 21120),
    (28300, 29300),
)


def validate_frequency(raw):
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]{1,3})?", raw):
        raise ValueError("Enter a numeric frequency in kHz (e.g. 3615 or 7055.2).")

    khz = Decimal(raw).normalize()
    if not 3600 <= khz <= 29300:
        raise ValueError("Frequency outside the allowed range of 3600-29300 kHz.")

    if not any(low <= khz <= high for low, high in RECOMMENDED_SEGMENTS_KHZ):
        # Standard input carries this script, so read the answer from the terminal.
        try:
            with open("/dev/tty", encoding="utf-8") as terminal:
                print("Out of recommended segments, are you sure (y/n)?", end=" ", file=sys.stderr, flush=True)
                answer = terminal.readline().strip().lower()
        except OSError as error:
            raise ValueError("An interactive terminal is required to confirm this frequency.") from error
        if answer != "y":
            raise ValueError("Aborted. Frequency change not confirmed.")

    return khz


def main():
    khz = validate_frequency(sys.argv[1])

    # Preserve any symlink used by the installed configuration.
    config = config_path()
    with open("/run/lock/linbpq-qsy.lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        original = config.read_bytes()
        updated = update_config(original, khz)
        backup = config.with_name(config.name + ".qsy.bak")
        if updated != original:
            metadata = config.stat()
            atomic_write(backup, original, metadata)
            atomic_write(config, updated, metadata)
            print(f"Configuration updated to {khz:f} kHz. Backup: {backup}", flush=True)
        try:
            subprocess.run(["systemctl", "restart", "linbpq.service"], check=True)
            subprocess.run(["systemctl", "is-active", "linbpq.service"], check=True)
        except (OSError, subprocess.CalledProcessError) as error:
            sys.exit(
                f"qsy.sh: Configuration is set to {khz:f} kHz in {config}. "
                f"Automatic restart failed: {error}\nRestart BPQ manually."
            )


try:
    main()
except (OSError, ValueError) as error:
    sys.exit(f"qsy.sh: {error}")
PYTHON

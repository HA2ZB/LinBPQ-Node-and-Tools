"""Shared BPQ configuration lookup. Run directly to print NODECALL without SSID."""

from configparser import ConfigParser, Error
from pathlib import Path
import re
import sys


def setting_path(key, fallback=None):
    settings_path = Path(__file__).resolve().with_name("bpq-tools.ini")
    settings = ConfigParser(interpolation=None)
    try:
        with settings_path.open(encoding="utf-8-sig") as stream:
            settings.read_file(stream)
        value = settings.get("bpq", key, fallback=fallback)
    except Error as error:
        raise ValueError(f"{settings_path}: {error}") from error
    if value is None or not value.strip():
        raise ValueError(f"{settings_path}: set [bpq] {key} to a path.")

    return (settings_path.parent / value.strip()).resolve(strict=True)


def config_path():
    path = setting_path("config")
    if not path.is_file():
        raise ValueError(f"{path}: expected a BPQ configuration file.")
    return path


def log_directory():
    path = setting_path("log_dir", fallback="/opt/oarc/bpq/logs")
    if not path.is_dir():
        raise ValueError(f"{path}: expected a BPQ log directory.")
    return path


def base_callsign():
    path = config_path()
    # Match ASCII directives without depending on the encoding of the rest of BPQ's cfg.
    content = path.read_bytes()
    if content.startswith(b"\xef\xbb\xbf"):
        content = content[3:]
    values = re.findall(rb"(?im)^[ \t]*NODECALL[ \t]*=([^\r\n;]*)", content)
    if len(values) != 1:
        raise ValueError(f"{path}: expected exactly one NODECALL directive.")
    match = re.fullmatch(rb"([A-Z0-9]{1,6})(?:-(?:[0-9]|1[0-5]))?", values[0].strip(), re.I)
    if match is None:
        raise ValueError(f"{path}: invalid NODECALL.")
    return match[1].decode("ascii").upper()


if __name__ == "__main__":
    try:
        print(base_callsign())
    except (OSError, ValueError) as error:
        sys.exit(f"bpq_config.py: {error}")

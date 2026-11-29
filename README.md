# LinBPQ Node and Tools

This repository collects software and hardware experiments for a simple LinBPQ node.
The reference setup is HA2ZB-5, a Mercury HF node running on a Raspberry Pi 3B with Debian 13.

## Setup

The scripts use Bash and Python 3.8 or later with the standard library. Keep the four files in [source/](source/) together.

| File | Purpose |
| --- | --- |
| [nodelog.sh](source/nodelog.sh) | Summarizes recent node connections from the BPQ debug logs |
| [qsy.sh](source/qsy.sh) | Updates the advertised HF frequency and attempts to restart LinBPQ |
| [bpq-tools.ini](source/bpq-tools.ini) | Sets the local configuration and log paths |
| [bpq_config.py](source/bpq_config.py) | Reads the INI and extracts the base callsign from `NODECALL` |

Edit `source/bpq-tools.ini` for your installation. The included values match the reference setup.

```ini
[bpq]
config = /etc/bpq32.cfg
log_dir = /opt/oarc/bpq/logs
```

Use absolute paths or paths relative to the INI file. Enter paths without quotes.

## nodelog.sh

Reads daily `NodeDebuglog_YYMMDD.log` files and prints HF connect and disconnect events and KISS session summaries in chronological order (UTC). It requires read access to the configured BPQ configuration and logs.

Run from the repository root.

```bash
bash source/nodelog.sh 24
bash source/nodelog.sh 36 -a
```

The first argument is a positive integer giving the number of hours to look back. The optional `-a` hides HF events whose logged source matches the local callsign and KISS sessions where both endpoints match it. The script reads the local callsign from `NODECALL` in the BPQ configuration and ignores SSIDs when comparing callsigns.

## qsy.sh

For experimental nodes that change frequency often, this tool updates the advertised frequency in the BPQ configuration for the [G8BPQ node map](http://vps1.g8bpq.net/) and the [UK Packet Radio node map](https://nodes.ukpacketradio.network/maps/packet). Set the radio frequency separately.

The script expects one `MAPCOMMENT` starting with `Mercury HF BBS` followed by a frequency in kHz.

```ini
MAPCOMMENT=Mercury HF BBS 3,615 kHz
```

It also expects one `RF`/`Mercury` entry in the `PORTNUM=1` block. The frequency in that entry is in MHz.

```ini
PORTNUM=1
M0LTEMapInfo=RF,3.615,Mercury,0,0,Access
```

Run on Linux from the repository root.

```bash
sudo bash source/qsy.sh 7051
```

The argument is in kHz and accepts up to three decimal places. The script accepts 3600–29300 kHz and asks for confirmation outside its preset ranges of 3600–3620, 7050–7060, 14101–14125, 21110–21120, and 28300–29300 kHz.

When the file changes, the script saves the previous configuration next to it by appending `.qsy.bak` to the CFG filename. It then attempts to restart `linbpq.service` with systemd. If that fails after the configuration is ready, it prints **Restart BPQ manually.** and exits with a nonzero status. The current script is Linux-only.

## License

Licensed under the **GNU Affero General Public License v3.0 (AGPL-3.0)**. See [LICENSE](LICENSE) for details.

This is an independent project built around LinBPQ. It was developed by the author with iterative assistance from AI-based coding tools.
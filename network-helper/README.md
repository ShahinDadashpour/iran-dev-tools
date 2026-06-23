# Network Helper

Switches and benchmarks DNS providers, manages Iranian APT mirrors, and tests real connectivity — all from one interactive menu. Picks the best working option automatically instead of making you guess.

## Usage

Run directly:
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/network-helper/iran-network-helper.sh | sudo bash
```

Or download and review first:
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/network-helper/iran-network-helper.sh -o iran-network-helper.sh
sudo bash iran-network-helper.sh
```

## Features

- **17 DNS providers** across 4 groups: Anti-Sanction, ISP, National/Other, International
- **Benchmark mode** — tests resolve time and real reachability (not just "does it respond") against default or custom domains, flags slow/unreachable providers, and recommends + offers to apply the best one
- **APT mirror switching** for Debian/Ubuntu — ArvanCloud, Liara, IranServer, Amin IDC, Parspack, Runflare — with automatic codename detection and deb822/classic sources.list support
- **Connectivity test** — distinguishes FILTERED (blocked before reaching the site) from REFUSED (site rejects your IP), so you know whether a DNS change can actually help
- Full restore options for both DNS and APT, backed up automatically before any change
- Works correctly even when run via `curl | sudo bash` (reads input from `/dev/tty`)

## Requirements

- Root or `sudo`
- `dig` is installed automatically if missing (used for accurate DNS benchmarking)

## Menu

1. Set DNS provider
2. Restore DNS
3. Switch APT mirror
4. Restore APT sources
5. Test connectivity
6. Benchmark DNS
7. Exit

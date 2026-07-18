# Pkg Pack

Bundles packages on a connected machine so you can install them on an offline one — for air-gapped or heavily-filtered servers that can't reach the package repos themselves. It packs **APT packages** (with their entire recursive dependency tree, so the target needs nothing pre-downloaded), **Docker images** (`docker save`/`load`), and **Docker Engine itself** (the five packages from download.docker.com) into a single self-contained `.tar.gz`. Each bundle carries a manifest recording the source distro, release, and architecture; unpacking checks it against the target and warns before installing on a mismatch. Packing is read-only; unpacking uses `sudo` only for `dpkg -i`, and Docker commands fall back to `sudo` automatically when the daemon needs it.

## Usage

Run directly:
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/pkg-pack/pkg-pack.sh | bash
```

Or download and review the script first:
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/pkg-pack/pkg-pack.sh -o pkg-pack.sh
bash pkg-pack.sh
```

Run it on the **connected** machine to pack, move the resulting `.tar.gz` to the **offline** machine (USB, scp, etc.), and run it there to unpack.

## What it covers

| Target | Pack (connected machine) | Unpack (offline machine) | Bundle carries |
|---|---|---|---|
| APT | `apt-cache depends --recurse` → fetch the full tree into the bundle (see below) | `sudo dpkg -i *.deb` (re-run hint if ordering errors) | source distro + release + arch, `.deb` count |
| Docker images | `docker pull` (if not already local) → `docker save` | `docker load` | source arch, image list |
| Docker Engine | newest `containerd.io`, `docker-ce`, `docker-ce-cli`, `docker-buildx-plugin`, `docker-compose-plugin` straight from download.docker.com | `sudo dpkg -i *.deb`, or `dnf`/`yum`/`rpm` for an rpm bundle | target distro + release + arch, package type |

The full APT tree — including packages already installed on the packing machine — is bundled on purpose, so the target needs nothing pre-installed. For each package that's installed here, two local-reuse methods are tried before touching the network, in order:
1. A matching `.deb` (same version and architecture) still sitting in APT's own cache (`/var/cache/apt/archives`) from when it was installed.
2. Rebuilt directly from the installed files with `dpkg-repack`, if that's installed — this is the one that matters most in practice, since most installed packages (base-image packages, anything after `apt-get clean`) were never cached in the first place.

Only if neither applies does it fall back to `apt-get download`. If any downloads fail, you're offered a retry before the bundle is created; declining continues without the missing packages after a final confirmation. Bundles are written to your home directory as `pkg-pack-apt-<timestamp>.tar.gz` / `pkg-pack-docker-<timestamp>.tar.gz`.

### Docker Engine target

The other two targets read this machine's package manager, so they can only pack for a target that matches it. The Docker Engine target talks to download.docker.com directly instead, which means it can pack for a **distro, release and architecture other than your own** — useful when the offline box runs Debian and you're on Ubuntu, or it's arm64 and you're not. Pick auto-detect (this machine) or choose manually; the codename and version lists are fetched live from download.docker.com, so they're never a stale hard-coded list. Ubuntu and Debian codenames are shown with their release number (`noble (24.04)`) for recognition.

All five packages are required — Docker won't install without them — so if any fail to download after the retry prompt, no bundle is written rather than a broken one.

## Menu

1. Pack APT packages — connected machine
2. Pack Docker images — connected machine
3. Pack Docker Engine packages — connected machine; can target another distro/arch
4. Unpack a bundle — offline machine
5. Inspect a bundle — show its manifest without installing anything
- `t` Test source reachability — probes the Docker registry, download.docker.com, and each APT mirror in your `sources.list(.d)`, so you can confirm the packing machine can actually download before you start
0. Exit

## Notes

- **Linux-only, `.sh` only.** APT packing needs a Debian/Ubuntu system; the offline target for an APT bundle must also be Debian/Ubuntu. Docker image packing needs Docker installed on both ends. Docker Engine packing needs neither — it only needs `curl`, since it bypasses the local package manager.
- **Match the target.** A `.deb` built for `amd64`/Ubuntu 24.04 won't cleanly install on `arm64` or a different release. Unpack compares the manifest against the target and asks before proceeding on a mismatch — heed it. Docker images likewise are architecture-specific.
- **Packing is read-only** — it only downloads into a temp staging dir and tars it up; it changes nothing on the packing machine. Unpacking is what installs.
- **Requirements, packing machine:** `tar` always, plus `apt-get`/`apt-cache`/`dpkg` for the APT target and `docker` for the Docker target (`curl` only for the `t` reachability test). The relevant target is skipped with a notice if its tools aren't present.
- **Requirements, offline machine:** far less — `tar`, `sudo`, and `dpkg` for an APT or deb Docker Engine bundle (`dnf`/`yum`/`rpm` for an rpm one), or `docker` for a Docker image bundle, plus the coreutils every system already has. No `apt-get`, no `curl`, no network: the bundle carries every `.deb`, so `dpkg` alone does the install. A stock minimal Debian/Ubuntu already qualifies with nothing pre-installed, which is the whole point.
- **`dpkg-repack` + `fakeroot` are optional but recommended** for APT packing — `sudo apt-get install dpkg-repack fakeroot` on the packing machine (a one-time, small install). Both are needed together: `dpkg-repack` does the actual rebuild, and `fakeroot` is what lets it do that as your regular user — a `.deb`'s files need to be recorded as owned by `root:root`, and `dpkg-repack` refuses to run as a non-root user without `fakeroot` to fake that ownership (real root would also work, but this tool is meant to run per-user, no root). Without both, the tool prints a one-line reminder every APT pack run and any installed-but-uncached package falls straight through to a real download, which is the "why did it re-download 30 packages I already have installed" case.
- **Failed downloads/pulls** — both APT downloads and Docker pulls offer a retry prompt before the bundle is finalized. For APT, failures are usually stale package lists (a 404 on a superseded version) — run `sudo apt-get update` in another terminal, then retry. You can retry as many times as you like; declining continues without the missing package(s) (after confirming) or you can abort entirely.
- **The local-cache reuse** only helps if APT still has the `.deb` around — if the cache was cleared (`apt-get clean`, or a container image that never keeps it), the `dpkg-repack` fallback (above) is what actually saves the download in that case. Docker images already pulled locally are always reused (`docker image inspect` first), no cache to go stale there.
- **`dpkg -i` ordering errors** on unpack are normal for a large tree; the tool prints the exact command to re-run (a second `dpkg -i *.deb` pass resolves ordering without touching the network, keeping the install fully offline).

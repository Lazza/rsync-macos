# rsync-macos

Build recipe that produces a **GPL-3 compliant**, **universal** (Intel + Apple Silicon) macOS binary of [upstream rsync](https://github.com/RsyncProject/rsync) — without maintaining a fork.

## What this is

| This repo | Upstream rsync |
| --- | --- |
| Build scripts + GitHub Actions | The actual rsync source |
| Pins an official release tarball by version + SHA-256 | GPL-3.0-or-later |

Binaries are published as **GitHub Release assets**. Other projects should download those assets (with checksums), not submodule this repository for the binary.

## Compatibility

| Architecture | Minimum macOS |
| --- | --- |
| `x86_64` (Intel) | **10.13** High Sierra |
| `arm64` (Apple Silicon) | **11.0** Big Sur |

Older targets (10.10–10.12) are not supported by current Xcode / GitHub-hosted runners.

## Feature set

This build intentionally **skips optional third-party libraries** so the binary only needs macOS system libraries:

- disabled: OpenSSL, xxHash, zstd, lz4, libidn2
- included: rsync’s bundled zlib and popt

That is enough for local HFS+/APFS copies and normal remote sync. Use flags such as `-aNHAX` when you need creation times, ACLs, and extended attributes preserved.

## How to build a release

**Automatic:** the `Check upstream rsync` workflow runs daily. When
[RsyncProject/rsync](https://github.com/RsyncProject/rsync) publishes a new
stable release that this repo does not already have, it updates `versions.env`,
commits, tags `x.y.z`, and dispatches the same **Build macOS rsync** workflow
used for manual releases (same artifacts and release notes). If that build
fails, the next daily run retries until the GitHub Release exists.

**Manual:**

1. Update `versions.env` if you are targeting a new upstream version.
2. On GitHub: **Actions → Build macOS rsync → Run workflow**.
3. The workflow builds on `macos-15`, lipos a universal binary, and (by default) creates a release tagged with the upstream version (example: `3.5.2`).

Each release attaches:

- `rsync-VERSION-macos-universal.tar.gz` — binary + `COPYING` + notes  
- `rsync-VERSION-macos-source.tar.gz` — upstream tarball + this recipe  
- `SHA256SUMS`

### Local build (on a Mac)

```bash
./scripts/build-macos.sh
```

Outputs land in `dist/`.

## Consuming the binary from another project

Point at a **Release asset URL**, not a git tag content:

```bash
VER=3.5.2
curl -fsSL -H "Accept: application/octet-stream" -O \
  "https://github.com/Lazza/rsync-macos/releases/download/${VER}/rsync-${VER}-macos-universal.tar.gz"
curl -fsSL -H "Accept: application/octet-stream" -O \
  "https://github.com/Lazza/rsync-macos/releases/download/${VER}/SHA256SUMS"
shasum -a 256 -c SHA256SUMS --ignore-missing
```

In CI, `gh release download "${VER}" -p 'rsync-*-macos-universal.tar.gz'` works the same way.

## License

This repository and the shipped rsync builds are licensed under the **GNU General Public License version 3 or later**, same as upstream rsync. See `LICENSE`.

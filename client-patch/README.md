# RustDesk Android P2P fix (patched APK)

Until upstream fixes the Android client (see [docs/upstream/](../docs/upstream/README.md)),
WebRTC between two Android 11+ phones behind one router never connects: the app gathers no
LAN (host) ICE candidates. This directory turns the **official RustDesk 1.5.3 arm64 APK**
into a fixed copy, without rebuilding the app.

## What it changes

Only `lib/arm64-v8a/librustdesk.so`, 352 bytes of it: the bodies of the client's own
`getifaddrs()` (at `0x1bfd1d4`) and `freeifaddrs()` (at `0x1bfd1a8`) become stubs that
look up bionic's functions with `dlsym(RTLD_DEFAULT, …)` and jump to them. Bionic's
`getifaddrs()` (API 24+) works for apps targeting API 30+. Every caller in the library
calls these two functions directly, so nothing else needs to change.

`patch_librustdesk.py` only accepts the library whose SHA-256 it pins and checks the first
instruction of both functions before writing. How the offsets were found: the netlink
`socket(AF_NETLINK, SOCK_RAW|SOCK_CLOEXEC, NETLINK_ROUTE)` call in `llvm-objdump -d`
output, followed by dumps with `RTM_GETLINK` (0x12) and then `RTM_GETADDR` (0x16), matches
`src/platform/android_ifaddrs.c`; `freeifaddrs()` is the function right before it.

The APK also gets its own package name (`com.carriez.flutter_hbb.p2pfix`, label "RustDesk
P2P fix", debuggable) so it installs **beside** the official app, and is signed with a
local key. A re-signed APK cannot update the official app; installing it in place would
need the official one uninstalled, which deletes its settings and login.

## Fork build (preferred): the source fix, built by CI

The source fix is on [tribixbite/rustdesk `fix/android-webrtc-host-candidates`](https://github.com/tribixbite/rustdesk/tree/fix/android-webrtc-host-candidates)
(draft PR https://github.com/rustdesk/rustdesk/pull/17293). The fork-only branch `fork-ci/android-apk` adds a workflow
that runs upstream's own aarch64 Android build steps and uploads the APK as an artifact,
debug-signed and without releases. To install it beside the official app:

```sh
gh run download <run id> -R tribixbite/rustdesk -n rustdesk-1.5.3-aarch64-test.apk -D /tmp/ci
client-patch/clone.sh /tmp/ci/rustdesk-1.5.3-aarch64.apk   # -> build/<name>-p2pfix.apk
adb install -r --no-incremental client-patch/build/rustdesk-1.5.3-aarch64-p2pfix.apk
```

`clone.sh` uses the same package name and key as `build.sh`, so it updates an installed
binary-patched copy in place and keeps its settings. Verified 2026-11-27 (CI run
46012040234): the CI library imports `if_indextoname`/`ioctl`; on the Saga it offered a
`typ host` candidate and connected directly in about 1.0 s.

## Replacement build (same package as the official app)

Fork branch [`fork-ci/android-apk-release`](https://github.com/tribixbite/rustdesk/tree/fork-ci/android-apk-release)
is upstream master `1210eb2` (it includes rustdesk/rustdesk#17303, the Android interface
fix) with webrtc pinned to the throughput backport (tribixbite/webrtc `b06684b5`, proposed
as https://github.com/rustdesk-org/webrtc/pull/1). CI run 46235953446 built it. `resign.sh`
signs it with the local key and **keeps** the package name `com.carriez.flutter_hbb`:

```sh
gh run download 46235953446 -R tribixbite/rustdesk -n rustdesk-1.5.3-aarch64-test.apk -D build/ci-release
client-patch/resign.sh build/ci-release/rustdesk-1.5.3-aarch64.apk rustdesk-fork-1210eb2-b06684b5-aarch64.apk
```

Result (2026-11-29): `build/rustdesk-fork-1210eb2-b06684b5-aarch64.apk`, version 1.5.3
(code 2071), not debuggable, signer SHA-256 `c53e530a…b786`, library sha256 `d52a68c7…6d29`.

Because the key differs from the official one, Android will not install it over the
official app: uninstall the official app first (this deletes its ID, settings and login),
install, then import the server config again and log in. Afterwards the official app's
updates (Play Store, F-Droid, GitHub) cannot install over it either; update by building
again from the fork. Not yet installed on any phone.

## Build (binary patch of the release)

```sh
client-patch/build.sh        # -> client-patch/build/rustdesk-1.5.3-p2pfix.apk
```

It downloads the release APK (pinned by hash), runs the unit tests, patches the library,
and on Android (Termux) also runs `test/libtest.c`, which `dlopen`s the real library and
calls its `getifaddrs()` by address: the original fails with `Permission denied`, the
patched one returns the same addresses as bionic. Then it repacks, renames the package
(`CloneManifest.kt`, built with APKEditor), aligns and signs. `build/` holds the key and
outputs and is not committed.

## Install and set up on a phone

```sh
adb install --no-incremental client-patch/build/rustdesk-1.5.3-p2pfix.apk
```

Configure it like the official app (server, relay, API, key, Use WebSocket), or, since
the copy is debuggable, write `app_flutter/RustDesk2.toml` with `adb shell run-as
com.carriez.flutter_hbb.p2pfix`. Notes from testing:

- Android allows one screen capture at a time. Granting the copy screen capture stops
  the official app's capture (and vice versa); re-grant the one you want.
- The copy needs "display over other apps" before it starts its service
  (`adb shell appops set com.carriez.flutter_hbb.p2pfix SYSTEM_ALERT_WINDOW allow`).
- Only one side needs the fix: the patched phone offers a host candidate, the unpatched
  phone's checks reach it directly, and ICE learns the other address from them.

## Result (2026-11-27, two Sagas on one LAN, through this fork's Railway server)

| Session | Path | Detail |
|---|---|---|
| Control, official 1.5.0 → patched copy | **WebRTC direct** | `connected` 1.05–1.1 s after the offer; hbbr session closed after 0.4 s with 116 bytes; hbbs trace showed `typ host` from the copy |
| File transfer, 64 MB, run 1 | WebRTC direct | 16.2 s (about 4.1 MB/s), MD5 matched |
| File transfer, 64 MB, run 2 | WebRTC direct | 18.1 s, MD5 matched |
| File transfer, 64 MB, peer set to "Always connect via relay" | hbbr relay | 11.1 s (about 5.8 MB/s), 67.1 MB through hbbr, MD5 matched |
| Same pair, official app on both sides (before) | relay only | ICE `wait_connected timeout`, `typ srflx` only |

So the fix makes direct sessions work, and they keep file data off Railway, but on this
LAN a bulk transfer over the WebRTC data channel was about 1.5x **slower** than over the
relay.

## Why direct transfers are slower (profiled 2026-11-27)

Same 64 MB download, patched copy sending, official app receiving, Saga ↔ Saga on one
Wi-Fi (idle RTT about 20 ms):

| Path | Time | Sender CPU (`simpleperf`, cpu-clock) |
|---|---|---|
| WebRTC, default (no SCTP congestion control) | 15.1–18.1 s | about 16 s of CPU in a 12 s window: 1.3 cores |
| WebRTC, `allow-webrtc-congestion-control=Y` | 20.8 s | lower, but slower |
| hbbr relay (peer set to "Always connect via relay") | 10.0–11.1 s | 1.8 s of CPU for the whole transfer |

- About **11x more sender CPU per byte** over WebRTC. No single thread is pegged; the two
  busiest run about 35–47% each, which is one serial pipeline hopping between threads.
- Kernel time is 47% of the sender's CPU, and over half of that is threads parking and
  waking each other (futex via `syscall`, eventfd via `write`); 34% is one `sendto` per
  1191-byte SCTP packet (about 56,000 for 64 MB). Window and RTT are not the limit:
  1 MiB in flight at 20 ms allows about 50 MB/s. Turning congestion control on made it
  slower, so loss recovery is not the limit either.
- Cause: RustDesk pins webrtc-rs 0.13 (fork `rustdesk-org/webrtc@49c89bd`, for its Rust
  1.75 toolchain). Upstream webrtc-rs reworked exactly this hot path afterwards (coalesced
  wakeups and a dedicated reactor, webrtc#813; burst-read and one SACK per batch,
  webrtc#815 + rtc#124; zero-copy and hardware AES; UDP GSO/GRO, webrtc#820), reporting
  about 2x throughput at about half the CPU per byte
  (https://webrtc.rs/blog/2026/07/18/from-13-mbps-to-beating-pion.html).

### Backport (2026-11-27): tribixbite/webrtc `perf/datachannel-throughput`

Three changes on top of rustdesk-org/webrtc `49c89bd8`, in the same spirit as upstream's
webrtc#813 (remove per-message scheduler hops), adapted to the 0.13 code:

| Change | Where | What it removes |
|---|---|---|
| A | `sctp` write_loop | `spawn_blocking` per outbound packet just to marshal it |
| B | `dtls` `write()` | the writer-task round trip (two task wake-ups) per application-data record |
| C | `dtls` decrypted channel | capacity 1 → 64, so reader and consumer stop waking each other per record |

Measured with `examples/rd-throughput` (two peers in one process over loopback, detached
ordered channel, CC off, 64 KiB messages, 2 workers like RustDesk's `webrtc-io`, 128 MiB,
on this S25 Ultra under load, runs interleaved):

| Build | CPU per MB | Throughput |
|---|---|---|
| baseline `49c89bd8` | 116–187 ms (about 150) | 11–19 MB/s |
| A + B | 62–104 ms | 17–28 MB/s |
| A + B + C (pushed, `6e54ca66`) | 26–50 ms (about 40) | 38–74 MB/s |

A burst-read in SCTP's read_loop (upstream's webrtc#815 idea) measured within noise and
was dropped. dtls/sctp/data test suites pass; a Fable audit found no blocking bug, and its
two risks were addressed (send errors now count as packet loss, up to 32 in a row).
The RustDesk fork branch `fork-ci/android-apk-webrtc-perf` builds the APK against it (CI
run 46059751072, green with the pinned Rust 1.75; library sha256 `dfd8f648…`). Since
2026-11-27 15:10 that build is the copy installed on Saga .144.
#### On the phones (2026-11-27, 64 MB upload, copy on Saga .144 sends as controller,
official 1.5.0 on the Pixel 8 Pro receives, both on one Wi-Fi /24, same file each run)

| Build of the sending copy | Path | Time | Sender busy-thread CPU |
|---|---|---|---|
| PR fix only (webrtc-rs `49c89bd8`) | WebRTC direct | 12.85 s, 12.69 s | 44–46% |
| PR fix + backport (`6e54ca66`) | WebRTC direct | 4.88 s, 4.66 s | 17% |
| either (WebRTC off on the controller) | hbbr relay | 4.23 s | - |

The backport makes the direct path **about 2.7x faster** (≈13.7 MB/s against ≈5 MB/s) at
less than half the sender CPU, and brings it level with the relay, which on this network is
now limited by the same Wi-Fi. Each direct run was confirmed by hbbr (its racing relay
session closed after 0.7–0.9 s with 116 bytes), and every MD5 matched.

Note: `enable-webrtc` is a *local* option (`RustDesk_local.toml`); the copy only offered
WebRTC as a controller after it was switched on in its settings screen.
Proposed as draft https://github.com/rustdesk-org/webrtc/pull/1 (2026-11-29, head `6fe1e4f3`), after a second
review: the send-error counter was reverted (a send error ends the association, as upstream),
and comments document wire order, cancellation and panic containment.

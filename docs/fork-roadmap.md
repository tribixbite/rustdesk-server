# Fork roadmap

Working task list for this fork (tribixbite/rustdesk-server). The fork tracks
rustdesk/rustdesk-server daily. Everything it adds is either a new directory
(`api/`, `railway/`) or a small hook into upstream files, so merges stay clean.

## Done

- [x] Railway deployment of hbbs, hbbr and api from source (docs/railway.md)
- [x] Daily upstream merge → test → deploy (`.github/workflows/railway.yml`)
- [x] Dependabot (cargo, actions, docker) + security updates; CodeQL for Rust
      and Actions, also dispatched after each upstream merge
- [x] hbbs: peer registration over WebSocket (commit 845f7fa). Verified with the
      official Android client 1.5.3.
- [x] hbbs: WebRTC signalling relay (`src/webrtc_signal.rs`, `WEBRTC` switch).
      Verified with real clients for offer, answer and ICE both ways.
- [x] hbbs: debug logs for WebRTC answers and ICE forwarding; trace logs
      with the SDP and candidate text (`hbbs::rendezvous_server=trace`)
- [x] Real-device session tests (2026-11-27, Saga → Saga, Android 1.5.3/1.5.0,
      one LAN): remote control and file transfer both ways over the hbbr
      relay. A 64 MB file downloaded in about 12 s (about 5 MB/s) and uploaded
      in under 29 s; MD5 matched both times.
- [x] Root cause of the WebRTC ICE timeouts: the Android client gathers no
      host candidates on Android 11+ (refused `RTM_GETLINK`; hbbs trace showed
      only `typ srflx` both ways). Client patch, harness and issue draft in
      docs/upstream/README.md.
- [x] Patched APK (client-patch/): binary patch of the 1.5.3 `librustdesk.so`
      plus a side-by-side package; verified a direct WebRTC session and P2P
      file transfer between two Sagas on one LAN.
- [x] hbbr: per-session throughput log; relay limits raised through variables
      (docs/railway.md "Relay throughput")
- [x] api: the client's Pro API (36 endpoints): login with TOTP and OIDC,
      address books (personal and shared, rules, tags), devices, heartbeat
      strategies and disconnects, accessible devices, audit, `--assign`
      (docs/api.md). Verified with the Android client: login, device
      ownership, shared-book read and write.
- [x] api: Google sign-in (OIDC) configured and verified end to end on
      production (docs/api.md "Google sign-in"); OIDC tokens handed out once
- [x] api: OpenAPI 3.1 at `/openapi.json`, Scalar docs at `/docs`
- [x] api: Preact web console at `/` (users, devices, groups, strategies, books,
      audit, tokens, settings, my account; config QR verified to decode)

## Open, by priority

1. **Android WebRTC fix upstream:** #17293 was closed in favour of the
   maintainer's own https://github.com/rustdesk/rustdesk/pull/17303, merged
   2026-11-28 13:04 UTC (after 1.5.3; no release carries it yet). Our device
   check of it shows host candidates gathered (docs/upstream/README.md); a direct
   session on one subnet is still to be shown. Once a release has it, the
   client-patch copy is no longer needed. The patch in
   docs/upstream/ (tested with a harness in Termux) needs to go to
   rustdesk/rustdesk as an issue or PR; the issue text is drafted there and
   needs the maintainer's approval before posting. Meanwhile client-patch/
   builds a working copy of 1.5.3 (port the offsets for each new release). After a client release
   with it, retest two phones on one LAN (expect `typ host` candidates in the
   hbbs trace and no relay session in the hbbr log). Until then, still worth
   testing: an Android phone with a desktop 1.5.3 client, and two devices on
   different networks.
2. **WebRTC bulk throughput:** profiled (client-patch/README.md "Why direct
   transfers are slower"): about 11x the relay's sender CPU per byte, from
   webrtc-rs 0.13's per-packet task hand-offs and one sendto per 1191-byte
   packet. Backported the main fixes into tribixbite/webrtc
   `perf/datachannel-throughput` (about 3.7x less CPU per MB, about 3x the
   throughput in a loopback benchmark; on the phones a 64 MB P2P upload went
   from 12.8 s to 4.8 s, level with the relay; client-patch/README.md).
   Proposed as draft https://github.com/rustdesk-org/webrtc/pull/1 (2026-11-29).
   A replacement Android APK (upstream master with #17303 + this backport, package
   `com.carriez.flutter_hbb`, local key) is built (client-patch/README.md
   "Replacement build"); installing it needs the official app uninstalled.
3. **Dependabot PRs #4–#9** (root crate: openssl, webpki, spin, sqlx 0.8,
   jsonwebtoken 10, bumpalo). Merging them makes `Cargo.lock` diverge from upstream:
   when upstream later touches the same lock lines, the daily `merge-upstream`
   call fails with a conflict and the fork stops tracking until it is resolved
   by hand. Exposure checked 2026-11-27 (`cargo tree -e normal -i <crate>` for
   x86_64 Linux): `axum` and `jsonwebtoken` are declared in upstream's
   Cargo.toml but unused in `src/`; openssl (via native-tls) serves only the
   outbound client side of hbb_common (proxy, ws client), which hbbs/hbbr do
   not use; sqlx's rustls/webpki only matter for network databases, and hbbs
   uses local SQLite; bumpalo is not in the Linux build. So the shipped
   servers' real exposure is small. Recommendation: leave them unmerged and
   report the lockfile bumps upstream; if one must land, the patch-level ones
   (#4 openssl, #8 webpki, #7 spin) touch only their own lock entries. The
   `/ui` PRs (#1–#3) target upstream's unused Tauri UI.
4. **CodeQL backlog** (triaged 2026-11-27: 121 open → 15). Dismissed: 66
   hard-coded-crypto test vectors and 1 certificate check, all inside
   `#[cfg(test)]` in `libs/hbb_common` ("used in tests"); 37 unpinned actions in
   upstream's `build.yaml`, which runs only on tags/dispatch here; the
   `rustdesk-utils genkeypair` key print; the opt-in, default-off
   `danger_accept_invalid_cert` in the client proxy ("won't fix"). Fixed: the
   fork's own `oven-sh/setup-bun` is pinned to a commit. Left open, all in
   upstream lines: 10 `cleartext-logging` (relay/punch uuids and lengths at
   info level) and 4 `unused-variable` in `handle_udp`. Worth reporting
   upstream rather than patching here (merge conflicts).
5. **hbbr relay loop:** forward each direction independently and batch flushes
   on WebSocket legs (transfer findings items 4–5) to cut per-session latency
   under load. Medium refactor of upstream `relay()`, so upstream it as a PR
   rather than carry it.
6. **API features not implemented:**
   - email codes/alarms (needs SMTP);
   - LDAP;
   - GitHub OAuth (it is not OIDC);
   - deployment and access control enforced in hbbs;
   - `/api/record` upload: won't do. Only dead code in the OSS client calls
     it, and it is unauthenticated by design;
   - switch-grant signature check (needs device pks from hbbs);
   - raw-TCP API proxy via hbbs (only used outside WebSocket mode).
7. **Upstream contributions:** WebSocket registration (upstream issue #704) and
   WebRTC over WebSocket (PR #734 covers TCP only) would remove most of this
   fork's diff to `src/rendezvous_server.rs`.

## Test fixtures in production (remove when done)

- API user `saga-test`, which owns the Saga test phone 1636133440, and shared
  book "Family" with peer 123123123 and tags `kitchen` and `from-saga`.

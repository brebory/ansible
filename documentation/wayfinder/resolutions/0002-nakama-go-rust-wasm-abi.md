# Resolution: [Research] Nakama Go + Rust WASM (wazero/extism) runtime ABI and dev workflow (#2)

- **Parent Map:** [Map: Core Architecture, Nakama + Rust WASM Backend & Web/Mobile Pipeline](https://github.com/snackpackgames/ansible/issues/1) (`#1`)
- **Ticket:** [[Research] Nakama Go + Rust WASM (wazero/extism) runtime ABI and dev workflow](https://github.com/snackpackgames/ansible/issues/2) (`#2`)
- **Resolved:** 2026-11-28
- **Prior Report Verified:** [`brebory/ansible#1`](https://github.com/brebory/ansible/pull/1) (`documentation/research/0002-nakama-go-rust-wasm-abi.md`, commit `7213c832`)

---

## Executive Summary

| Area | Verified Decision / Setting | Live Baseline & Required Hardening |
|---|---|---|
| **WASM Runtime** | **Raw `wazero`** (`github.com/tetratelabs/wazero`) over `extism/go-sdk` (`ADR-0001` aligned) | Live `server/go.mod:7` pins `wazero v1.9.0` (pure Go, zero CGo) with `nakama-common v1.36.0` / `go 1.24` (`3.26.0` Docker images). Prior report notes `v1.12.0` (`v1.11.0+` adds `golang.org/x/sys`); zero `extism` lock-in. |
| **Rust Target** | **`wasm32-unknown-unknown`** (zero WASI imports) | **Verified live** (`scripts/build_wasm.sh:8`, `server/Dockerfile:3,7`, `server/wasm_bridge.go:31-32`). Link-time determinism: no OS clocks, filesystem, env, or `getrandom`. |
| **Guest/Host ABI** | Packed `u64` `(ptr << 32) \| len` linear-memory ABI (`alloc`, `dealloc`, JSON entrypoints) | **Live diverges:** single `sim-core` crate exports **5** functions (`alloc`, `dealloc`, `wasm_battle_new`, `wasm_battle_step`, `wasm_shared_squad_reward`), not 3 (`sim_dispatch`). **Must fix UB:** `pack_output`/`dealloc` capacity mismatch (`sim-core/src/lib.rs:25-37`) and missing `panic = "abort"` (`sim-core/Cargo.toml:15-18`). |
| **Concurrency & Isolation** | Single `wazero.CompiledModule` + bounded `api.Module` pool + memory/context caps | **Hardening gap:** `server/wasm_bridge.go:16-91` uses one `api.Module` behind a global `sync.Mutex` with no `WithMemoryLimitPages`, `WithCloseOnContextDone(true)`, `WithCompilationCache`, pooling, or trap instance discard. |
| **Wire Serialization** | UTF-8 JSON (`serde_json` ↔ `encoding/json` / `json.RawMessage`) | **Verified live** (`sim-core/Cargo.toml:12-13`, `server/main.go:115-118`). **Must fix:** raw `u64` `seed`/`rng_state` (`sim-core/src/types.rs:177-178`, `server/main.go:70`) exceed JS `2^53 - 1`; add `"schema_version"` + `"op"` envelope. |
| **Deterministic Math & RNG** | Integer-only combat math, zero `HashMap`/clocks/I/O, deterministic PRNG | **Math verified live** (`i32` math, `Vec` sorting, zero `f32`/`f64`/`HashMap`/I/O in `sim-core/src/*.rs`). **Live RNG diverges:** uses `xorshift64` + modulo sampling (`sim-core/src/battle.rs:4-18`) rather than pinned `rand_chacha::ChaCha8Rng` with `(seed_hex, stream, word_pos)` cursor. |
| **Nakama RPC & Persistence** | Authenticated Go RPCs delegating pure rules to `Sim Core` + conditional `StorageWrite` | **Critical live bugs:** `server/main.go:133,220` discard `nk.StorageWrite` errors (breaking optimistic version conflict handling), `main.go:227` passes `Version: ""` on first daily write, `main.go:64,198,202,219` ignore JSON errors, `rpcSharedSquadPublish` is unvalidated, and `rpcSharedSquadBorrow` trusts client `squad_power_tier` without `nk.WalletUpdate`. |
| **Dev Workflow & Testing** | Reproducible Docker/Cargo/Go builds + native/WASM parity + `-race` + `NakamaModule` & `plugin.Open` checks | **Hardening gaps:** `server/Dockerfile:5-7,15` omits `Cargo.lock`/`--locked` and runs `go mod tidy`; `.wasm` path split (`server/assets/sim_core.wasm` vs `/nakama/data/modules/sim_core.wasm`); missing `.wasm` hot-reload, `-race`, native-vs-WASM parity, trap/OOM, mocked RPC, and `plugin.Open` tests. |

---

## 1. `ADR-0001` Alignment & Line-by-Line Verification of `brebory/ansible#1`

Per [`ADR-0001`](../../adr/0001-godot-nakama-rust-wasm-stack.md), Ansible embeds **`wazero`** inside Nakama's Go runtime plugin (`-buildmode=plugin`) to execute deterministic **`Sim Core`** rules compiled to `wasm32-unknown-unknown`, while Nakama Go handles authentication, WebSockets, Storage Engine persistence, and daily-capped **`Shared Squad`** payouts. Direct inspection of `sim-core/`, `server/`, `docker-compose.yml`, `scripts/`, and `client/scripts/net/nakama_client_adapter.gd` on `master` (`76e2ffc`) confirms the architectural foundation is live, while surfacing structural divergences and vertical-slice gaps relative to [`brebory/ansible#1`](https://github.com/brebory/ansible/pull/1).

### Verified Architectural Decisions (`ADR-0001` Compliant)

1. **Raw `wazero` over `extism/go-sdk`:** `server/go.mod:6-10` declares only `github.com/heroiclabs/nakama-common v1.36.0`, `github.com/tetratelabs/wazero v1.9.0`, and `google.golang.org/protobuf v1.36.4 // indirect` (zero CGo, zero `extism-runtime.wasm` host-kernel coupling). Avoiding extra transitive Go dependencies directly reduces `-buildmode=plugin` version-pinning collisions in Nakama's `plugin.Open` loader.
2. **`wasm32-unknown-unknown` (Zero WASI):** `scripts/build_wasm.sh:8` and `server/Dockerfile:3,7` compile with `--target wasm32-unknown-unknown --release`, and `server/wasm_bridge.go:31-32` calls `wazero.NewRuntime(ctx)` and `rt.Instantiate(ctx, wasmBytes)` without instantiating `wasi_snapshot_preview1`. Any OS clock, filesystem, network, or entropy import fails at compile or instantiation time.
3. **UTF-8 JSON Pass-Through (`serde_json` ↔ `json.RawMessage`):** `sim-core/Cargo.toml:12-13` uses `serde`/`serde_json`, matching Nakama Storage (`jsonb`) and RPC JSON payloads. `server/main.go:115-118` passes stored `BattleState` JSON (`json.RawMessage(objs[0].Value)`) and client `action` directly into `SimCoreBridge.BattleStep` without mirroring Rust domain structs in Go.
4. **Integer-Only Deterministic Simulation Core:** Static scan of `sim-core/src/*.rs` confirms zero `f32`/`f64`, zero `HashMap`/`HashSet`, zero `SystemTime`/`Instant`, zero `std::fs`/`std::net`/`println!`, and deterministic speed/slot sorting (`sim-core/src/battle.rs:367-372`).
5. **Authenticated Server-Side RPC Shell:** All four RPCs in `server/main.go:53-231` require `runtime.RUNTIME_CTX_USER_ID` (`UNAUTHENTICATED = 16`) and persist state with `PermissionWrite: 0` (server-authoritative).

### Live Codebase Reality vs. `brebory/ansible#1` Divergence Matrix

| Component | `brebory/ansible#1` Target Design | Live Repo Reality (`master` @ `76e2ffc`) | Resolution / Guidance |
|---|---|---|---|
| **Crate layout & `unsafe` isolation** | Workspace `sim/{sim-core, sim-wasm}` with `#![forbid(unsafe_code)]` in `sim-core` (`0002:55-63,162`) | Single crate `ansible-sim-core` (`sim-core/Cargo.toml:2,8-9`, `crate-type = ["cdylib", "rlib"]`); `unsafe` WASM FFI lives alongside domain code in `sim-core/src/lib.rs:26-105`; no `#![forbid(unsafe_code)]`. | Acceptable for the vertical slice; split `sim-wasm` out and add `#![forbid(unsafe_code)]` to `sim-core` before expanding to **Expedition** and **Ansible** outpost reducers. |
| **WASM exports** | 3 exports: `alloc`, `dealloc`, `sim_dispatch` (`0002:16,63,77-92`) | 5 exports (`sim-core/src/lib.rs:14-105`): `alloc`, `dealloc`, `wasm_battle_new`, `wasm_battle_step`, `wasm_shared_squad_reward`. | Typed exports work today; converge on a versioned `sim_dispatch` (`schema_version`, `op`) envelope as new domain ops are added so Go bridge plumbing stays constant. |
| **Go server layout** | `server/simbridge/` pure-Go package + `rpc_*.go` handlers (`0002:64-70`) | Flat `package main` in `server/` (`main.go`, `wasm_bridge.go`, `wasm_bridge_test.go`). | Extract `server/simbridge` once RPC count grows so bridge unit tests stay isolated from `nakama-common`. |
| **Pinned stack versions** | Nakama `3.37.0` / `nakama-common v1.49.0` / Go `1.27.1` / `wazero v1.12.0` / `postgres:16.8-alpine` (`0002:14,32,40,173`) | `server/Dockerfile:2,9,17`: `rust:1.83-bookworm`, `nakama-pluginbuilder:3.26.0`, `nakama:3.26.0`; `server/go.mod:3,6,7`: `go 1.24`, `nakama-common v1.36.0`, `wazero v1.9.0`; `docker-compose.yml:3`: `postgres:15-alpine`. | Keep `nakama-pluginbuilder` and `nakama` tags strictly matched (`3.26.0` currently). Note that upgrading `wazero` to `>= v1.11.0` introduces `golang.org/x/sys`, which must match Nakama's `vendor/modules.txt` at upgrade time. |
| **PRNG implementation** | `rand_chacha::ChaCha8Rng` pinned in `Cargo.lock` + `(seed_hex, stream, word_pos)` cursor (`0002:18,138-154`) | Custom `xorshift64` (`sim-core/src/battle.rs:4-18`) + `seed ^ 0xA5A5_5A5A_1234_5678` (`battle.rs:377`) + modulo sampling (`% max_exclusive`). Zero `rand`/`rand_chacha` in `Cargo.toml` or `Cargo.lock`. | `xorshift64` is deterministic for the 3v3 battle slice; migrate to pinned `rand_chacha::ChaCha8Rng` with stream partitioning before adding **Star Map** generation and loot tables. |
| **Client RPC wiring** | Godot client invokes Nakama RPCs ([`0003:94,121`](0003-godot4-webgl2-nakama-websocket-auth.md), [`ADR-0001:28`](../../adr/0001-godot-nakama-rust-wasm-stack.md); `brebory/ansible#1` assumes client RPCs implicitly at `0002:119,127,176`) | `client/scripts/net/nakama_client_adapter.gd:16-61` runs local GDScript `BattleEngine` (`_engine`) offline and opens a raw `WebSocketPeer` stub; `ansible_battle_start` / `ansible_battle_step` RPCs are not yet wired on client. | Documented as starting baseline for Ticket `#4` (authoritative vs. optimistic boundaries). |

---

## 2. Verified Safety, Concurrency, Persistence & Determinism Gaps

Direct inspection of `sim-core/` and `server/` uncovered concrete defects that were not yet resolved in the vertical-slice implementation. Each item below is a verified action item for follow-up implementation tickets.

### 2.1 Linear-Memory ABI & `panic = "abort"` (`sim-core/src/lib.rs`, `sim-core/Cargo.toml`)

1. **Capacity-mismatch Undefined Behavior in `pack_output` / `dealloc` (`sim-core/src/lib.rs:25-37`):**
   - `pack_output(bytes: Vec<u8>) -> u64` (`lib.rs:32-37`) leaks `bytes` (from `serde_json::to_vec` or `format!(...).into_bytes()`, whose `capacity` frequently exceeds `len`) and returns `(ptr << 32) | len`.
   - `server/wasm_bridge.go:79-90` unpacks `outLen := uint32(packed & 0xFFFFFFFF)` and calls `deallocFn.Call(ctx, uint64(outPtr), uint64(outLen))`.
   - `dealloc` (`lib.rs:26-30`) executes `Vec::from_raw_parts(ptr, len, len)` — passing `bytes.len()` as both length and capacity. Reconstructing a `Vec` with `cap != original_capacity` is **Undefined Behavior** in Rust (allocator layout mismatch, the same bug class fixed in `wazero#2327`).
   - *Secondary issue (`lib.rs:14-19,28`):* `alloc(len)` creates `Vec::with_capacity(len)` (`len == 0`, uninitialized bytes), while `dealloc` uses `len` as the initialized element count; if `Memory().Write` fails before initialization, `Vec::from_raw_parts(ptr, 0, len)` is cleaner.
   - **Required fix:** Convert output buffers via `let boxed = bytes.into_boxed_slice(); let len = boxed.len() as u64; let ptr = Box::into_raw(boxed) as *mut u8 as u64;` (guaranteeing `len == cap`) or return/track exact capacity, and use `Vec::from_raw_parts(ptr, 0, len)` in `dealloc` (for `alloc`-created capacity buffers) / `Box::from_raw(slice::from_raw_parts_mut(ptr, len))` for boxed slices.
2. **Missing `panic = "abort"` (`sim-core/Cargo.toml:15-18`):**
   - `[profile.release]` sets `opt-level = "s"`, `lto = true`, `codegen-units = 1`, but omits `panic = "abort"`. Adding `panic = "abort"` removes unwinding tables from `sim_core.wasm` and guarantees traps surface cleanly to `wazero`.

### 2.2 `wazero` Concurrency, Resource Limits & Trap Hygiene (`server/wasm_bridge.go`)

- **Current implementation (`server/wasm_bridge.go:16-92`):** `SimCoreBridge` holds a single `runtime wazero.Runtime` and single `mod api.Module` (`lines 16-20`), created via `wazero.NewRuntime(ctx)` and `rt.Instantiate(ctx, wasmBytes)` (`lines 31-32`), and serializes all RPC calls across all players behind one `sync.Mutex` (`b.mu.Lock()` at `line 50`).
- **Verified gaps & required hardening:**
  1. **Single-mutex bottleneck:** Replace single `mod api.Module` + `sync.Mutex` with one central `rt.CompileModule(ctx, wasmBytes)` and a bounded worker pool (`sync.Pool` or buffered channel of `api.Module` instances instantiated with `wazero.NewModuleConfig().WithName("")`). WebAssembly modules are single-threaded per instance, so pooling removes cross-player contention safely.
  2. **Unbounded guest memory (`WithMemoryLimitPages` missing):** A guest allocation bug or OOM loop can grow WASM linear memory up to 4 GiB. Set `wazero.NewRuntimeConfigCompiler().WithMemoryLimitPages(256)` (16 MiB cap at 64 KiB/page, sized to payload budget).
  3. **No cancellation / runaway-loop protection (`WithCloseOnContextDone` missing):** Add `.WithCloseOnContextDone(true)` and enforce per-call RPC timeouts (`context.WithTimeout`) so an infinite guest loop terminates when the RPC context cancels. Note `server/main.go:30` passes `InitModule`'s `ctx` into `NewSimCoreBridge` → `wazero.NewRuntime(ctx)` / `Instantiate(ctx, ...)`, so runtime/pooled instances must use a long-lived lifecycle context while `Call(ctx, ...)` receives bounded per-RPC timeout contexts.
  4. **No compilation cache (`WithCompilationCache` missing):** Configure `wazero.NewCompilationCacheWithDir(...)` (backed by a named volume in dev) to avoid AOT recompilation overhead across restarts.
  5. **Stale/corrupt module reuse after WASM traps:** At `wasm_bridge.go:66-77`, if `targetFn.Call` traps, `defer deallocFn.Call` still attempts to call into the trapped instance and `b.mod` remains live for subsequent RPCs with potentially corrupted guest allocator state. Discard and close any instance that errors/traps, cancels via context, or grows linear memory past a retained threshold (e.g., 8 MiB).

### 2.3 JSON Precision & Serialization Hygiene (`sim-core/src/types.rs`, `server/main.go`)

1. **64-bit integer precision loss (`sim-core/src/types.rs:177-178`, `server/main.go:70`):**
   - `BattleState.seed: u64` and `BattleState.rng_state: u64` serialize as bare JSON numbers.
   - `server/main.go:70` initializes `req.Seed = uint64(time.Now().UnixNano())` (`~1.79e18` in 2026), and `xorshift64` produces full 64-bit `rng_state` values — both exceed IEEE-754 `Number.MAX_SAFE_INTEGER` (`2^53 - 1 = 9,007,199,254,740,991`), causing silent rounding if parsed by JavaScript/WebGL2 browser tooling or JS JSON clients.
   - **Required fix:** Encode 64-bit seeds, IDs, and RNG cursors as decimal/hex strings in JSON (or constrain client-visible seeds `< 2^53`), and add `"schema_version"` + `"op"` envelope metadata.
2. **`usize` in serialized state (`sim-core/src/types.rs:181`):** `BattleState.current_turn_idx: usize` is never passed to `rng_range` (`battle.rs:495,755` use `u64` bounds), so it does not break RNG determinism today, but switching index fields in persisted state to `u32` eliminates 32-bit/64-bit schema asymmetry.
3. **Unescaped fallback error JSON (`sim-core/src/lib.rs:64,66,82,84,100,102`):** Error paths build JSON via raw `format!("{{\"error\":\"{err}\"}}")` / `format!("{{\"ok\":false,\"error\":\"{err}\"}}")` / `format!("{{\"allowed\":false,\"reason\":\"{e}\"}}")`; any error containing `"` or `\` (such as a `serde_json::Error` quoting malformed input) emits invalid JSON and breaks `server/main.go:132` (`json.Unmarshal(respJSON, &parsed)`). Serialize error responses through `serde_json`.

### 2.4 Nakama RPC Persistence & Validation Bugs (`server/main.go`)

| Location | Verified Defect | Required Fix |
|---|---|---|
| `server/main.go:133-141` (`rpcBattleStep`) | Passes `Version: objs[0].Version` (`line 140`) for optimistic concurrency, **but executes `_, _ = nk.StorageWrite(...)` (`line 133`)**. Concurrent step RPCs or DB errors fail silently while returning `respJSON` (`ok: true`) to the client. | Check `StorageWrite` error; on version conflict return `ABORTED`/`FAILED_PRECONDITION` so the client re-fetches state instead of diverging. |
| `server/main.go:220-228` (`rpcSharedSquadBorrow`) | Executes `_, _ = nk.StorageWrite(...)` (`line 220`) and sets `version := ""` (`line 192`) when `len(objs) == 0` (first borrow of the UTC day). In Nakama Storage, `Version: ""` performs an unconditional overwrite instead of `"*"` (if-absent conditional insert), creating a daily-cap race on first borrow. | Use `version = "*"` when `len(objs) == 0`, check `StorageWrite` error, and retry/fail on conflict before returning `allowed: true`. |
| `server/main.go:175,205,218-230` (`rpcSharedSquadBorrow`) | Trusts client-supplied `req.SquadPowerTier` instead of deriving power tier from the lender's published `ansible_shared_squads` record; returns `lender_scrap_granted` / `borrower_bonus_scrap` JSON without calling `nk.WalletUpdate`. | Load lender's `ansible_shared_squads` object server-side, compute `squad_power_tier` authoritatively, and commit `nk.WalletUpdate` for lender/borrower Scrap. |
| `server/main.go:64,198,202,219` | Silently discards `json.Unmarshal` and `json.Marshal` errors (`_ = ...`). | Return `INVALID_ARGUMENT` (`3`) on malformed client JSON and `INTERNAL` (`13`) on unexpected marshal/ledger corruption. |
| `server/main.go:78-85` (`rpcBattleStart`) | Writes new battle without `Version: "*"` (could overwrite an existing battle if client supplies an existing `battle_id`). | Pass `Version: "*"` on creation (or generate server-side UUID). |
| `server/main.go:151-161` (`rpcSharedSquadPublish`) | Writes raw `payload` directly to `ansible_shared_squads` (`PermissionRead: 2`) checking only `payload == ""`. | Validate JSON schema and verify Drifter roster ownership/power tier via `Sim Core` before persisting. |

### 2.5 Build Reproducibility, Local Dev Workflow & Testing Gaps

1. **Unpinned Docker build (`server/Dockerfile:5-7,15`):**
   - `Dockerfile:5-6` copies `sim-core/Cargo.toml` and `sim-core/src` **without** `sim-core/Cargo.lock` and runs `cargo build` without `--locked`.
   - `Dockerfile:15` runs `go mod tidy && go build --trimpath --buildmode=plugin -o ./ansible.so` instead of `--mod=readonly` or `--mod=vendor` against committed `vendor/`.
   - **Required fix:** Copy `sim-core/Cargo.lock` and pass `--locked` to `cargo build`; commit `server/vendor/` (or run `go build -mod=readonly`) and remove runtime `go mod tidy` from `Dockerfile`.
2. **`.wasm` path split & hot-reload (`scripts/build_wasm.sh:10-12`, `server/main.go:25-28`, `docker-compose.yml:1-35`):**
   - `scripts/build_wasm.sh:11` and `server/wasm_bridge_test.go:12` read/write `server/assets/sim_core.wasm` (gitignored per `.gitignore:15`; zero `.wasm` binaries tracked in git), while `server/main.go:27` and `server/Dockerfile:19-20` default to `/nakama/data/modules/sim_core.wasm`.
   - `docker-compose.yml` builds `server/Dockerfile` baking both `ansible.so` and `sim_core.wasm` into the image, requiring a full image rebuild on every Rust change. Adding a bind-mounted `.wasm` path + `atomic.Pointer` hot-reload in dev (watching file mtime/SHA-256 or a dev-only reload RPC) plus a `/tmp/wazero-cache` volume and optional `//go:embed` release tag avoids container rebuilds during gameplay iteration.
3. **Missing verification layers (`sim-core/src/lib.rs:112-235`, `server/wasm_bridge_test.go:10-86`, `scripts/test.sh:12,17,22`):**
   - Currently `scripts/test.sh` runs 4 native Rust unit tests, `build_wasm.sh`, and 1 Go single-step smoke test (`TestSimCoreWasmBattleAndSharedSquadBridge`).
   - **Missing tests (coordinate with Ticket `#5` CI pipeline):**
     1. `go test -race ./...` concurrent goroutine stress test on the `SimCoreBridge` pool.
     2. **Cross-target byte-for-byte parity test:** Run the 40-step deterministic battle (currently only tested natively in `sim-core/src/lib.rs:162-210`) through `wazero` and assert identical outputs against native Rust golden JSON.
     3. **WASM fault-injection tests:** Trap recovery, `WithCloseOnContextDone` timeout cancellation, and `WithMemoryLimitPages` OOM boundary tests.
     4. **Mocked `runtime.NakamaModule` RPC tests:** Verify auth rejection, `StorageWrite` version-conflict propagation, and daily-cap clamping.
     5. **`plugin.Open` ABI load test & `docker compose` smoke test:** Verify `ansible.so` loads cleanly inside `heroiclabs/nakama:3.26.0` with zero Go/dependency mismatch in CI.

---

## 3. Map & Downstream Impact

- **Unblocks Ticket `#4`:** With both [`#2`](https://github.com/snackpackgames/ansible/issues/2) and [`#3`](https://github.com/snackpackgames/ansible/issues/3) resolved, **[[Grilling] Authoritative vs. optimistic client-server boundaries for offline-tolerant mobile play](https://github.com/snackpackgames/ansible/issues/4)** (`#4`) enters the Map `#1` frontier with **zero open blockers**.
- **Authoritative vs. Optimistic Baseline Feeding Ticket `#4`:**
  - **Strictly server-authoritative (online-only):** `ansible_shared_squad_publish` and `ansible_shared_squad_borrow` (`server/main.go:42-47,146-231`), because **`Shared Squad`** discovery and daily-capped Scrap payouts (`daily_cap: 100`) touch shared cross-player state and persistent currency wallets.
  - **Deterministic combat / Expedition boundary (`ansible_battle_start`, `ansible_battle_step` vs. `NakamaClientAdapter`):** `server/main.go:36-41,53-144` already implements an authoritative turn-by-turn **`Turn Pipeline`** where the client sends only `{ battle_id, action }` (never `BattleState`). Meanwhile, `client/scripts/net/nakama_client_adapter.gd:16-40` currently runs a local GDScript `BattleEngine` (`_engine`) offline with no action-log recording or reconnect reconciliation RPCs. Because **`Sim Core`** is pure deterministic `(seed, action_log) -> state` — using static speed-sorted `turn_order` and per-combatant `ap` in the current vertical slice (`sim-core/src/types.rs:82-83`, `sim-core/src/battle.rs:367-372`), and targeting **`Action Value (AV)`** + **`Cylinder AP`** per `#7` — `#4` can choose between strict online per-turn `ansible_battle_step` OR server-seeded offline execution with batch action-log replay validation on reconnect, provided `#4` resolves dual-implementation parity (shared `Sim Core` vs. tested GDScript parity) and stringified 64-bit seeds.
- **Map `#1` `Not yet specified` items:** Upgrading `wazero` (`v1.9.0` → `v1.12.0+` with `golang.org/x/sys` pinning), migrating `xorshift64` to `ChaCha8Rng`, `sim_dispatch` schema versioning, and `//go:embed` vs. `.wasm` hot-reload implementation remain downstream implementation tasks informed by this resolution.

---

## 4. Primary Sources Cited

### External Documentation & Specifications
- Heroic Labs, *Go Runtime* & *Go Module Dependency Pinning*: https://heroiclabs.com/docs/nakama/server-framework/go-runtime/ and https://heroiclabs.com/docs/nakama/server-framework/go-runtime/go-dependencies/
- Heroic Labs, *Install Nakama with Docker Compose* & *Nakama Release Notes*: https://heroiclabs.com/docs/nakama/getting-started/install/docker/ and https://heroiclabs.com/docs/nakama/getting-started/release-notes/
- Heroic Labs, *Storage Engine*, *Collections (Conditional Writes)*, *Server-to-Server RPCs*, and *Authoritative Multiplayer*: https://heroiclabs.com/docs/nakama/concepts/storage/, https://heroiclabs.com/docs/nakama/concepts/storage/collections/, https://heroiclabs.com/docs/nakama/server-framework/runtime-examples/server-to-server/, and https://heroiclabs.com/docs/nakama/concepts/multiplayer/authoritative/
- Heroic Labs, *Heroic Cloud Builders* & `heroiclabs/nakama-common`: https://heroiclabs.com/docs/heroic-cloud/concepts/titles/builders/ and https://github.com/heroiclabs/nakama-common
- `wazero` Go package docs, Releases (incl. `#2327` Rust dealloc fix & `v1.11.0` `golang.org/x/sys`), Concurrency/Compiler docs, and `WithCloseOnContextDone` example: https://pkg.go.dev/github.com/tetratelabs/wazero, https://github.com/tetratelabs/wazero/releases, https://wazero.io/languages/, https://wazero.io/docs/how_do_compiler_functions_work/, and https://github.com/tetratelabs/wazero/blob/main/context_done_example_test.go
- `extism/go-sdk` & Extism FAQs: https://github.com/extism/go-sdk, https://pkg.go.dev/github.com/extism/go-sdk, and https://extism.org/docs/questions/
- The rustc Book (`wasm32-unknown-unknown`), The Rust Rand Book (*Reproducibility*), and `rand_chacha` (`ChaCha8Rng`): https://doc.rust-lang.org/rustc/platform-support/wasm32-unknown-unknown.html, https://rust-random.github.io/book/crate-reprod.html, and https://docs.rs/rand_chacha/latest/rand_chacha/struct.ChaCha8Rng.html
- WebAssembly Core 3.0 Specification (*Numerics* & *Deterministic Profile*): https://webassembly.github.io/spec/core/exec/numerics.html and https://webassembly.github.io/spec/core/appendix/profiles.html

### Verified Repository Files (`snackpackgames/ansible` @ `76e2ffc` & `brebory/ansible` @ `7213c832`)
- Prior report: `brebory/ansible` `documentation/research/0002-nakama-go-rust-wasm-abi.md` (PR [`brebory/ansible#1`](https://github.com/brebory/ansible/pull/1))
- Architecture, glossary & sibling resolution: `documentation/adr/0001-godot-nakama-rust-wasm-stack.md`, `GLOSSARY.md`, `documentation/wayfinder/resolutions/0003-godot4-webgl2-nakama-websocket-auth.md`
- Rust `Sim Core`: `sim-core/Cargo.toml`, `sim-core/Cargo.lock`, `sim-core/src/lib.rs`, `sim-core/src/types.rs`, `sim-core/src/battle.rs`
- Nakama Go runtime & `wazero` bridge: `server/go.mod`, `server/go.sum`, `server/wasm_bridge.go`, `server/wasm_bridge_test.go`, `server/main.go`, `server/Dockerfile`
- Infrastructure, scripts & client adapter: `docker-compose.yml`, `.gitignore`, `scripts/build_wasm.sh`, `scripts/test.sh`, `client/scripts/net/nakama_client_adapter.gd`

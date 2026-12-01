# Resolution: [Grilling] Authoritative vs. optimistic client-server boundaries for offline-tolerant mobile play (#4)

- **Parent Map:** [Map: Core Architecture, Nakama + Rust WASM Backend & Web/Mobile Pipeline](https://github.com/snackpackgames/ansible/issues/1) (`#1`)
- **Ticket:** [[Grilling] Authoritative vs. optimistic client-server boundaries for offline-tolerant mobile play](https://github.com/snackpackgames/ansible/issues/4) (`#4`)
- **Resolved:** 2026-11-29

---

## Locked Decisions

1. **Offline Progression Boundary — Checkpoint-Synced Battles:**
   - When a mobile or browser player loses signal mid-Expedition, an **active Battle** can continue and finish locally using the server-issued `battle_seed` and initial combat state returned by `ansible_battle_start`.
   - All **non-battle Expedition & Outpost mutations** (Star Map POI hops/fog-of-war reveals, Narrative Scene stat checks, extraction rewards, Outpost construction/research/passage-of-time ticks, Drifter vagrant rolls/recruitment, currency/wallet updates, and Shared Squad publish/borrow/daily-cap accounting) strictly require an online HTTPS RPC.

2. **Online Battle Sync Cadence — Unified Battle-End Commit (`ansible_battle_commit`):**
   - Both online and offline Battles follow a **single unified code path**:
     1. Server creates and locks the Battle (`ansible_battle_start`), persisting `battle_seed`, initial encounter state, and active `sim_version` in Nakama Storage (`PermissionWrite: 0`).
     2. Client executes every turn locally at `0 ms` latency via deterministic `BattleEngine` and persists the ordered **Action Log** to local storage after each turn for crash recovery.
     3. On victory, defeat, or retreat (or upon reconnect if finished offline), client submits the complete Action Log in a single `ansible_battle_commit` HTTPS RPC for deterministic replay and verification by Rust **Sim Core** (`sim_core.wasm`).
   - Eliminates per-turn cellular latency spinners and reduces Nakama RPC load 10–20×.

3. **Invalid / Diverged Action Log Policy — Forfeit on Mismatch:**
   - When `sim_version` matches the server's active `sim_core.wasm` and replaying the submitted Action Log fails deterministic validation (illegal action, tampered input, or parity divergence), Nakama immediately **forfeits the Battle** (applying defeat/retreat penalties, awarding zero victory rewards) and logs an audit event.

4. **Strict Server-Authoritative Boundary Matrix & Offline Read-Only Browsing:**
   - **Strictly Server-Authoritative (never simulated or seeded on client):**
     - Star Map fog-of-war graph & unrevealed POI contents (hidden Expedition seed stays server-private).
     - Narrative Scene skill/role roll resolution and branching rewards.
     - Drifter vagrant arrivals, species/stat/trait rolls, and recruitment.
     - Ansible Outpost building timers, Research tech-tree completions, defense threats, and passage-of-time ticks.
     - Currencies, inventories, loot tables, and Shared Squad publish/borrow/daily-cap reward accounting.
   - **Available Offline:**
     - Finishing the currently active Battle (recording its Action Log for deferred `ansible_battle_commit`).
     - **Cached read-only browsing** of the Drifter roster, already-revealed Star Map nodes, and Outpost overview (with clear "Requires connection" indicators on gated mutations).

5. **Patch Rollouts (`sim_version`) & Cross-Device Conflict Handling:**
   - Every Battle snapshot and `ansible_battle_commit` carries `sim_version` and uses Nakama Storage **conditional writes (`version` hashes)**.
   - **Stale `sim_version` (legitimate balance patch deployed mid-Battle):** Server returns structured `version_mismatch` (**no forfeit penalty**), prompts the client to reload/update, and safely resets to the server's authoritative pre-battle Expedition checkpoint.
   - **Cross-device conflict (e.g., phone vs. desktop browser):** Nakama Storage conditional writes reject stale commits; **server state wins** and the stale client resyncs cleanly.
   - **Forfeit on mismatch** (Decision 3) applies strictly to matching-`sim_version` invalid Action Logs.

6. **Unauthenticated Offline Launch — Sandboxed Offline Demo Mode:**
   - Launching with no internet connection and no cached Nakama session allows a standalone **Offline Skirmish / Demo Battle** clearly badged `OFFLINE DEMO — PROGRESS NOT SAVED` (supporting browser previews, flights, and CI playtests).
   - Unverified offline demo state is **never promoted or imported** into a Nakama account upon later sign-in.

---

## Domain Model & Downstream Impact

- **Updated [GLOSSARY.md](../../../GLOSSARY.md):** Added canonical domain term **Action Log**.
- **CI Parity Requirement for Ticket `#5`:** Unified `ansible_battle_commit` makes **GDScript `BattleEngine` ↔ Rust `sim-core` golden Action Log parity tests** a mandatory CI check in **[[Task] Establish automated test suite (Rust cargo test, Godot GUT) and godot-mcp-runtime + ffmpeg playtest capture workflow](https://github.com/snackpackgames/ansible/issues/5)** (`#5`), ensuring legitimate clients never hit a false-positive Forfeit on mismatch.
- **Map #1 Frontier Status:** Only **[[Task] Establish automated test suite (Rust cargo test, Godot GUT) and godot-mcp-runtime + ffmpeg playtest capture workflow](https://github.com/snackpackgames/ansible/issues/5)** (`#5`) remains before **[Map: Core Architecture, Nakama + Rust WASM Backend & Web/Mobile Pipeline](https://github.com/snackpackgames/ansible/issues/1)** (`#1`) is ready for `/wayfinder-handoff 1`.

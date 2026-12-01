# Resolution: [Grilling] Drifter battle classes, skill kits, and status/trigger taxonomy (#8)

- **Parent Map:** [Map: Turn-Based Squad Combat System (PS1-Era Cinematic Line-Up)](https://github.com/snackpackgames/ansible/issues/6) (`#6`)
- **Ticket:** [[Grilling] Drifter battle classes, skill kits, and status/trigger taxonomy](https://github.com/snackpackgames/ansible/issues/8) (`#8`)
- **Resolved:** 2026-12-01

## Locked Decisions

### 1. Initial Launch Battle Classes (5 Classes) & Domain Split
All 5 Battle Classes ship at launch with distinct tactical roles (retiring legacy `TechShaman` and `Bounty-Sniper` naming), and the domain model cleanly separates `BattleClass` from `OutpostRole` (`Builder`, `Researcher`, `Defender`) and enemy archetypes rather than overloading a single `DrifterRole` enum:

| Battle Class | Tactical Role | Primary Stats | Core Identity & Signature Hooks |
| :--- | :--- | :--- | :--- |
| **Gunslinger** | Single-Target DPS | `aim`, `speed` | High-crit bursts, sure-hit deadeye shots, `Ricochet` bounces, `Marked` finishers, self-`Haste`; passives like *Counter-Draw* (`OnDamagedOrDodged`) and *Cylinder Refund* (`OnCritOrKill`). |
| **Vanguard** | Tank / Frontline | `grit`, `aim` | `Taunt`, personal/ally `Shield`, front-`Row` `Shred` cleave, `Stun` + CTB `AV Delay` slams, `Splash` shotgun blasts; passives like *Bodyguard Intercept* (`OnAllyTargeted`) and *Fortified Guard* (universal `Guard` grants `Taunt` + `Shield`). |
| **Shaman** | Support / Control | `tech`, `speed` | Healing + debuff cleanse, `All Allies` `Shield`, `Overclock`, `Haste` + CTB `AV Advance`, `Shock` + `Slow` disruption; passives like *Conduit Surge* (auto-`Shield` `<35%` HP) and *Static Link* (`Shock` arcs to neighbors). |
| **Bounty Hunter** | Generalist / Flex | `aim`, `tech`, `grit` | Adapts to any 3-Drifter squad gap: `Marked` primer, `Blind`/`Slow` snare, `Shred`/`Shock` disruptor, `Ricochet` sweep, emergency med-patch, debuff-scaling finisher; passives like *Contract Follow-Up* (`OnAllyHitsMarked`) and *Opportunist*. |
| **Demolitionist** | AoE / Swarm DPS | `tech`, `aim` | Clears 5–8 enemy swarms via `Splash`, `Row`, and `All Enemies` ordnance: stacks `Burn`, applies `Shred`, EMP `Shock`/`Blind` charges, and `Burn` detonations; passives like *Chain Blast* (killing a `Burn`ing foe explodes onto adjacent enemies). |

### 2. Combat Command Deck & Swappable Loadout Architecture
- **Core Combat Menu (every Drifter, every turn):**
  - **`Attack`** — Class-flavored basic attack (`0 AP`, generates **`+1 Cylinder AP`**).
  - **`Skills`** — Opens the Drifter's swappable **Skill Loadout**.
  - **`Guard`** — Universal core defensive command (`0 AP`, generates **`+1 Cylinder AP`**, fast `75%` recovery, `-45%` incoming damage for 1 full CTB cycle; does not occupy a skill slot; can be augmented by equipped passives).
  - **`Item`** — Squad Expedition consumables *(slot reserved; item economy resolved in a future Map `#6` ticket)*.
  - **`Flee`** — Retreat command *(rules & penalties resolved in `#10`)*.
- **Player Pacing:** Player skills are governed by shared **Cylinder AP** + CTB `recovery_pct` with **no per-skill cooldowns** (cooldowns remain enemy-only).
- **Swappable Active Skill Loadout:** Each Drifter equips **3 active Skill slots** chosen from a **6-skill learnable class pool** at launch (swapped outside battle at the Ansible / between encounters).
- **Swappable Passives Tree:** Each Drifter starts with **1 Passive slot** and unlocks up to **3 Passive slots** via leveling, chosen from a **6-node class Passives Tree** at launch.
- **Sim-Core Contract:** Rust `sim-core` receives a Drifter's active combat snapshot (class basic attack + up to 3 equipped `SkillDef`s + 1–3 equipped `PassiveId`s); tree unlock curves and loadout UI belong to Roster/Outpost progression (Maps `#11` / `#21`).

### 3. Core Stat Scaling, Hit/Evasion RNG & CTB Recovery Tiers
Every skill declares an explicit `scaling_stat` (`Aim`, `Tech`, `Grit`, or `Hybrid`) rather than hardcoding skill IDs, and class stat identity layers archetype modifiers + growth curves onto a Drifter's canonical 4-stat block:
- **`grit`:** Governs **Max HP**, diminishing-returns incoming damage mitigation, **status resistance**, and Vanguard bash/shield power.
- **`aim`:** Governs **ballistic/weapon skill power**, **Crit Chance**, and **Hit Accuracy**.
- **`tech`:** Governs **shamanic/gadget/explosive skill power**, **Healing & Shield strength**, and **Status/DoT potency** (`Burn`, `Shock`).
- **`speed`:** Governs **CTB Action Value** (`base_av = 10000 / speed`) and **Evasion**.
- **Hit/Evasion Guardrails:** Classic JRPG / *Darkest Dungeon* accuracy vs. evasion roll with bounded hit-chance clamps (preventing untouchable 100%-dodge walls). Heals, self/ally buffs, `Marked` targets, and `SureHit`-tagged skills bypass evasion. Adds `AttackMissed` / `Dodged` to `BattleEvent` for Godot whiff VFX and reactive trigger hooks.
- **Standardized CTB `recovery_pct` Tiers:** `75%` Quick (Guard, fast setups, quick shots) / `100%` Standard (basics, 1-AP signatures) / `125%` Heavy (2-AP finishers, heavy ordnance).

### 4. Canonical Status Effect Taxonomy (11 Statuses + Numeric Holo-Shield) & Expiry Semantics
Every status is deterministic in Rust `sim-core` and maps to a distinct 1-glance HUD icon + lightweight Godot WebGL2 shader/particle cue:
- **Debuffs (7):**
  1. **`Burn`** — Upkeep thermal DoT (scales with applier's `tech`; can defeat in `Upkeep`). **Stacks up to 3x** (each stack adds potency and refreshes duration).
  2. **`Shock`** — Upkeep EMP DoT **+** silences/disables special skills (forces basic attacks). **Stacks up to 3x.**
  3. **`Marked`** — `+30%` incoming damage & bypasses evasion (`100%` hit). Refresh-max.
  4. **`Shred`** — `-40%` effective `grit` mitigation. Refresh-max.
  5. **`Blind`** — `-30%` Hit accuracy. Refresh-max.
  6. **`Slow`** — `-25%` CTB Speed. Refresh-max.
  7. **`Stun`** — Skips next action (`Upkeep` still ticks, advances CTB at `100%`), paired with a post-recovery stun-immunity window so bosses cannot be stunlocked. Refresh-max.
- **Buffs (4):**
  8. **`Guard`** — `-45%` incoming damage for 1 full CTB cycle (universal `Guard` command). Refresh-max.
  9. **`Taunt`** — Draws single-target enemy attacks to this combatant. Refresh-max.
  10. **`Overclock`** — `+30%` outgoing skill/attack damage & healing output. Refresh-max.
  11. **`Haste`** — `+25%` CTB Speed. Refresh-max.
- **Barrier Pool:** **`Shield`** (`shield_hp` numeric buffer overlaid on the HP bar; absorbs damage before HP).
- **Direct Timeline Effects:** Instant **CTB `AV Delay` / `AV Advance`** mutate `current_av` immediately (reflecting on the live CTB turn-strip preview) and complement `Slow` / `Haste`.
- **Duration & Expiry Semantics (fixes the prototype self-buff bug in `battle.rs`):**
  - **Defensive stances & buffs (`Guard`, `Taunt`, `Overclock`, `Haste`):** Decrement at **start of the holder's next turn** (`Upkeep` / stance clear, skipping the turn they were applied), so a 1-turn `Guard` or `Taunt` always holds through a full CTB cycle until that combatant acts again.
  - **Offensive debuffs (`Burn`, `Shock`, `Marked`, `Shred`, `Blind`, `Slow`, `Stun`):** `Burn` and `Shock` tick during the afflicted combatant's `Upkeep`, and debuff turn counters decrement at the afflicted combatant's `EndTurn`.
  - **Stacking vs. Refresh:** `Burn` and `Shock` stack up to `3` stacks; all other statuses refresh to `max(existing_turns, new_turns)` and `max(existing_potency, new_potency)`.

### 5. Reactive Trigger Taxonomy (Fitting Depth-2 FIFO Queue)
Data-driven passive/stance triggers hook into 6 canonical pipeline points inside the 7-stage **Turn Pipeline**:
- **Upkeep (Stage 1):** `OnTurnStart`
- **Pre-Exec (Stage 3):** `OnAllyTargeted`
- **Post-Exec (Stage 6):** `OnDamagedOrDodged`, `OnAllyHitsMarked`, `OnCritOrKill`, `OnStatusOrThreshold`
- **Anti-Spam & Loop Guardrails:**
  - Strict **depth-2 FIFO queue** (Depth `0` = Primary Action → Depth `1` = Primary Reactions → Depth `2` = Secondary Chain Reactions → Hard stop).
  - Each passive/trigger fires **at most once per primary action** (preventing a single 5–8 enemy AoE from firing 8 simultaneous follow-ups).

### 6. Target Modes for 1–8 Enemy Swarms & 4th Borrowed Guest Hook
- **Enemy Target Modes (5):**
  - `SingleEnemy` — 1 enemy
  - `Splash` — 1 primary enemy + immediate adjacent neighbors
  - `Row` — Entire Front or Back enemy row (gives 2-row 5–8 enemy formations positional tactics)
  - `AllEnemies` — Every living enemy
  - `Ricochet` — Multi-hit shots bouncing randomly across living enemies (scales cleanly on both single bosses and swarm stragglers)
- **Ally Target Modes (3):** `SelfOnly`, `SingleAlly`, `AllAllies`.
- **4th Borrowed Guest Drifter (3+1 Squad):**
  - **Full player control** using the lender's equipped 3 skills + 1–3 passives.
  - Shares the Squad's 5-chamber **Cylinder AP** pool.
  - Grants **`+1` starting Cylinder AP (`4/5` instead of `3/5`)** whenever a borrowed Guest is deployed, preventing AP starvation in 4-Drifter line-ups.

### 7. Rust `sim-core` → Godot 4 Deterministic Serialization Contract
To keep Nakama WASM validation and Godot 4 presentation strictly data-driven (no hardcoded skill-ID branches in `battle.rs` or GDScript):
- **`SkillDef` schema:** Declares `scaling_stat` (`Aim`/`Tech`/`Grit`/`Hybrid`), `ap_delta` (`+1` generator vs. `-1`/`-2` spender), `recovery_pct` (`75`/`100`/`125`), `target_mode`, `sure_hit: bool`, typed `status_effects` (with stack/refresh metadata), optional `av_shift_pct`, and `vfx_cue` + `camera_profile` tags consumed by Godot's camera rig and VFX controller.
- **`StatusInstance` schema:** Tracks `kind`, `turns_remaining`, `potency`, `stacks` (`1..=3` for `Burn`/`Shock`), and `expiry_phase` (`StartOfNextTurn` for buffs/stances vs. `EndOfTurn` for debuffs).
- **`BattleEvent` stream extensions:** Emits deterministic, flat-ordered events including `AttackMissed` / `Dodged`, `ShieldChanged`, `StatusApplied`, `StatusExpired`, `ActionValueShifted`, and structured `TriggerFired { source_id, passive_id, hook, depth, detail }` interleaved with `CameraCue` so Godot sequences reactions, whiff cues, shield breaks, and counter-draws cleanly.

## Domain Model & Downstream Impact

- **Updated [GLOSSARY.md](../../../GLOSSARY.md):** Split **Role** cleanly into **Outpost Role** (`Builder`, `Researcher`, `Defender`) and canonical 5 **Battle Classes** (`Gunslinger`, `Vanguard`, `Shaman`, `Bounty Hunter`, `Demolitionist`), updated **Cylinder AP** with the `4/5` Guest-slot start rule, and added canonical terms **Skill Loadout**, **Passive Tree**, and **Holo-Shield**.
- **Reference Archive Created:** Saved [legacy-gdds.md](../../references/legacy-gdds.md) recording the 2016 *Ansible* and 2019 *Ansible Text* Google Drive GDDs for downstream Expedition/Outpost maps.
- **Cross-Map Follow-Up:** Class skill/passive tree unlock curves, XP/training unlocks, and loadout swapping UI stay scoped to Map `#11` (Drifters & Roster) and Map `#21` (Ansible Outpost).
- **Unblocked Frontier Ticket:**
  - [[Grilling] Enemy factions, AI intent policies, retreat, and battle reward rules](https://github.com/snackpackgames/ansible/issues/10) (`#10`)

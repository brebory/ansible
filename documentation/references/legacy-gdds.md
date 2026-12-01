# Legacy Game Design Documents (Reference Archive)

> **Precedence Rule:** Newer decisions locked in [`GLOSSARY.md`](../../GLOSSARY.md), ADRs (`documentation/adr/`), and Wayfinder resolutions (`documentation/wayfinder/resolutions/`) always supersede these legacy documents. Treat the items below as historical inspiration and source material to selectively merge into the current Ansible design.

---

## 1. Ansible: Game Design Document (2016)

- **Source:** Google Drive — [Ansible: Game Design Document](https://docs.google.com/document/d/1jPnWeKTo4MBauenU0DNoaCRpK6Ne6vPzi3OCX9oVahA/edit)
- **Dates:** Created 2016-12-04 · Last modified 2020-03-12
- **Original Concept:** Space exploration roguelike CCG with three core loops: base management, FTL-style node expeditions, and grid-based tactical card combat. *(Superseded by the current PS1-era cinematic line-up RPG + neon spaghetti western outpost direction.)*

### Design & Art Touchstones Worth Keeping
- **Gameplay Inspirations:** *Darkest Dungeon*, *FTL: Faster than Light*, *Mobius Final Fantasy*, *Pathfinder Adventures*, *Middle Manager of Justice*, *Duelyst*, *Hearthstone*.
- **Visual Inspirations:** *Bastion*, *Darkest Dungeon*, *Jodorowsky's Dune*, *Moebius* (blended today with Neon Spaghetti Western styling).

### Ideas to Merge Into Active Wayfinder Maps
| Legacy Idea | Target Wayfinder Map / Ticket | Notes |
| :--- | :--- | :--- |
| **Class identity via class-exclusive effects** (distinct mechanical hooks per class rather than generic stat swaps) | Map `#6` — Ticket `#8` (Drifter battle classes, skill kits & status/trigger taxonomy) | Applies to Battle Class kits, triggers, and Cylinder AP roles. |
| **Upgradeable home facilities** (recruitment, resource generation, roster capacity) | Map `#21` — Tickets `#22`, `#23`, `#24` (Ansible outpost & research) | Maps onto Ansible structures advancing as expedition time passes. |
| **Dual training loops:** *Active* simulated training battles vs. *Passive* timed training (Drifter occupied while training) | Map `#21` (Outpost) & Map `#11` (Drifters/Roster) | Fits naturally with passage-of-time mechanics and multi-role Drifter assignment. |
| **Expedition stakes / roster mortality** (originally permadeath on expeditions) | Map `#16` — Ticket `#17` (Expedition lifecycle) & Map `#6` — Ticket `#10` (Injury/wipe outcomes) | Re-evaluate whether to use injuries/recovery vs. permadeath. |
| **Opt-in asynchronous multiplayer & quick co-op** | Map `#26` — Tickets `#27`, `#28` (Shared Drifter Squads) | Evolved into async Shared Squad borrowing with daily-capped rewards. |

---

## 2. Ansible Text — Game Design Document (2019)

- **Source:** Google Drive — [Ansible Text - Game Design Document](https://docs.google.com/document/d/1ANkg1HFQZ4oo4xV57Z_tZEuLkn_Yre_wY4m4riZv40Y/edit)
- **Companion Repo:** `snackpackgames/ansible-text-specifications` (PlantUML state/class specs; already the origin of our 7-stage **Turn Pipeline**).
- **Dates:** Created 2019-06-26 · Last modified 2020-03-20
- **Original Concept:** Standalone space text-adventure with a data-driven turn-based battle system. *(Now planned to fold directly into the narrative scene component of Expeditions rather than shipping as a separate project.)*

### Narrative & Literary Inspirations
- *Inkle's Sorcery!* series, *A Dark Room*, *Insignificant Little Vermin* (EGameBook), and Aaron Reed's *Subcutanean*.

### Ideas to Merge Into Active Wayfinder Maps
| Legacy Idea | Target Wayfinder Map / Ticket | Notes |
| :--- | :--- | :--- |
| **Hierarchical Scene → POI → Action → Choice → Development model:** Rooms/Scenes hold typed POIs (`Enemies`, `Features`, `Items`, `NPCs`, `Transitions`). Contextual Actions are gated by inventory, prior `Choices`, and `Developments`. Lasting actions record a `Choice` that triggers `Developments` mutating future POIs/Scenes. | Map `#16` — Ticket `#19` (Narrative scene structure, Drifter stat/role checks & combat handoffs) | Strong blueprint for Expedition POI narrative encounters with Drifter skill/role checks and combat triggers. |
| **Three-tier item scope:** `Consumable` (limited uses), `Permanent` (reusable gear/tools), and `Scene-Temporary` (narrative items scoped to one encounter/POI that don't clutter permanent inventory). | Map `#16` — Ticket `#19` (Narrative scenes) & Map `#6` fog (Consumable battle items) | Clean separation between Expedition/POI key items and persistent cargo. |
| **Combat `Situation` modifiers:** Encounter-level environmental conditions (e.g., high ground, rough terrain, hazard zones) granting tactical advantages/disadvantages during turns. | Map `#6` fog (POI-linked environmental hazards & encounter modifiers) | Pairs well with Star Map POI variety (e.g., Scrap Nebula, Derelict Saloon, Bandit Relay). |
| **Data-driven composable assets** (originally Unity ScriptableObjects) | Map `#1` (Core Architecture) & Map `#6` / `#16` | Maps cleanly onto Godot `Resource` / JSON definitions mirrored in Rust `sim-core`. |

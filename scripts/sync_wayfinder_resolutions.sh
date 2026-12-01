#!/usr/bin/env bash
# Sync locally recorded Wayfinder ticket resolutions to GitHub Issues on snackpackgames/ansible.
# Safe to re-run: only comments/closes issues that are still open, then idempotently updates Map bodies.
set -euo pipefail

REPO="snackpackgames/ansible"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

sync_ticket() {
  local issue_num="$1"
  local label="$2"
  local doc_path="$3"

  local state
  state="$(gh api "repos/$REPO/issues/$issue_num" --jq .state)"
  if [[ "$state" == "closed" ]]; then
    echo "==> Ticket #$issue_num ($label) is already closed on GitHub; skipping."
    return
  fi

  echo "==> Syncing resolution for #$issue_num ($label)..."
  gh api -X POST "repos/$REPO/issues/$issue_num/comments" \
    -F body="@$doc_path" >/dev/null
  gh api -X PATCH "repos/$REPO/issues/$issue_num" -f state=closed -f state_reason=completed >/dev/null
}

sync_ticket 3 "[Research] Godot 4 Compatibility renderer WebGL2 export & nakama-godot WebSocket auth on browser and mobile" \
  "$ROOT_DIR/documentation/wayfinder/resolutions/0003-godot4-webgl2-nakama-websocket-auth.md"

sync_ticket 4 "[Grilling] Authoritative vs. optimistic client-server boundaries for offline-tolerant mobile play" \
  "$ROOT_DIR/documentation/wayfinder/resolutions/0004-authoritative-vs-optimistic-client-server-boundaries.md"

sync_ticket 7 "[Grilling] Combat turn order model, action economy, and squad size" \
  "$ROOT_DIR/documentation/wayfinder/resolutions/0007-combat-turn-order-action-economy-squad-size.md"

sync_ticket 8 "[Grilling] Drifter battle classes, skill kits, and status/trigger taxonomy" \
  "$ROOT_DIR/documentation/wayfinder/resolutions/0008-drifter-battle-classes-skills-statuses-triggers.md"

echo "==> Updating Map #1 Decisions-so-far with #3 and #4..."
MAP1_TMP="$(mktemp)"
gh api "repos/$REPO/issues/1" --jq '.body' > "$MAP1_TMP"
python3 - "$MAP1_TMP" <<'PY'
import sys
p = sys.argv[1]
text = open(p).read()
marker = "<!-- the index — one line per closed ticket: enough to judge relevance, then zoom the link for the detail the ticket holds -->"
entries = [
    "- [[Research] Godot 4 Compatibility renderer WebGL2 export & nakama-godot WebSocket auth on browser and mobile](https://github.com/snackpackgames/ansible/issues/3) — Confirmed `gl_compatibility` + single-threaded Web export (`thread_support=false`, WebAudio `Sample` mode w/ pre-baked FX & gesture unlock), dual VRAM `.pck` duplication guardrails (vertex-color/WebP + Brotli), Compatibility lighting/shader limits, pure-GDScript `heroiclabs/nakama-godot` with stateless HTTPS `client.rpc_async` for turn RPCs + `NakamaSocket` (`wss://`) for push events, UUID device auth (never `OS.get_unique_id()`), email/social linking for Safari 7-day ITP eviction, and 2-token `NakamaSession.new(token, refresh_token)` restore + resume backoff (`documentation/wayfinder/resolutions/0003-godot4-webgl2-nakama-websocket-auth.md`).",
    "- [[Grilling] Authoritative vs. optimistic client-server boundaries for offline-tolerant mobile play](https://github.com/snackpackgames/ansible/issues/4) — Checkpoint-synced Battles via unified `ansible_battle_commit` (0 ms local play from server-issued `battle_seed` + local Action Log crash save + full Rust `sim-core` replay at battle end); forfeit on matching-`sim_version` mismatch, safe `version_mismatch` checkpoint reset on patch rollouts, server-wins Nakama conditional writes on cross-device conflicts; all non-battle mutations strictly server-authoritative with read-only offline browsing; sandboxed non-syncing Offline Demo mode for unauthenticated launch (`documentation/wayfinder/resolutions/0004-authoritative-vs-optimistic-client-server-boundaries.md`).",
]
changed = False
for entry in entries:
    if entry not in text:
        assert marker in text, "Decisions-so-far marker not found in Map #1"
        text = text.replace(marker, marker + "\n\n" + entry, 1)
        changed = True
if changed:
    open(p, "w").write(text)
PY
gh api -X PATCH "repos/$REPO/issues/1" -F body="@$MAP1_TMP" >/dev/null
rm -f "$MAP1_TMP"

echo "==> Updating Map #6 Decisions-so-far with #8 (preserving existing entries such as #7 and #9)..."
MAP6_TMP="$(mktemp)"
gh api "repos/$REPO/issues/6" --jq '.body' > "$MAP6_TMP"
python3 - "$MAP6_TMP" <<'PY'
import sys
p = sys.argv[1]
text = open(p).read()
needle = "https://github.com/snackpackgames/ansible/issues/8"
entry = "- [[Grilling] Drifter battle classes, skill kits, and status/trigger taxonomy](https://github.com/snackpackgames/ansible/issues/8) — 5 launch Battle Classes (`Gunslinger`, `Vanguard`, `Shaman`, `Bounty Hunter`, `Demolitionist`) split from `OutpostRole`; core menu (`Attack`/`Skills`/`Guard`/`Item`/`Flee`) + swappable 3-of-6 skill loadout & 1→3-of-6 passives tree (no player cooldowns); 4-stat scaling (`grit`/`aim`/`tech`/`speed`) with bounded Hit/Evasion RNG & 75/100/125% CTB recovery tiers; 11 statuses (`Burn`/`Shock` stack 3x; buffs/stances expire start-of-next-turn; debuffs expire end-of-turn) + numeric Holo-Shield; 6 reactive trigger hooks (max 1 proc/passive/action, depth-2 FIFO); 5 enemy target modes (`Single`/`Splash`/`Row`/`All`/`Ricochet`); 4th borrowed Guest is player-controlled (`4/5` starting Cylinder AP); data-driven `SkillDef`/`StatusInstance`/`BattleEvent` schema."
if needle not in text:
    anchor = "## Not yet specified"
    assert anchor in text, "Not yet specified heading not found in Map #6"
    text = text.replace(anchor, entry + "\n\n" + anchor, 1)
    open(p, "w").write(text)
PY
gh api -X PATCH "repos/$REPO/issues/6" -F body="@$MAP6_TMP" >/dev/null
rm -f "$MAP6_TMP"

echo "Done! Synced resolutions (#3, #4, #7, #8) and updated Maps #1 & #6 on GitHub."

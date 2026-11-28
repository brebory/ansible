# Playtesting & Video Capture Guide

Ansible ships with two complementary agent/human playtesting layers modeled after `snackpackgames/fiber`:

## 1. Live Interactive Runtime Control (`godot-mcp-runtime`)

[`.mcp.json`](../.mcp.json) configures [`Erodenn/godot-mcp-runtime`](https://github.com/Erodenn/godot-mcp-runtime) (`npx -y godot-mcp-runtime`) with zero-footprint transient bridge injection (nothing committed into `client/addons/`).

### Quick Verification
```bash
bash scripts/setup_mcp.sh
```

### Driving the Battle Prototype via MCP
1. Launch the project: `run_project` pointing at `client/`.
2. Inspect visible Neon Spaghetti Western HUD controls via UI discovery (`SaloonCommandDeck`, `SkillButton_0`..`SkillButton_3`, `TargetBtn_*`, `FireActionButton`, `RecolorSquadButton`).
3. Click skills/targets, toggle shader palettes (`RecolorSquadButton` / `R`), inspect live `BattleEngine` state via `run_script`, and take screenshots.
4. Call `stop_project` when done — `.mcp/` cleans itself up automatically.

## 2. Automated Playtest Video Capture (`ffmpeg` + Godot MovieWriter / Xvfb)

Use [`scripts/record_playtest.sh`](../scripts/record_playtest.sh) to capture reviewable H.264 `.mp4`, `.gif`, and PNG keyframes under `playtest-captures/` (gitignored).

### Deterministic Capture (Recommended for CI & Headless Review)
Uses Godot's `--write-movie` (`--fixed-fps`) driven by [`AutoPlaytestDriver`](../client/scripts/playtest/auto_playtest_driver.gd) (`--auto-playtest --auto-quit`), then transcodes via `ffmpeg`:

```bash
bash scripts/record_playtest.sh --mode movie --fps 20 --max-frames 520
```

### Live Display / Xvfb Capture (For Live `godot-mcp-runtime` Sessions)
Captures a real-time Xvfb display stream via `ffmpeg -f x11grab` (Linux only):

```bash
bash scripts/record_playtest.sh --mode x11grab --duration 20 --fps 24
```

## 3. Windows Local Ergonomics & GUT Headless Tests

- **Running tests on Windows**:
  - Git Bash: `bash scripts/test.sh --godot-only --strict`
  - PowerShell: `powershell -File scripts/test.ps1 --godot-only --strict`
  - `scripts/lib/find_godot.sh` automatically discovers `Godot*_console.exe` under `C:\Program Files\Godot\`, `GODOT_BIN`, or `GODOT_PATH`.
- **GUT v9.5.0 headless suite**:
  - Configured in [`client/.gutconfig.json`](../client/.gutconfig.json) with [`client/tests/gut_post_run.gd`](../client/tests/gut_post_run.gd) enforcing non-zero exit when 0 tests run or any test fails.
- **`godot-mcp-runtime` on Windows**:
  - `godot-mcp-runtime` reads `GODOT_PATH` (not `GODOT_BIN`) and only auto-probes `C:\Program Files\Godot\Godot.exe` when `godot` is not on `PATH`. Set `GODOT_PATH` to the GUI executable (for example `C:\Program Files\Godot\Godot_v4.5.1-stable_win64.exe`).
  - In PowerShell, invoke `npx.cmd` (or run `npx` inside Git Bash) if `npx.ps1` is blocked by ExecutionPolicy.


#!/usr/bin/env bash
# Record Ansible Godot 4 playtest footage via MovieWriter (deterministic) or Xvfb + x11grab,
# then transcode to reviewable H.264 MP4, lightweight GIF, and PNG keyframes via ffmpeg.
#
# Usage:
#   bash scripts/record_playtest.sh [--mode movie|x11grab] [--out-dir playtest-captures] [--fps 24] [--max-frames 480] [--duration 20]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=scripts/lib/find_godot.sh
source "$ROOT_DIR/scripts/lib/find_godot.sh"

MODE="movie"
OUT_DIR="$ROOT_DIR/playtest-captures"
FPS=24
MAX_FRAMES=480
DURATION=20

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode|--out-dir|--fps|--max-frames|--duration)
      if [[ $# -lt 2 ]]; then
        echo "ERROR: $1 requires a value." >&2
        exit 1
      fi
      case "$1" in
        --mode) MODE="$2" ;;
        --out-dir) OUT_DIR="$2" ;;
        --fps) FPS="$2" ;;
        --max-frames) MAX_FRAMES="$2" ;;
        --duration) DURATION="$2" ;;
      esac
      shift 2
      ;;
    *) echo "Unknown arg: $1" >&2; exit 1 ;;
  esac
done

set +e
GODOT_BIN="$(find_godot_bin)"
GODOT_RC=$?
set -e

if [[ "$GODOT_RC" -eq 2 ]]; then
  echo "ERROR: Configured GODOT_BIN/GODOT_PATH is invalid or not executable." >&2
  exit 1
elif [[ "$GODOT_RC" -ne 0 || -z "${GODOT_BIN:-}" ]]; then
  echo "ERROR: Godot 4.5+ binary not found (set GODOT_BIN or GODOT_PATH)." >&2
  exit 1
fi

if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "ERROR: ffmpeg is required" >&2
  exit 1
fi

if [[ -z "$OUT_DIR" ]]; then
  echo "ERROR: --out-dir must not be empty." >&2
  exit 1
fi
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    if command -v cygpath >/dev/null 2>&1; then
      OUT_DIR="$(cygpath -u "$OUT_DIR")"
    fi
    ;;
esac
mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
STAMP="$(date +%Y%m%d_%H%M%S)"
MP4_OUT="$OUT_DIR/ansible_battle_playtest_${STAMP}.mp4"
GIF_OUT="$OUT_DIR/ansible_battle_playtest_${STAMP}.gif"

to_godot_path() {
  local p="$1"
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
      if command -v cygpath >/dev/null 2>&1; then
        cygpath -w "$p"
        return 0
      fi
      ;;
  esac
  printf '%s\n' "$p"
}

run_with_display() {
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*|Darwin*)
      "$@"
      ;;
    *)
      if [[ -n "${DISPLAY:-}" ]]; then
        "$@"
      elif command -v xvfb-run >/dev/null 2>&1; then
        xvfb-run -a -s "-screen 0 1280x720x24" env LIBGL_ALWAYS_SOFTWARE=1 "$@"
      else
        echo "ERROR: DISPLAY is unset and xvfb-run is not installed." >&2
        return 1
      fi
      ;;
  esac
}

CLIENT_PATH_FOR_GODOT="$(to_godot_path "$ROOT_DIR/client")"

if [[ "$MODE" == "movie" ]]; then
  RAW_AVI="$OUT_DIR/raw_${STAMP}.avi"
  RAW_AVI_FOR_GODOT="$(to_godot_path "$RAW_AVI")"
  echo "==> Recording deterministic playtest via Godot MovieWriter (${FPS}fps, max ${MAX_FRAMES} frames)..."
  echo "    Godot: $GODOT_BIN"

  # Import assets first if .godot cache doesn't exist yet
  if [[ ! -f "$ROOT_DIR/client/.godot/global_script_class_cache.cfg" ]]; then
    "$GODOT_BIN" --headless --path "$CLIENT_PATH_FOR_GODOT" --import --quit
  fi

  run_with_display "$GODOT_BIN" \
    --path "$CLIENT_PATH_FOR_GODOT" \
    --rendering-driver opengl3 \
    --audio-driver Dummy \
    --resolution 1280x720 \
    --write-movie "$RAW_AVI_FOR_GODOT" \
    --fixed-fps "$FPS" \
    --quit-after "$MAX_FRAMES" \
    -- --auto-playtest --auto-quit

  if [[ ! -s "$RAW_AVI" ]]; then
    echo "ERROR: MovieWriter produced no output at $RAW_AVI" >&2
    exit 1
  fi

  echo "==> Transcoding to H.264 MP4 + GIF + review keyframes via ffmpeg..."
  ffmpeg -y -hide_banner -loglevel error \
    -i "$RAW_AVI" \
    -c:v libx264 -pix_fmt yuv420p -preset fast -crf 21 \
    -movflags +faststart "$MP4_OUT"

  ffmpeg -y -hide_banner -loglevel error \
    -i "$MP4_OUT" \
    -vf "fps=10,scale=640:-1:flags=lanczos,split[s0][s1];[s0]palettegen=max_colors=128[p];[s1][p]paletteuse=dither=bayer" \
    "$GIF_OUT"

  rm -f "$RAW_AVI"

elif [[ "$MODE" == "x11grab" ]]; then
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*|Darwin*)
      echo "ERROR: --mode x11grab requires Linux X11/Xvfb; use --mode movie on Windows/macOS." >&2
      exit 1
      ;;
  esac
  if ! command -v Xvfb >/dev/null 2>&1; then
    echo "ERROR: Xvfb is required for --mode x11grab." >&2
    exit 1
  fi

  echo "==> Recording live playtest session via Xvfb + ffmpeg x11grab (${DURATION}s @ ${FPS}fps)..."
  XVFB_DISPLAY=":99"
  Xvfb "$XVFB_DISPLAY" -screen 0 1280x720x24 >/dev/null 2>&1 &
  XVFB_PID=$!
  trap 'kill "$XVFB_PID" 2>/dev/null || true' EXIT
  sleep 1

  DISPLAY="$XVFB_DISPLAY" LIBGL_ALWAYS_SOFTWARE=1 "$GODOT_BIN" \
    --path "$CLIENT_PATH_FOR_GODOT" \
    --rendering-driver opengl3 \
    --audio-driver Dummy \
    --resolution 1280x720 \
    -- --auto-playtest --auto-quit >/dev/null 2>&1 &
  GODOT_PID=$!
  sleep 1.5

  ffmpeg -y -hide_banner -loglevel error \
    -video_size 1280x720 -framerate "$FPS" -f x11grab -i "${XVFB_DISPLAY}.0" \
    -t "$DURATION" \
    -c:v libx264 -pix_fmt yuv420p -preset fast -crf 21 \
    -movflags +faststart "$MP4_OUT"

  kill "$GODOT_PID" 2>/dev/null || true

  ffmpeg -y -hide_banner -loglevel error \
    -i "$MP4_OUT" \
    -vf "fps=10,scale=640:-1:flags=lanczos,split[s0][s1];[s0]palettegen=max_colors=128[p];[s1][p]paletteuse=dither=bayer" \
    "$GIF_OUT"
else
  echo "Unknown mode: $MODE (use 'movie' or 'x11grab')" >&2
  exit 1
fi

# Extract evenly-spaced PNG keyframes for instant visual inspection
FRAMES_DIR="$OUT_DIR/keyframes_${STAMP}"
mkdir -p "$FRAMES_DIR"
ffmpeg -y -hide_banner -loglevel error -i "$MP4_OUT" -vf "fps=0.35" -frames:v 6 "$FRAMES_DIR/frame_%02d.png"

echo ""
echo "Playtest capture complete:"
echo "  MP4:       $MP4_OUT"
echo "  GIF:       $GIF_OUT"
echo "  Keyframes: $FRAMES_DIR/"
ls -lh "$MP4_OUT" "$GIF_OUT" "$FRAMES_DIR"

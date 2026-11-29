#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# shellcheck source=scripts/lib/find_godot.sh
source "$ROOT_DIR/scripts/lib/find_godot.sh"

STRICT=0
if [[ "${CI:-}" == "true" || "${CI:-}" == "1" || "${REQUIRE_GODOT:-0}" == "1" ]]; then
  STRICT=1
fi

RUN_ALL=1
RUN_RUST=0
RUN_WASM=0
RUN_GO=0
RUN_GODOT=0
GUT_EXTRA_ARGS=()

usage() {
  cat <<'EOF'
Usage: bash scripts/test.sh [options] [-- <extra-gut-args>...]

Options:
  --strict           Fail loudly if Godot is missing (also enabled by CI=true/1 or REQUIRE_GODOT=1)
  --rust-only        Run Rust fmt, clippy, and cargo test only
  --wasm-only        Build and verify sim_core.wasm only
  --go-only          Run Go vet and Go wazero bridge tests only
  --godot-only       Run Godot GUT headless tests only
  --gut-args <args>  Extra space-separated arguments forwarded to gut_cmdln.gd
  -h, --help         Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --strict)
      STRICT=1
      shift
      ;;
    --rust-only)
      RUN_ALL=0
      RUN_RUST=1
      shift
      ;;
    --wasm-only)
      RUN_ALL=0
      RUN_WASM=1
      shift
      ;;
    --go-only)
      RUN_ALL=0
      RUN_GO=1
      shift
      ;;
    --godot-only)
      RUN_ALL=0
      RUN_GODOT=1
      shift
      ;;
    --gut-args)
      if [[ $# -lt 2 ]]; then
        echo "ERROR: --gut-args requires a value." >&2
        exit 1
      fi
      read -r -a _split_gut_args <<< "$2"
      GUT_EXTRA_ARGS+=("${_split_gut_args[@]}")
      shift 2
      ;;
    --)
      shift
      GUT_EXTRA_ARGS+=("$@")
      break
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ "$RUN_ALL" -eq 1 ]]; then
  RUN_RUST=1
  RUN_WASM=1
  RUN_GO=1
  RUN_GODOT=1
fi

if [[ "$RUN_RUST" -eq 1 ]]; then
  echo "=========================================="
  echo " 1/4 Rust sim-core fmt, clippy & unit tests"
  echo "=========================================="
  cargo fmt --manifest-path sim-core/Cargo.toml --all -- --check
  cargo clippy --manifest-path sim-core/Cargo.toml --all-targets -- -D warnings
  cargo test --manifest-path sim-core/Cargo.toml
fi

if [[ "$RUN_WASM" -eq 1 ]]; then
  echo "=========================================="
  echo " 2/4 Build Rust WASM module"
  echo "=========================================="
  bash scripts/build_wasm.sh
  if [[ ! -s "server/assets/sim_core.wasm" ]]; then
    echo "ERROR: server/assets/sim_core.wasm is missing or empty after build_wasm.sh." >&2
    exit 1
  fi
fi

if [[ "$RUN_GO" -eq 1 ]]; then
  echo "=========================================="
  echo " 3/4 Nakama Go + wazero WASM bridge tests"
  echo "=========================================="
  (cd server && go vet ./... && go test -v ./...)
fi

if [[ "$RUN_GODOT" -eq 1 ]]; then
  echo "=========================================="
  echo " 4/4 Godot headless GUT tests"
  echo "=========================================="
  set +e
  GODOT_BIN="$(find_godot_bin)"
  GODOT_RC=$?
  set -e

  if [[ "$GODOT_RC" -eq 2 ]]; then
    echo "ERROR: Configured GODOT_BIN/GODOT_PATH is invalid or not executable." >&2
    exit 1
  elif [[ "$GODOT_RC" -ne 0 || -z "${GODOT_BIN:-}" ]]; then
    if [[ "$STRICT" -eq 1 ]]; then
      echo "ERROR: Godot 4.5+ binary not found (set GODOT_BIN or GODOT_PATH). Failing in strict/CI mode." >&2
      exit 1
    fi
    echo "WARNING: Godot binary not found (set GODOT_BIN or GODOT_PATH); skipping Godot headless tests."
  else
    echo "Using Godot: $GODOT_BIN ($("$GODOT_BIN" --version))"
    CACHE_CFG="client/.godot/global_script_class_cache.cfg"
    if [[ ! -f "$CACHE_CFG" ]] || ! grep -q '"GutTest"' "$CACHE_CFG"; then
      echo "==> Importing Godot project to populate GUT class cache..."
      "$GODOT_BIN" --headless --path client --import --quit
      if [[ ! -f "$CACHE_CFG" ]] || ! grep -q '"GutTest"' "$CACHE_CFG"; then
        echo "ERROR: Godot import did not register GutTest in $CACHE_CFG." >&2
        exit 1
      fi
    fi

    GUT_LOG="$(mktemp)"
    trap 'rm -f "$GUT_LOG"' EXIT

    set +e
    "$GODOT_BIN" --headless --path client -s res://addons/gut/gut_cmdln.gd -gexit ${GUT_EXTRA_ARGS[@]+"${GUT_EXTRA_ARGS[@]}"} 2>&1 | tee "$GUT_LOG"
    GUT_RC=${PIPESTATUS[0]}
    set -e

    if [[ "$GUT_RC" -ne 0 ]]; then
      echo "ERROR: GUT test runner exited with code $GUT_RC." >&2
      exit 1
    fi
    if grep -Eq -- "SCRIPT ERROR:|ERROR: Failed to load script|Ignoring script .* because it does not extend GutTest" "$GUT_LOG"; then
      echo "ERROR: GUT output reported a script load/parse error or ignored test script." >&2
      exit 1
    fi
    if ! grep -q -- "---- All tests passed! ----" "$GUT_LOG"; then
      echo "ERROR: GUT output did not report '---- All tests passed! ----'." >&2
      exit 1
    fi
    if ! grep -Eq -- "^Tests[[:space:]]+[1-9][0-9]*" "$GUT_LOG"; then
      echo "ERROR: GUT executed 0 tests (or missing Tests summary line)." >&2
      exit 1
    fi
    if ! grep -Eq -- "^Passing Tests[[:space:]]+[1-9][0-9]*" "$GUT_LOG"; then
      echo "ERROR: GUT reported 0 passing tests." >&2
      exit 1
    fi
  fi
fi

echo "All checks passed!"

#!/usr/bin/env bash
# Shared Godot 4.5+ binary discovery for Ansible scripts.
# Exit codes for find_godot_bin():
#   0 = found executable Godot binary (printed to stdout)
#   1 = not found via auto-probe
#   2 = explicit GODOT_BIN / GODOT_PATH override is invalid or not executable

_normalize_godot_path() {
  local raw="$1"
  case "$(uname -s)" in
    MINGW*|MSYS*|CYGWIN*)
      if command -v cygpath >/dev/null 2>&1; then
        cygpath -u "$raw"
        return 0
      fi
      ;;
  esac
  printf '%s\n' "$raw"
}

find_godot_bin() {
  local p resolved sibling c localappdata_posix

  if [[ -n "${GODOT_BIN:-}" ]]; then
    p="$(_normalize_godot_path "$GODOT_BIN")"
    if [[ "$p" != */* ]]; then
      resolved="$(command -v "$p" 2>/dev/null || true)"
      if [[ -n "$resolved" ]]; then
        p="$resolved"
      fi
    fi
    if [[ -f "$p" && -x "$p" ]]; then
      printf '%s\n' "$p"
      return 0
    fi
    return 2
  fi

  if [[ -n "${GODOT_PATH:-}" ]]; then
    p="$(_normalize_godot_path "$GODOT_PATH")"
    if [[ "$p" != */* ]]; then
      resolved="$(command -v "$p" 2>/dev/null || true)"
      if [[ -n "$resolved" ]]; then
        p="$resolved"
      fi
    fi
    case "$(uname -s)" in
      MINGW*|MSYS*|CYGWIN*)
        if [[ "$p" == *.exe && "$p" != *_console.exe ]]; then
          sibling="${p%.exe}_console.exe"
          if [[ -f "$sibling" && -x "$sibling" ]]; then
            p="$sibling"
          fi
        fi
        ;;
    esac
    if [[ -f "$p" && -x "$p" ]]; then
      printf '%s\n' "$p"
      return 0
    fi
    return 2
  fi

  for c in \
    "$(command -v godot 2>/dev/null || true)" \
    "$(command -v godot4 2>/dev/null || true)"
  do
    if [[ -n "$c" && -f "$c" && -x "$c" ]]; then
      printf '%s\n' "$c"
      return 0
    fi
  done

  if [[ -n "${HOME:-}" ]]; then
    c="$HOME/.local/bin/godot"
    if [[ -f "$c" && -x "$c" ]]; then
      printf '%s\n' "$c"
      return 0
    fi
  fi

  case "$(uname -s)" in
    Darwin*)
      for c in \
        "/Applications/Godot.app/Contents/MacOS/Godot" \
        "/Applications/Godot_4.app/Contents/MacOS/Godot"
      do
        if [[ -f "$c" && -x "$c" ]]; then
          printf '%s\n' "$c"
          return 0
        fi
      done

      if [[ -n "${HOME:-}" ]]; then
        c="$HOME/Applications/Godot.app/Contents/MacOS/Godot"
        if [[ -f "$c" && -x "$c" ]]; then
          printf '%s\n' "$c"
          return 0
        fi
      fi
      ;;
    MINGW*|MSYS*|CYGWIN*)
      localappdata_posix=""
      if [[ -n "${LOCALAPPDATA:-}" ]] && command -v cygpath >/dev/null 2>&1; then
        localappdata_posix="$(cygpath -u "$LOCALAPPDATA")"
      fi

      for c in \
        "/c/Program Files/Godot/"Godot*_console.exe \
        "/c/Program Files (x86)/Godot/"Godot*_console.exe
      do
        if [[ -f "$c" && -x "$c" ]]; then
          printf '%s\n' "$c"
          return 0
        fi
      done

      if [[ -n "${HOME:-}" ]]; then
        for c in "$HOME/Godot/"Godot*_console.exe; do
          if [[ -f "$c" && -x "$c" ]]; then
            printf '%s\n' "$c"
            return 0
          fi
        done
      fi

      if [[ -n "$localappdata_posix" ]]; then
        for c in \
          "$localappdata_posix/Programs/Godot/"Godot*_console.exe \
          "$localappdata_posix/Microsoft/WinGet/Links/godot.exe"
        do
          if [[ -f "$c" && -x "$c" ]]; then
            printf '%s\n' "$c"
            return 0
          fi
        done
      fi

      for c in \
        "/c/Program Files/Godot/"Godot*.exe \
        "/c/Program Files (x86)/Godot/"Godot*.exe
      do
        if [[ -f "$c" && -x "$c" ]]; then
          printf '%s\n' "$c"
          return 0
        fi
      done

      if [[ -n "${HOME:-}" ]]; then
        for c in "$HOME/Godot/"Godot*.exe; do
          if [[ -f "$c" && -x "$c" ]]; then
            printf '%s\n' "$c"
            return 0
          fi
        done
      fi

      if [[ -n "$localappdata_posix" ]]; then
        for c in "$localappdata_posix/Programs/Godot/"Godot*.exe; do
          if [[ -f "$c" && -x "$c" ]]; then
            printf '%s\n' "$c"
            return 0
          fi
        done
      fi
      ;;
  esac

  return 1
}

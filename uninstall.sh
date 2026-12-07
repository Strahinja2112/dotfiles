#!/usr/bin/env bash
# Undo ./install.sh: put back what it replaced and remove what it added.
#
#   ./uninstall.sh          show the plan and ask once before changing anything
#   ./uninstall.sh --yes    undo without asking
#   ./uninstall.sh --list   only show the plan
#
# For every file or folder the installer puts in place:
#   - if a backup in ~/.config/omarchy-dotfiles-backup/ holds your original, it comes back;
#   - if there was nothing there before, it is removed.
# With no install backup at all it stops and changes nothing.
# The current state is copied to a new "...-uninstall" backup folder first, so this can be
# undone too. Hello Lock, Theme Studio, Tricky Tiles and Softly are left installed (they are
# their own plugins), and so are qt6-5compat, hypr/monitors.lua and hypr/touchpad-control.lua.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
config="$HOME/.config"
backups="$config/omarchy-dotfiles-backup"
mode="${1:-}"
case "$mode" in "" | --yes | --list) ;; *) echo "usage: ./uninstall.sh [--yes|--list]" >&2; exit 2 ;; esac

if [[ -n "${XDG_CONFIG_HOME:-}" && "$(realpath -m "$XDG_CONFIG_HOME")" != "$(realpath -m "$config")" ]]; then
  echo "XDG_CONFIG_HOME is set to $XDG_CONFIG_HOME. These dots only support ~/.config." >&2
  exit 1
fi

# Every path install.sh places, from the same folders it reads.
targets=()
for plugin in "$here"/plugins/*/; do targets+=("$config/omarchy/plugins/$(basename "$plugin")"); done
for dir in "$here"/local/share/*/; do targets+=("$HOME/.local/share/$(basename "$dir")"); done
for bin in "$here"/local/bin/*; do targets+=("$HOME/.local/bin/$(basename "$bin")"); done
for file in "$here"/hypr/*.lua; do targets+=("$config/hypr/$(basename "$file")"); done
targets+=("$config/fastfetch/config.jsonc" "$config/fastfetch/dashboard.py" "$config/foot/foot.ini"
  "$config/omarchy/glass.json" "$config/omarchy/recess.json" "$config/omarchy/shell.json")

# Install backups, oldest first (by when each was written; nothing touches one later).
# Skip our own.
runs=()
if [[ -d "$backups" ]]; then
  while IFS= read -r dir; do
    [[ "$dir" == *-uninstall ]] || runs+=("$dir")
  done < <(find "$backups" -mindepth 1 -maxdepth 1 -type d -printf '%T@ %p\n' | sort -n | cut -d' ' -f2-)
fi

# Starship was added after the initial installer release.
starship_run=""
for dir in "${runs[@]}"; do
  if [[ -f "$dir/starship-installed" ]]; then
    starship_run="$dir"
    targets+=("$config/starship.toml")
    break
  fi
done

# original_of <path> -> the oldest backup copy of it, or nothing. Only the first install saw
# your own files; a path first backed up by a later run was already ours.
original_of() {
  local rel="${1#"$HOME"/}"
  ((${#runs[@]})) || return 0
  local run="${runs[0]}"
  if [[ "$1" == "$config/starship.toml" ]]; then
    run="$starship_run"
  fi
  [[ ! -e "$run/$rel" ]] || printf '%s' "$run/$rel"
}

restore=() remove=()
for dest in "${targets[@]}"; do
  if [[ -n "$(original_of "$dest")" ]]; then restore+=("$dest")
  elif [[ -e "$dest" ]]; then remove+=("$dest")
  fi
done

if ((${#restore[@]} + ${#remove[@]} == 0)); then
  echo "Nothing to undo: none of these dots are in your home folder."
  exit 0
fi

show() { printf '  %s\n' "${1/#"$HOME"/\~}"; }
if ((${#runs[@]} == 0)); then
  # Without the originals, removing the dots would leave Hyprland and the bar with no config.
  echo "No install backup found in ${backups/#"$HOME"/\~}, so your originals can't be put back." >&2
  echo "Nothing changed. Put the backup folder back there, or restore those files by hand." >&2
  exit 1
fi
echo "Your originals come from: ${runs[0]/#"$HOME"/\~}"
if ((${#restore[@]})); then echo "Put back your original (${#restore[@]}):"; for p in "${restore[@]}"; do show "$p"; done; fi
if ((${#remove[@]})); then echo "Remove, it wasn't there before (${#remove[@]}):"; for p in "${remove[@]}"; do show "$p"; done; fi
echo "Left alone: Hello Lock, Theme Studio, Tricky Tiles, Softly, qt6-5compat, monitors.lua, touchpad-control.lua."

[[ "$mode" != --list ]] || exit 0
if [[ "$mode" != --yes ]]; then
  read -r -p "Continue? [y/N] " answer || answer=""
  [[ "$answer" == [yY]* ]] || { echo "Nothing changed."; exit 0; }
fi

# Keep today's state first, the same way install.sh does.
mkdir -p "$backups"
keep="$(mktemp -d "$backups/$(date +%Y%m%d-%H%M%S)-XXXX-uninstall")"
for dest in "${restore[@]+"${restore[@]}"}" "${remove[@]+"${remove[@]}"}"; do
  [[ -e "$dest" ]] || continue
  rel="${dest#"$HOME"/}"
  mkdir -p "$keep/$(dirname "$rel")"
  cp -a "$dest" "$keep/$rel"
done

for dest in "${restore[@]+"${restore[@]}"}"; do
  src="$(original_of "$dest")"
  rm -rf -- "$dest"
  mkdir -p "$(dirname "$dest")"
  cp -a "$src" "$dest"
done
for dest in "${remove[@]+"${remove[@]}"}"; do
  rm -rf -- "$dest"
done

echo "Reloading..."
hyprctl reload >/dev/null 2>&1 || true
omarchy restart shell >/dev/null 2>&1 || true

cat <<EOF

Done. The dots as they were a moment ago are in:
  $keep
To also remove the three plugins it added:
  omarchy plugin remove io.github.denonmaryland.theme-studio
  omarchy plugin remove io.github.denonmaryland.tricky-tiles
  omarchy plugin remove io.github.denonmaryland.softly
EOF

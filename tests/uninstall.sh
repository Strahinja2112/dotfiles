#!/usr/bin/env bash
# Test install.sh then uninstall.sh in a throwaway HOME. `omarchy`, `hyprctl`, `pacman` and
# `omarchy-pkg-add` are stand-ins and the environment is emptied first, so the real
# desktop, config and packages are never touched.
#
# Usage: tests/uninstall.sh
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
real_home="$HOME"
real_mark() { stat -c '%Y' "$real_home/.config/hypr" "$real_home/.config/omarchy/shell.json" 2>/dev/null || true; }
before_real="$(real_mark)"
sandbox="$(mktemp -d)"
trap 'rm -rf "$sandbox"' EXIT
home="$sandbox/home"
mkdir -p "$sandbox/bin" "$home"

cat >"$sandbox/bin/omarchy" <<'EOF'
#!/usr/bin/env bash
echo "omarchy $*" >>"$HOME/omarchy.log"
if [[ "${1:-} ${2:-}" == "plugin add" ]]; then
  case "$3" in
    */hello-lock) id=hello-lock ;;
    */omarchy-theme-studio) id=io.github.denonmaryland.theme-studio ;;
    */omarchy-tricky-tiles) id=io.github.denonmaryland.tricky-tiles ;;
    */omarchy-softly) id=io.github.denonmaryland.softly ;;
    *) exit 1 ;;
  esac
  mkdir -p "$HOME/.config/omarchy/plugins/$id" && echo '{}' >"$HOME/.config/omarchy/plugins/$id/manifest.json"
fi
exit 0
EOF
for name in hyprctl pacman omarchy-pkg-add; do
  printf '#!/usr/bin/env bash\necho "%s $*" >>"$HOME/%s.log"\nexit 0\n' "$name" "$name" >"$sandbox/bin/$name"
done
chmod +x "$sandbox/bin/"*

run() { env -i HOME="$home" PATH="$sandbox/bin:/usr/bin:/bin" bash "$@"; }
# Everything in the fake home except logs, backups and the separate plugins.
tree() {
  (cd "$home" && find . \( -path ./.config/omarchy-dotfiles-backup -o -name '*.log' \
      -o -path './.config/omarchy/plugins/hello-lock' -o -path './.config/omarchy/plugins/io.github.*' \) -prune \
    -o -type f -print0 | sort -z | xargs -0 -r sha256sum)
}
pass=0 fail=0
ok() { pass=$((pass + 1)); printf '  ok   %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; [[ -z "${2:-}" ]] || printf '%s\n' "$2" | sed 's/^/       /'; }
same() { [[ "$2" == "$3" ]] && ok "$1" || bad "$1" "$(diff <(printf '%s\n' "$2") <(printf '%s\n' "$3") | head -20)"; }

# A home that already has its own versions of some of the files, like a real Omarchy.
seed() {
  rm -rf "$home"; mkdir -p "$home/.config/hypr" "$home/.config/omarchy/plugins/mine" "$home/.config/foot" "$home/.local/bin"
  echo "-- my hyprland" >"$home/.config/hypr/hyprland.lua"
  echo "-- my keys" >"$home/.config/hypr/bindings.lua"
  echo "-- my monitors" >"$home/.config/hypr/monitors.lua"
  echo '{"mine": true}' >"$home/.config/omarchy/shell.json"
  echo "my prompt" >"$home/.config/starship.toml"
  echo "my foot" >"$home/.config/foot/foot.ini"
  echo "{}" >"$home/.config/omarchy/plugins/mine/manifest.json"
  echo "my script" >"$home/.local/bin/my-own-script"
}

echo "install, then uninstall"
seed; start="$(tree)"
run "$repo/install.sh" --yes >/dev/null
[[ "$(tree)" != "$start" ]] && ok "install changed the home" || bad "install changed the home"
[[ -d "$home/.config/omarchy/plugins/denon.shell" ]] && ok "install put the plugins in" || bad "install put the plugins in"
cmp -s "$repo/starship.toml" "$home/.config/starship.toml" && ok "install put the Starship config in" || bad "install put the Starship config in"
before_list="$(tree)"; plan="$(run "$repo/uninstall.sh" --list)"
grep -q "hypr/hyprland.lua" <<<"$plan" && ok "--list shows the plan" || bad "--list shows the plan" "$plan"
same "--list changed nothing" "$before_list" "$(tree)"
run "$repo/install.sh" --yes >/dev/null; twice="$(tree)"
out="$(printf 'n\n' | run "$repo/uninstall.sh")"
same "answering no changes nothing" "$twice" "$(tree)"
grep -q "Nothing changed." <<<"$out" && ok "...and says so" || bad "...and says so" "$out"
run "$repo/uninstall.sh" --yes >/dev/null
same "after two installs, uninstall brings back the first home exactly" "$start" "$(tree)"
grep -q "my monitors" "$home/.config/hypr/monitors.lua" && ok "monitors.lua untouched" || bad "monitors.lua untouched"
[[ -f "$home/.config/omarchy/plugins/io.github.denonmaryland.theme-studio/manifest.json" ]] && ok "separate plugins are left installed" || bad "separate plugins are left installed"
ls -d "$home"/.config/omarchy-dotfiles-backup/*-uninstall >/dev/null 2>&1 && ok "the removed dots were kept in an -uninstall backup" || bad "the removed dots were kept in an -uninstall backup"
[[ -f "$(ls -d "$home"/.config/omarchy-dotfiles-backup/*-uninstall)/.config/omarchy/plugins/denon.shell/manifest.json" ]] && ok "...with the plugins in it" || bad "...with the plugins in it"
out="$(run "$repo/uninstall.sh" --yes)"
grep -q "Nothing to undo" <<<"$out" || grep -q "Put back" <<<"$out" && ok "a second uninstall is harmless" || bad "a second uninstall is harmless" "$out"
same "...and the home still matches" "$start" "$(tree)"

echo "no backup folder"
seed; run "$repo/install.sh" --yes >/dev/null; rm -rf "$home/.config/omarchy-dotfiles-backup"; installed="$(tree)"
out="$(run "$repo/uninstall.sh" --yes 2>&1)" && bad "refuses without the originals" "$out" || ok "refuses without the originals"
grep -q "can't be put back" <<<"$out" && ok "...and says why" || bad "...and says why" "$out"
same "...and changes nothing" "$installed" "$(tree)"

echo "sandbox"
[[ "$(real_mark)" == "$before_real" ]] && ok "the real home was not touched" || bad "the real home was not touched"
printf '\n%d passed, %d failed\n' "$pass" "$fail"
((fail == 0))

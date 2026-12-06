#!/usr/bin/env bash
# Test that install.sh keeps the user's dock settings when it puts Pebble's
# shell.json in place (Omarchy 4.6 saves when the dock shows there). Runs in a
# throwaway HOME with stand-in `omarchy`, `hyprctl`, `pacman` and
# `omarchy-pkg-add`, so the real desktop, config and packages are never touched.
#
# Usage: tests/install-keeps-dock.sh
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
sandbox="$(mktemp -d)"
trap 'rm -rf "$sandbox"' EXIT
home="$sandbox/home"
mkdir -p "$sandbox/bin"

cat >"$sandbox/bin/omarchy" <<'EOF'
#!/usr/bin/env bash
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
  printf '#!/usr/bin/env bash\nexit 0\n' >"$sandbox/bin/$name"
done
chmod +x "$sandbox/bin/"*

run() { env -i HOME="$home" PATH="$sandbox/bin:/usr/bin:/bin" bash "$@"; }
pass=0 fail=0
check() { if eval "$2"; then pass=$((pass + 1)); printf '  ok   %s\n' "$1"; else fail=$((fail + 1)); printf '  FAIL %s\n' "$1"; fi; }
shell_json="$home/.config/omarchy/shell.json"
seed() { rm -rf "$home"; mkdir -p "$home/.config/omarchy"; [[ -z "${1:-}" ]] || printf '%s\n' "$1" >"$shell_json"; }

echo "a home whose shell.json has dock settings"
seed '{"bar": {"id": "omarchy.bar"}, "dock": {"position": "left", "visibility": "hidden", "pinned": ["folio"]}}'
run "$repo/install.sh" --yes >/dev/null
check "Pebble's bar is in place" '[[ $(jq -r .bar.id "$shell_json") == denon.shell ]]'
check "the dock settings are kept" '[[ $(jq -c .dock "$shell_json") == "{\"position\":\"left\",\"visibility\":\"hidden\",\"pinned\":[\"folio\"]}" ]]'
run "$repo/install.sh" --yes >/dev/null
check "...and kept again on a re-run" '[[ $(jq -r .dock.visibility "$shell_json") == hidden ]]'

echo "a home without dock settings"
seed '{"bar": {"id": "omarchy.bar"}}'
run "$repo/install.sh" --yes >/dev/null
check "the repo dock settings are used" '[[ $(jq -c .dock "$shell_json") == "$(jq -c .dock "$repo/omarchy/shell.json")" ]]'

echo "a home with no shell.json, and one that isn't JSON"
seed
run "$repo/install.sh" --yes >/dev/null
check "install works without one" '[[ $(jq -r .bar.id "$shell_json") == denon.shell ]]'
seed 'not json'
run "$repo/install.sh" --yes >/dev/null 2>&1
check "install works with a broken one" '[[ $(jq -r .bar.id "$shell_json") == denon.shell ]]'

echo
echo "$pass passed, $fail failed"
(( fail == 0 ))

#!/bin/bash
# Install the Homebrew packages that the Brewfiles list but this Mac lacks.
#
# Usage: bash brew.sh [--dry-run] [Brewfile ...]
#   Default Brewfiles: Brewfile, then custom/.custom/BrewfileCustom if it exists.
#   --dry-run       Show what would be installed or skipped; change nothing.
#   BREW_UPGRADE=1  Also upgrade outdated entries (off by default).
#
# - Installed entries are left as they are: outdated ones are not upgraded.
#   Installing a new entry can still upgrade a dependency that it needs.
# - A cask whose app, pkg or font is already on this Mac but was not installed
#   by Homebrew (for example, one pushed by MDM) is skipped. All skipped casks
#   are listed at the end.
# - A download that stalls (below 10 KB/s for 30 s) is retried and resumes where
#   it stopped. Set HOMEBREW_CURLRC to use your own curl config instead.

if ! command -v brew >/dev/null 2>&1; then
  echo "brew.sh: Homebrew is not installed" >&2
  exit 1
fi

here="$(cd "$(dirname "$0")" && pwd)"
dry_run=0
files=()
for arg in "$@"; do
  case "$arg" in
    --dry-run) dry_run=1 ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) files+=("$arg") ;;
  esac
done
if [[ ${#files[@]} -eq 0 ]]; then
  files=("$here/Brewfile")
  [[ -f "$here/custom/.custom/BrewfileCustom" ]] && files+=("$here/custom/.custom/BrewfileCustom")
fi

upgrade_flag=--no-upgrade
[[ "${BREW_UPGRADE:-}" == "1" ]] && upgrade_flag=--upgrade

# Homebrew runs curl without a low-speed limit, so a stalled connection (seen
# through a proxy) can hang forever. Homebrew resumes partial downloads.
if [[ -z "${HOMEBREW_CURLRC:-}" ]]; then
  curlrc="$(mktemp)"
  trap 'rm -f "$curlrc"' EXIT
  printf 'speed-limit = 10240\nspeed-time = 30\n' > "$curlrc"
  export HOMEBREW_CURLRC="$curlrc"
fi

skipped=()
failed=()
tilde="~"

# Print "<cask>\t<reason>" for each cask in the Brewfile that Homebrew has not
# installed but whose app, pkg receipt or font already exists on this Mac.
find_foreign_casks() {
  local brewfile="$1" listed installed name json
  local missing=()

  listed="$(brew bundle list --cask --file "$brewfile" 2>/dev/null)" || return 0
  installed=" $(brew list --cask -1 2>/dev/null | tr '\n' ' ') "
  while IFS= read -r name; do
    [[ -z "$name" ]] && continue
    [[ "$installed" == *" ${name##*/} "* ]] || missing+=("$name")
  done <<< "$listed"
  [[ ${#missing[@]} -eq 0 ]] && return 0

  if [[ ! -x /usr/bin/python3 ]]; then
    echo "Warning: /usr/bin/python3 not found, so casks installed outside Homebrew are not detected." >&2
    return 0
  fi

  json="$(mktemp)"
  # One call for all casks; if one cannot be loaded (for example, its tap is not
  # tapped yet), ask for them one at a time and leave the rest to brew bundle.
  if ! brew info --cask --json=v2 "${missing[@]}" > "$json" 2>/dev/null; then
    : > "$json"
    for name in "${missing[@]}"; do
      brew info --cask --json=v2 "$name" >> "$json" 2>/dev/null
      echo >> "$json"
    done
  fi

  /usr/bin/python3 -I - "$json" "${missing[@]}" <<'PY'
import json, os, re, subprocess, sys

path, names = sys.argv[1], sys.argv[2:]
text = open(path).read()
decoder, pos, casks = json.JSONDecoder(), 0, []
while True:
    m = re.compile(r"\S").search(text, pos)
    if not m:
        break
    obj, pos = decoder.raw_decode(text, m.start())
    casks += obj.get("casks", [])

home = os.path.expanduser("~")
app_dirs = ["/Applications", home + "/Applications"]
font_dirs = [home + "/Library/Fonts", "/Library/Fonts"]
receipts = None

def tilde(p):
    return "~" + p[len(home):] if p.startswith(home + "/") else p

def installed_receipts():
    global receipts
    if receipts is None:
        out = subprocess.run(["pkgutil", "--pkgs"], capture_output=True, text=True).stdout
        receipts = out.split()
    return receipts

def matches_receipt(pattern, pkg):
    try:
        return re.fullmatch(pattern, pkg) is not None
    except re.error:
        return pattern == pkg

def target_names(values):
    # An artifact is ["Source.app"] or ["Source.app", {"target": "Name.app"}].
    target = next((v["target"] for v in values if isinstance(v, dict) and "target" in v), None)
    if target:
        return [os.path.basename(target)]
    return [os.path.basename(v) for v in values if isinstance(v, str)]

def evidence(cask):
    artifacts = cask.get("artifacts", [])
    has_pkg = False
    for art in artifacts:
        for kind, values in art.items():
            if kind in ("app", "suite"):
                for n in target_names(values):
                    for d in app_dirs:
                        if os.path.exists(os.path.join(d, n)):
                            return tilde(os.path.join(d, n)) + " exists"
            elif kind == "font":
                for n in target_names(values):
                    for d in font_dirs:
                        if os.path.exists(os.path.join(d, n)):
                            return tilde(os.path.join(d, n)) + " exists"
            elif kind == "pkg":
                has_pkg = True
    if has_pkg:
        for art in artifacts:
            for stanza in art.get("uninstall", []):
                if not isinstance(stanza, dict):
                    continue
                ids = stanza.get("pkgutil") or []
                for pattern in [ids] if isinstance(ids, str) else ids:
                    found = next((p for p in installed_receipts() if matches_receipt(pattern, p)), None)
                    if found:
                        return "pkg receipt " + found + " found"
    return None

for cask in casks:
    name = next((n for n in names
                 if n == cask.get("full_token") or n.split("/")[-1] == cask.get("token")), None)
    reason = evidence(cask) if name else None
    if reason:
        print(name + "\t" + reason)
PY
  rm -f "$json"
}

for brewfile in "${files[@]}"; do
  if [[ ! -f "$brewfile" ]]; then
    echo "Skipping $brewfile: file not found"
    continue
  fi
  echo "==> ${brewfile/#"$HOME"/$tilde}"

  skip_names=""
  while IFS=$'\t' read -r name reason; do
    [[ -z "$name" ]] && continue
    skip_names="$skip_names $name"
    skipped+=("$(basename "$brewfile"): $name ($reason)")
  done < <(find_foreign_casks "$brewfile")
  cask_skip="${HOMEBREW_BUNDLE_CASK_SKIP:-}$skip_names"

  if [[ $dry_run -eq 1 ]]; then
    check_flag=--no-upgrade
    [[ "$upgrade_flag" == --upgrade ]] && check_flag=""
    # shellcheck disable=SC2086
    if HOMEBREW_BUNDLE_CASK_SKIP="$cask_skip" brew bundle check --verbose $check_flag --file "$brewfile"; then
      echo "Nothing to install."
    fi
  elif ! HOMEBREW_BUNDLE_CASK_SKIP="$cask_skip" brew bundle install "$upgrade_flag" --file "$brewfile"; then
    failed+=("$brewfile")
  fi
done

echo
[[ $dry_run -eq 1 ]] && echo "Dry run: nothing was installed."
if [[ ${#skipped[@]} -gt 0 ]]; then
  echo "Skipped casks (already on this Mac, not installed by Homebrew):"
  printf '  %s\n' "${skipped[@]}"
else
  echo "Skipped casks: none"
fi
if [[ ${#failed[@]} -gt 0 ]]; then
  echo "brew bundle reported failures for:"
  printf '  %s\n' "${failed[@]/#"$HOME"/$tilde}"
fi
if [[ "$upgrade_flag" == --no-upgrade ]]; then
  echo "Outdated packages were left as they are (BREW_UPGRADE=1 bash brew.sh upgrades them)."
fi
[[ ${#failed[@]} -eq 0 ]]

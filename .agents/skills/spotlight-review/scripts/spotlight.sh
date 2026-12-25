#!/bin/bash
# Review which folders to add to Spotlight's Search Privacy list.
# Run it from the xdotfiles root: bash .agents/skills/spotlight-review/scripts/spotlight.sh
#
# Usage: bash spotlight.sh [--show-current] [--open [--optional] [--add DIR]...] [--min N]
#        bash spotlight.sh --audit [--min N]
#   (no option)     List the known generated folders (tables below) and how many items
#                   Spotlight has indexed in each. Read-only; needs no sudo.
#   --audit         List folders anywhere that hold at least --min indexed items but
#                   have no subfolder that large, with the change since the previous
#                   audit. It needs no rules, so it also finds new tools, engines and
#                   unpacked downloads. Read-only; needs no sudo.
#   --show-current  Also read the current Search Privacy list (sudo mdutil -P), mark
#                   folders that are excluded or covered by an excluded parent, and
#                   check the staged links: once every staged folder is on the list,
#                   the staging folder is removed.
#   --open          Put links to the Recommended folders in a temporary Finder folder
#                   and open it with System Settings > Spotlight. Click Search Privacy,
#                   select all links in Finder and drag them onto the list: Search
#                   Privacy stores the folders the links point to.
#   --optional      With --open, also link the Optional folders.
#   --add DIR       With --open, also link DIR (repeatable), such as a folder the audit found.
#   --min N         Fewest indexed items for a listed folder (default 2000).
#
# - Spotlight settings are never changed by this script. macOS has no supported
#   command that edits Search Privacy, so folders are added there by hand.
# - Tested on macOS 27.3: an exclusion applies at once and survives deleting and
#   recreating the folder at the same path. While the folder is missing, Search
#   Privacy hides it but keeps it; it can be removed there only when it exists.
#   Removing an exclusion lets Spotlight index the folder again within seconds.
# - Counts come from the Spotlight index (mdfind). They estimate searchable entries,
#   not CPU or disk savings. NO_RESULTS does not prove that a folder is excluded.
# - macOS already skips hidden (dot) folders, ~/Library/Caches and app bundles.
# - keep.txt (../local/keep.txt, git-ignored) lists folders to keep searchable, one per
#   line (~ allowed). Every run reads it and creates it if it is missing: the audit hides
#   these folders unless they grow, the rule scan leaves them out, and --add never links
#   them. SPOTLIGHT_KEEP_FILE=<file> reads another file instead.
# - --audit keeps its last snapshot in ${XDG_STATE_HOME:-~/.local/state}/spotlight-review.
# - SPOTLIGHT_VOLUME_CONFIG=<file> reads a list exported in another terminal with
#   sudo mdutil -P /System/Volumes/Data > <file>, instead of running sudo here.
# - Part of the agent skill spotlight-review: see ../SKILL.md.

# Fixed folders: "recommended|optional" | path | reason.
fixed=(
  "recommended|$HOME/Library/Android/sdk|Android SDK (Android Studio manages it)"
  "recommended|$HOME/Library/Developer/Xcode/DerivedData|Xcode build output"
  "recommended|$HOME/Library/Developer/Xcode/iOS DeviceSupport|Xcode device symbols"
  "optional|$HOME/Library/Developer/CoreSimulator|iOS Simulator devices and runtimes"
  "optional|$HOME/Library/Application Support/Microsoft Edge|Edge profile data"
  "optional|$HOME/Library/Application Support/Chromium|Chromium profile data"
  "optional|/Applications/Unity/Hub/Editor|Unity Editor installs"
)

# Project roots searched for generated folders. Missing roots are skipped.
project_roots=("$HOME/UnityProjects" "$HOME/Projects" "$HOME/Playground" "$HOME/Utils")

# Generated folders: name (any case) | files that mark the parent as a matching
# project | "known" (listed whatever its count) or "-" (needs --min items) | reason.
generated=(
  "Library|ProjectSettings|known|Unity project cache"
  "build|build.gradle build.gradle.kts settings.gradle settings.gradle.kts pubspec.yaml package.json CMakeLists.txt ProjectSettings|-|build output"
  "Pods|Podfile|-|CocoaPods dependencies"
  "node_modules|package.json|-|npm dependencies"
  "target|Cargo.toml pom.xml|-|Cargo or Maven build output"
  "out|package.json build.gradle build.gradle.kts tsconfig.json|-|build output"
  "dist|package.json pyproject.toml setup.py|-|build output"
  "vendor|composer.json go.mod Gemfile|-|vendored dependencies"
)

settings_url="x-apple.systempreferences:com.apple.Spotlight-Settings.extension"
tilde="~"
show_current=0
open_settings=0
with_optional=0
audit=0
adds=()
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/spotlight-review"
stage="${TMPDIR:-/tmp}"; stage="${stage%/}/spotlight-privacy"
min_items="${SPOTLIGHT_MIN_ITEMS:-2000}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --show-current) show_current=1 ;;
    --open) open_settings=1 ;;
    --min) min_items="$2"; shift ;;
    --optional) with_optional=1 ;;
    --audit) audit=1 ;;
    --add)
      if [[ ! -d "${2:-}" ]]; then echo "spotlight.sh: --add needs an existing folder: ${2:-}" >&2; exit 2; fi
      adds+=("$(cd "$2" && pwd -P)"); shift ;;
    -h|--help) sed -n '2,/^$/p' "$0"; exit 0 ;;
    *) echo "spotlight.sh: unknown option $1" >&2; exit 2 ;;
  esac
  shift
done
if ! [[ "$min_items" =~ ^[0-9]+$ ]]; then
  echo "spotlight.sh: --min needs a number" >&2
  exit 2
fi
if [[ ${#adds[@]} -gt 0 && $open_settings -eq 0 ]]; then
  echo "spotlight.sh: --add works only with --open" >&2
  exit 2
fi

# keep.txt: folders to keep searchable. Read on every run; created if missing.
keep_file="${SPOTLIGHT_KEEP_FILE:-$(cd "$(dirname "$0")/.." && pwd)/local/keep.txt}"
if [[ ! -f "$keep_file" ]]; then
  mkdir -p "$(dirname "$keep_file")"
  printf '%s\n' "# Folders to keep searchable in Spotlight, one per line (~ allowed)." \
    "# spotlight.sh hides them from the audit unless they grow, leaves them out of the" \
    "# rule scan and never links them. Git-ignored: it names private folders." > "$keep_file"
  echo "Created ${keep_file/#"$HOME"/$tilde}"
fi
keeps=()
while IFS= read -r k || [[ -n "$k" ]]; do
  [[ "$k" =~ ^[[:space:]]*(#|$) ]] && continue
  k="${k#"${k%%[![:space:]]*}"}"; k="${k%"${k##*[![:space:]]}"}"
  [[ "$k" == "~"* ]] && k="$HOME${k#\~}"
  k="${k%/}"
  [[ -d "$k" ]] && k="$(cd "$k" && pwd -P)"
  keeps+=("$k")
done < "$keep_file"
keep_note="keep.txt: ${#keeps[@]} folders (${keep_file/#"$HOME"/$tilde})"

# Print the keep.txt entry that covers a path; return 1 if there is none.
kept_by() {
  local k
  for k in "${keeps[@]+"${keeps[@]}"}"; do
    if [[ "$1" == "$k" || "$1" == "$k/"* ]]; then echo "$k"; return 0; fi
  done
  return 1
}

# Indexed item count under a folder, or empty if mdfind fails.
indexed_count() {
  mdfind -onlyin "$1" -count 'kMDItemContentTypeTree == "public.item"' 2>/dev/null
}

# --audit: count the indexed items under every folder and list the deepest folders
# with at least $min_items, compared with the previous snapshot.
run_audit() {
  local snap="$state_dir/audit.tsv" prev="$state_dir/audit.prev.tsv"
  local keep new total has_prev=0 report c ch f
  mkdir -p "$state_dir"
  keep="$(mktemp)"
  printf '%s\n' "${keeps[@]+"${keeps[@]}"}" > "$keep"
  new="$(mktemp)"
  total="$(mdfind 'kMDItemContentTypeTree == "public.item"' 2>/dev/null |
    awk -F/ -v min="$min_items" -v out="$new" '
      { p = ""; for (i = 2; i < NF; i++) { p = p "/" $i; c[p]++ } }
      END { for (k in c) if (c[k] >= min) printf "%d\t%s\n", c[k], k > out; print NR }')"
  if [[ "${total:-0}" -eq 0 ]]; then
    echo "spotlight.sh: mdfind returned no items" >&2
    rm -f "$new" "$keep"
    exit 1
  fi
  echo "Spotlight index audit (read-only): $total indexed items. $keep_note"
  if [[ -f "$snap" ]]; then
    echo "Compared with the audit of $(stat -f '%Sm' -t '%Y-%m-%d %H:%M' "$snap")."
    mv "$snap" "$prev"
    has_prev=1
  else
    echo "First audit: saved as the baseline for the next one."
  fi
  mv "$new" "$snap"
  report="$(awk -F'\t' -v home="$HOME" -v hasprev="$has_prev" -v min="$min_items" '
    FILENAME == ARGV[1] { if ($0 != "") keep[$0] = 1; next }
    FILENAME == ARGV[2] { prev[$2] = $1; next }
    { cnt[$2] = $1; path[++n] = $2; par = $2; sub(/\/[^\/]*$/, "", par); has[par] = 1 }
    END {
      for (i = 1; i <= n; i++) {
        k = path[i]
        if (k in has) continue
        ch = "-"
        if (hasprev) {
          if (!(k in prev)) ch = "NEW"
          else if (cnt[k] - prev[k] >= min / 2) ch = "+" (cnt[k] - prev[k])
        }
        kept = 0
        for (q in keep) if (k == q || index(k, q "/") == 1) { kept = 1; break }
        if (kept && ch == "-") { hidden++; continue }
        shown = k
        if (index(k, home "/") == 1) shown = "~" substr(k, length(home) + 1)
        printf "%d\t%s\t%s%s\n", cnt[k], ch, shown, kept ? "  (keep.txt)" : ""
      }
      if (hidden) printf "0\t#hidden\t%d\n", hidden
    }' "$keep" "$( [[ $has_prev -eq 1 ]] && echo "$prev" || echo /dev/null )" "$snap" |
    LC_ALL=C sort -t$'\t' -k1,1nr)"
  rm -f "$keep"
  echo
  echo "Folders with at least $min_items indexed items and no subfolder that large:"
  printf '  %7s  %-7s %s\n' ITEMS CHANGE FOLDER
  while IFS=$'\t' read -r c ch f; do
    [[ -n "$c" && "$ch" != "#hidden" ]] || continue
    printf '  %7s  %-7s %s\n' "$c" "$ch" "$f"
  done <<< "$report"
  f="$(printf '%s\n' "$report" | awk -F'\t' '$2 == "#hidden" { print $3 }')"
  [[ -n "$f" ]] && echo "  ($f more under keep.txt entries are hidden: they did not grow.)"
  echo
  echo "Snapshot: ${state_dir/#"$HOME"/$tilde}"
}

if [[ $audit -eq 1 ]]; then
  run_audit
  exit 0
fi

# Print "path|known|reason|class|why" for generated folders found in the index.
discover() {
  local root entry name markers kind reason path parent m f found top
  for root in "${project_roots[@]}"; do
    [[ -d "$root" ]] || continue
    for entry in "${generated[@]}"; do
      IFS='|' read -r name markers kind reason <<< "$entry"
      while IFS= read -r path; do
        [[ -n "$path" ]] || continue
        parent="$(dirname "$path")"
        found=0
        for m in $markers; do
          for f in "$parent"/$m; do
            if [[ -e "$f" ]]; then found=1; break 2; fi
          done
        done
        [[ $found -eq 1 ]] || continue
        # Tracked or non-ignored folders may hold source code: review them first.
        top="$(git -C "$parent" rev-parse --show-toplevel 2>/dev/null)"
        if [[ -z "$top" ]]; then
          printf '%s|%s|%s|recommended|no Git repo\n' "$path" "$kind" "$reason"
        elif [[ -n "$(git -C "$top" ls-files -- "$path" 2>/dev/null | head -n 1)" ]]; then
          printf '%s|%s|%s|optional|has Git-tracked files\n' "$path" "$kind" "$reason"
        elif ! git -C "$top" check-ignore -q "$path" 2>/dev/null; then
          printf '%s|%s|%s|optional|not Git-ignored\n' "$path" "$kind" "$reason"
        else
          printf '%s|%s|%s|recommended|Git-ignored\n' "$path" "$kind" "$reason"
        fi
      done < <(mdfind -onlyin "$root" "kMDItemFSName == \"$name\"c && kMDItemContentType == \"public.folder\"" 2>/dev/null)
    done
  done
}

# Print the paths of the current Search Privacy list, one per line, without the
# /System/Volumes/Data prefix or a trailing slash. Returns 1 if it cannot be read.
read_exclusions() {
  local raw xml list
  raw="$(mktemp)"; xml="$(mktemp)"
  if [[ -n "${SPOTLIGHT_VOLUME_CONFIG:-}" ]]; then
    cat "$SPOTLIGHT_VOLUME_CONFIG" > "$raw" 2>/dev/null
  else
    echo "Reading the Search Privacy list with sudo mdutil -P /System/Volumes/Data ..." >&2
    # shellcheck disable=SC2024  # the user's shell writes the temp file on purpose
    sudo mdutil -P /System/Volumes/Data > "$raw" 2>/dev/null
  fi
  # mdutil may print text around the plist; keep the plist itself if so.
  if grep -q '<plist' "$raw"; then
    awk '/<\?xml|<plist/ { p = 1 } p { print } /<\/plist>/ { if (p) exit }' "$raw" > "$xml"
  else
    cp "$raw" "$xml"
  fi
  if ! list="$(plutil -extract Exclusions xml1 -o - "$xml" 2>/dev/null)"; then
    if plutil -lint -s "$xml" >/dev/null 2>&1; then
      rm -f "$raw" "$xml"
      return 0  # a valid plist without an Exclusions key: the list is empty
    fi
    rm -f "$raw" "$xml"
    return 1
  fi
  rm -f "$raw" "$xml"
  printf '%s\n' "$list" | sed -n 's:.*<string>\(.*\)</string>.*:\1:p' |
    sed -e 's/&amp;/\&/g' -e 's/&lt;/</g' -e 's/&gt;/>/g' \
        -e 's#^/System/Volumes/Data/#/#' -e 's#/$##'
}

exclusions=""
exclusions_ok=0
if [[ $show_current -eq 1 ]]; then
  if exclusions="$(read_exclusions)"; then
    exclusions_ok=1
  else
    echo "Could not read the Search Privacy list; EXCLUDED and COVERED are not shown." >&2
  fi
fi

# Status of one existing folder: EXCLUDED, COVERED or the empty string.
exclusion_status() {
  local path="$1" e
  [[ $exclusions_ok -eq 1 ]] || return 0
  while IFS= read -r e; do
    [[ -n "$e" ]] || continue
    if [[ "$path" == "$e" ]]; then echo EXCLUDED; return 0; fi
    if [[ "$path" == "$e/"* ]]; then echo COVERED; return 0; fi
  done <<< "$exclusions"
}

# Collect rows "class|count|status|path|reason".
rows=()
missing=()
small=0
kept_rows=0
add_row() {  # class path reason known
  local cls="$1" path="$2" reason="$3" known="$4" count status
  if kept_by "$path" >/dev/null; then kept_rows=$((kept_rows + 1)); return 0; fi
  status="$(exclusion_status "$path")"
  count="$(indexed_count "$path")"
  if [[ -z "$count" ]]; then
    [[ -n "$status" ]] || status=UNKNOWN
    count=-1
  elif [[ -z "$status" ]]; then
    if [[ "$count" -gt 0 ]]; then status=INDEXED; else status=NO_RESULTS; fi
  fi
  if [[ "$known" != known && "$status" != EXCLUDED && "$count" -lt "$min_items" ]]; then
    small=$((small + 1))
    return 0
  fi
  rows+=("$cls|$count|$status|$path|$reason")
}

for entry in "${fixed[@]}"; do
  IFS='|' read -r cls path reason <<< "$entry"
  if [[ -d "$path" ]]; then
    add_row "$cls" "$path" "$reason" known
  elif kept_by "$path" >/dev/null; then
    kept_rows=$((kept_rows + 1))
  else
    missing+=("$path")
  fi
done

# Keep only the outermost of nested discovered folders.
kept=()
while IFS='|' read -r path kind reason cls why; do
  [[ -n "$path" ]] || continue
  nested=0
  for k in "${kept[@]+"${kept[@]}"}"; do
    if [[ "$path" == "$k/"* ]]; then nested=1; break; fi
  done
  [[ $nested -eq 0 ]] || continue
  kept+=("$path")
  add_row "$cls" "$path" "$reason; $why" "$kind"
done < <(discover | LC_ALL=C sort -u -t'|' -k1,1)

print_group() {  # class title
  local cls="$1" title="$2" line n=0 total=0 c st p r
  local lines=()
  for line in "${rows[@]+"${rows[@]}"}"; do
    [[ "${line%%|*}" == "$cls" ]] && lines+=("${line#*|}")
  done
  [[ ${#lines[@]} -gt 0 ]] || return 0
  for line in "${lines[@]}"; do
    c="${line%%|*}"; [[ "$c" -gt 0 ]] && total=$((total + c)); n=$((n + 1))
  done
  echo "$title ($n folders, about $total indexed items):"
  printf '%s\n' "${lines[@]}" | LC_ALL=C sort -t'|' -k1,1nr | while IFS='|' read -r c st p r; do
    [[ "$c" -lt 0 ]] && c="?"
    printf '  %-10s %7s  %s  (%s)\n' "$st" "$c" "${p/#"$HOME"/$tilde}" "$r"
  done
  echo
}

echo "Spotlight Search Privacy review (read-only). $keep_note"
echo
print_group recommended "Recommended"
print_group optional "Optional, review first"
if [[ ${#missing[@]} -gt 0 ]]; then
  echo "Not on this Mac yet (MISSING):"
  for p in "${missing[@]}"; do echo "  ${p/#"$HOME"/$tilde}"; done
  echo
fi
[[ $small -gt 0 ]] && echo "$small discovered folders have fewer than $min_items indexed items and are not listed (--min N)."
[[ $kept_rows -gt 0 ]] && echo "$kept_rows folders under keep.txt entries are not listed."
if [[ $exclusions_ok -eq 1 ]]; then
  echo "Current Search Privacy list:"
  if [[ -n "$exclusions" ]]; then
    while IFS= read -r e; do echo "  ${e/#"$HOME"/$tilde}"; done <<< "$exclusions"
  else
    echo "  (empty)"
  fi
  echo
  # Compare the links left by --open with the list.
  if [[ -d "$stage" ]]; then
    staged=0
    pending=()
    for l in "$stage"/*; do
      [[ -L "$l" ]] || continue
      staged=$((staged + 1))
      t="$(readlink "$l")"
      [[ -n "$(exclusion_status "$t")" ]] || pending+=("$t")
    done
    if [[ $staged -gt 0 && ${#pending[@]} -eq 0 ]]; then
      find "$stage" -maxdepth 1 -type l -delete
      rm -f "$stage/.DS_Store"
      rmdir "$stage" 2>/dev/null
      echo "All $staged staged folders are on the list; removed the staging folder."
      echo
    elif [[ $staged -gt 0 ]]; then
      echo "Staged folders not on the list yet (${#pending[@]} of $staged):"
      for t in "${pending[@]}"; do echo "  ${t/#"$HOME"/$tilde}"; done
      echo
    fi
  fi
fi
if [[ $open_settings -eq 0 ]]; then
  echo "Next: bash $0 --show-current --open, then drag the links onto Search Privacy."
  exit 0
fi

# Recreate the staging folder; it only ever holds symlinks.
if [[ -d "$stage" ]]; then
  find "$stage" -maxdepth 1 -type l -delete
  rm -f "$stage/.DS_Store"
  if ! rmdir "$stage" 2>/dev/null; then
    echo "spotlight.sh: $stage holds more than links; remove it first" >&2
    exit 1
  fi
fi
mkdir -p "$stage"
targets=()
for line in "${rows[@]+"${rows[@]}"}"; do
  IFS='|' read -r cls c st p r <<< "$line"
  [[ "$cls" == recommended || $with_optional -eq 1 ]] || continue
  [[ "$st" == INDEXED || "$st" == NO_RESULTS ]] || continue
  targets+=("$p")
done
for p in "${adds[@]+"${adds[@]}"}"; do
  if k="$(kept_by "$p")"; then echo "Not linked (keep.txt: ${k/#"$HOME"/$tilde}): ${p/#"$HOME"/$tilde}"; continue; fi
  st="$(exclusion_status "$p")"
  if [[ -n "$st" ]]; then echo "Not linked (already $st): ${p/#"$HOME"/$tilde}"; continue; fi
  dup=0
  for t in "${targets[@]+"${targets[@]}"}"; do [[ "$t" == "$p" ]] && dup=1; done
  [[ $dup -eq 1 ]] || targets+=("$p")
done
n=0
for p in "${targets[@]+"${targets[@]}"}"; do
  n=$((n + 1))
  if [[ "$p" == "$HOME"/* ]]; then rel="${p#"$HOME"/}"; else rel="root${p}"; fi
  name="$(printf '%02d' "$n") ${rel//\// › }"
  [[ ${#name} -le 200 ]] || name="$(printf '%02d' "$n") $(basename "$(dirname "$p")") › $(basename "$p")"
  ln -s "$p" "$stage/$name"
done
open "$settings_url"
if [[ $n -eq 0 ]]; then
  echo "Nothing to link. Opened System Settings > Spotlight."
  rmdir "$stage"
  exit 0
fi
open "$stage"
echo "Linked $n folders in ${stage/#"$HOME"/$tilde} and opened it in Finder."
echo "In System Settings > Spotlight click Search Privacy..., then in Finder press Cmd+A"
echo "and drag all links onto the list. Check the result: bash $0 --show-current"

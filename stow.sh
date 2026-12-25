#!/bin/bash

# STOW_DRY_RUN=1 previews each stow call with -n -v. The -D and the stow passes
# are simulated separately, so this is not an exact simulation of a restow.
stow_flags=()
if [[ "${STOW_DRY_RUN:-}" == "1" ]]; then
    stow_flags+=(-n -v)
fi

stow_omp_profile() {
    local target_dir="$1"
    shift

    mkdir -p "$target_dir"
    stow "${stow_flags[@]}" -d "$DOTFILES/omp" -t "$target_dir" -D "$@"
    stow "${stow_flags[@]}" -d "$DOTFILES/omp" -t "$target_dir" "$@"
}

stow_omp() {
    stow_omp_profile "$HOME/.omp/agent" common default
    stow_omp_profile "$HOME/.omp/profiles/company/agent" common company
}

# STOW_FOLDERS and DOTFILES are initialized by pre-stow.sh.
# shellcheck disable=SC2153
IFS=',' read -r -a stow_folders <<< "$STOW_FOLDERS"

for folder in "${stow_folders[@]}"; do
    # Private packages are git-ignored, so a fresh clone may not have them.
    [[ -d "$DOTFILES/$folder" ]] || { echo "Skipping $folder: not found in $DOTFILES"; continue; }

    if [[ "$folder" == "omp" ]]; then
        stow_omp
        continue
    fi

    folder_flags=("${stow_flags[@]}")
    if [[ ",${STOW_NO_FOLDING:-}," == *",$folder,"* ]]; then
        folder_flags+=(--no-folding)
    fi

    stow "${folder_flags[@]}" -d "$DOTFILES" -t "$HOME" -D "$folder"
    stow "${folder_flags[@]}" -d "$DOTFILES" -t "$HOME" "$folder"
done

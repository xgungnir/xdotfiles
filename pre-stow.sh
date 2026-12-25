#!/bin/bash
if [[ -z $STOW_FOLDERS ]]; then
    STOW_FOLDERS="custom,ssh,wezterm,kitty,zsh,hammerspoon,git,mise,uv,codex,claude,omp,iterm2,nvim-lite,herdr,agentflow,pi"
fi

# Packages whose target dir also holds runtime state: link files, never fold the dir.
if [[ -z $STOW_NO_FOLDING ]]; then
    STOW_NO_FOLDING="herdr,agentflow,pi"
fi

if [[ -z $DOTFILES ]]; then
    DOTFILES=~/xdotfiles
fi

backup_home_targets() {
    local source_dir="$1"
    local backup_dir="$2"
    local source_file basename target_file backup_file

    mkdir -p "$backup_dir"
    shopt -s dotglob nullglob
    for source_file in "$source_dir"/*; do
        basename="$(basename "$source_file")"
        target_file="$HOME/$basename"
        if [[ -e "$target_file" || -L "$target_file" ]]; then
            backup_file="${backup_dir}/$basename"
            mv -f "$target_file" "$backup_file"
        fi
    done
    shopt -u dotglob nullglob
}

## zsh
ZSH_BACKUP_DIR=~/.zshrc-backup
backup_home_targets "$DOTFILES/zsh" "$ZSH_BACKUP_DIR"

## git
GIT_BACKUP_DIR=~/.gitconfig-backup
backup_home_targets "$DOTFILES/git" "$GIT_BACKUP_DIR"

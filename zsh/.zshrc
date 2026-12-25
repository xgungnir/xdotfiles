typeset -U path fpath  # keep PATH/FPATH entries unique (first occurrence wins)
# Extend PATH.
path=(~/bin $path)
path+=(~/.rime/bin)  # rime-cli (Rime recipe manager, plum v2)

# Export environment variables.
export GPG_TTY=$TTY

# custom .zshrc-pre
source ~/.custom/.zshrc-pre

if [[ -x /opt/homebrew/bin/mise ]]; then
  MISE_BIN=/opt/homebrew/bin/mise
elif [[ -x /usr/local/bin/mise ]]; then
  MISE_BIN=/usr/local/bin/mise
elif command -v mise >/dev/null 2>&1; then
  MISE_BIN="$(command -v mise)"
fi

if [[ -n ${MISE_BIN:-} ]]; then
  if [[ "$TERM_PROGRAM" == "vscode" ]]; then
    eval "$($MISE_BIN activate zsh --shims)"
  else
    eval "$($MISE_BIN activate zsh)"
  fi
fi

# Antidote ultra high performance plugin loading.
zsh_plugins=${ZDOTDIR:-~}/.zsh_plugins
[[ -f ${zsh_plugins}.txt ]] || touch ${zsh_plugins}.txt

if [[ -d /opt/homebrew/opt/antidote/share/antidote/functions ]]; then
  fpath=(~/.zsh/completions /opt/homebrew/opt/antidote/share/antidote/functions $fpath)
elif [[ -d /usr/local/opt/antidote/share/antidote/functions ]]; then
  fpath=(~/.zsh/completions /usr/local/opt/antidote/share/antidote/functions $fpath)
else
  fpath=(~/.zsh/completions $fpath)
fi

autoload -Uz antidote
if [[ ! ${zsh_plugins}.zsh -nt ${zsh_plugins}.txt ]]; then
  antidote bundle <${zsh_plugins}.txt >|${zsh_plugins}.zsh
fi
source ${zsh_plugins}.zsh

# OPENSPEC:START
# OpenSpec shell completions configuration
autoload -Uz compinit
zmodload zsh/datetime
zmodload -F zsh/stat b:zstat
zcompdump=${ZDOTDIR:-~}/.zcompdump
typeset -A _zsh_compdump_stat
typeset -i _zsh_compdump_rebuild=1
typeset -i _zsh_compdump_max_age_days=${ZSH_COMPDUMP_REBUILD_DAYS:-1}

if [[ -s $zcompdump ]] && zstat -H _zsh_compdump_stat +mtime -- "$zcompdump" 2>/dev/null; then
  if (( EPOCHSECONDS - _zsh_compdump_stat[mtime] < _zsh_compdump_max_age_days * 86400 )); then
    _zsh_compdump_rebuild=0
  fi
fi

if (( _zsh_compdump_rebuild )); then
  compinit -d "$zcompdump"
else
  compinit -C -d "$zcompdump"
fi
# OPENSPEC:END


# custom zsh configuratiV
source ~/.custom/.zshrc

restow() {
  (( $# )) || { echo "usage: restow <package> [...]"; return 1; }
  local dotfiles_dir=${DOTFILES:-$HOME/xdotfiles} package
  for package in "$@"; do
    [[ -d "$dotfiles_dir/$package" ]] || { echo "package not found: $package"; return 1; }
  done
  (cd "$dotfiles_dir" && stow -t "$HOME" -R "$@")
}

# Define aliases.
alias tree='tree -a -I .git'
alias terminal='open -a Terminal "`pwd`"'
alias killteams="killall -9 'Microsoft Teams'"
alias v='nvim'
alias nv='NVIM_APPNAME=nvim-lite /opt/homebrew/bin/nvim'

# alias nvm="fnm"
# eval "$(fnm --version-file-strategy=recursive --log-level=quiet env --use-on-cd)"

if [[ "$(uname -m)" == "x86_64" ]]; then
  alias gpuSet0='sudo pmset -b gpuswitch 0'
  alias gpuSet1='sudo pmset -b gpuswitch 1'
  alias gpuSet2='sudo pmset -b gpuswitch 2'
fi


# Add flags to existing aliases.
alias ls="${aliases[ls]:-ls} -A"

# Set shell options: http://zsh.sourceforge.net/Doc/Release/Options.html.
setopt glob_dots     # no special treatment for file names with a leading dot
setopt no_auto_menu  # require an extra TAB press to open the completion menu

if [[ "$TERM_PROGRAM" == "kiro" && "${KIRO_USER_ZSH:-}" != "1" ]]; then
  autoload -Uz vcs_info
  (( ${precmd_functions[(I)vcs_info]} )) || precmd_functions+=(vcs_info)
  zstyle ':vcs_info:git:*' formats ' (%b)'
  setopt prompt_subst
  PROMPT='%~${vcs_info_msg_0_} %# '
else
  # Redefine print to avoid printing during pure's precmd.
  # https://github.com/sindresorhus/pure/issues/509#issuecomment-641001784
  print() {
    [[ $# -eq 0 && ${funcstack[-1]} = prompt_pure_precmd ]] || builtin print "$@"
  }

  # Your themes or customizations
  TRANSIENT_PROMPT_TRANSIENT_PROMPT='%(12V.%F{$prompt_pure_colors[virtualenv]}%12v%f .)%(?.%F{$prompt_pure_colors[prompt:success]}.%F{$prompt_pure_colors[prompt:error]})${prompt_pure_state[prompt]} %f'
  fpath+=( "$(antidote path sindresorhus/pure)" )
  autoload -U promptinit; promptinit
  zstyle :prompt:pure:path color default
  zstyle :prompt:pure:git:stash show yes
  zstyle :prompt:pure:environment:nix-shell show no
  prompt pure
  source $(antidote path olets/zsh-transient-prompt)/transient-prompt.zsh-theme
  source $(antidote path zsh-users/zsh-autosuggestions)/zsh-autosuggestions.zsh
fi

mkfile() {
    mkdir -p "$(dirname "$1")" && touch "$1"
}

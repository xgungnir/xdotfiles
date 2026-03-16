# Enable Powerlevel10k instant prompt. Should stay close to the top of ~/.zshrc.
# Initialization code that may require console input (password prompts, [y/n]
# confirmations, etc.) must go above this block; everything else may go below.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# Extend PATH.
path=(~/bin $path)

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
  if [[ "$TERM_PROGRAM" == @(vscode) ]]; then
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
# kind: clone
antidote bundle romkatv/powerlevel10k kind:clone

# OPENSPEC:START
# OpenSpec shell completions configuration
autoload -Uz compinit
compinit -d ${ZDOTDIR:-~}/.zcompdump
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
alias va='NVIM_APPNAME=nvim-astro nvim'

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

if [[ "$TERM_PROGRAM" == "kiro" ]]; then
  autoload -Uz vcs_info
  (( ${precmd_functions[(I)vcs_info]} )) || precmd_functions+=(vcs_info)
  zstyle ':vcs_info:git:*' formats ' (%b)'
  setopt prompt_subst
  PROMPT='%~${vcs_info_msg_0_} %# '
else
  # Your themes or customizations
  source $(antidote path romkatv/powerlevel10k)/powerlevel10k.zsh-theme
  [[ -r ~/.p10k.zsh ]] && source ~/.p10k.zsh
fi
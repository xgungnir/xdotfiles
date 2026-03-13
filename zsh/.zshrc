# Extend PATH.
path=(~/bin $path)

# Export environment variables.
export GPG_TTY=$TTY

# OPENSPEC:START
# OpenSpec shell completions configuration
fpath=(~/.zsh/completions $fpath)
autoload -Uz compinit
compinit
# OPENSPEC:END

# uv (Astral) shell completions.
# Reference: eval "$(uv generat-shell-completion zsh)"
if command -v uv >/dev/null 2>&1; then
  eval "$(uv generate-shell-completion zsh)"
fi

# custom zsh configuration
source ~/.custom/.zshrc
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

[[ "$TERM_PROGRAM" == "kiro" ]] && . "$(kiro --locate-shell-integration-path zsh)"

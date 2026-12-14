export PATH="$HOME/.local/bin:$PATH"

# pnpm
export PNPM_HOME="$HOME/Library/pnpm"
case ":$PATH:" in
  *":$PNPM_HOME/bin:"*) ;;
  *) export PATH="$PNPM_HOME/bin:$PATH" ;;
esac
# pnpm end

# nvm: la versión por defecto la elige `./install.sh --node` (queda en node/.nvmrc)
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"

# aliases
alias e='nvim'
alias npm='pnpm'
alias p='projects'

# --- Terminal bonita (Rose Pine) ---
alias ls='eza --icons --group-directories-first'
alias ll='eza -lh --icons --git --group-directories-first'
alias la='eza -lah --icons --git --group-directories-first'
alias tree='eza --tree --icons=auto'
alias cat='bat --paging=never'
export BAT_THEME="ansi"

# Historial compartido y amplio (mejora las sugerencias)
HISTSIZE=50000
SAVEHIST=50000
setopt SHARE_HISTORY HIST_IGNORE_DUPS HIST_IGNORE_SPACE

autoload -Uz compinit && compinit
eval "$(zoxide init zsh)"

# z <algo>: salta con zoxide a la carpeta y la abre en su propia sesión de tmux.
# Si la sesión ya existe, solo cambia a ella. `z` solo o `z -` funcionan como siempre.
# Nombre de sesión: "padre-carpeta" (p. ej. ~/projects/acme -> projects-acme),
# o solo "carpeta" si está directo en tu home.
z() {
  if [[ $# -eq 0 || "$1" == "-" ]] || ! command -v tmux >/dev/null; then
    __zoxide_z "$@"; return
  fi
  local dir
  dir="$(zoxide query -- "$@")" || return
  _z_tmux "$dir"
}

# zi: igual pero eligiendo la carpeta con fzf
zi() {
  local dir
  dir="$(zoxide query -i -- "$@")" || return
  _z_tmux "$dir"
}

_z_tmux() {
  local dir="$1" parent name
  parent="${dir:h}"
  if [[ "$parent" == "$HOME" || "$parent" == "/" ]]; then
    name="${dir:t}"
  else
    name="${parent:t}-${dir:t}"
  fi
  name="${name#.}"; name="${name//[.:]/_}"
  zoxide add -- "$dir"
  tmux has-session -t "=$name" 2>/dev/null || tmux new-session -d -s "$name" -c "$dir"
  if [[ -n "$TMUX" ]]; then
    tmux switch-client -t "=$name"
  else
    tmux attach-session -t "=$name"
  fi
}
eval "$(starship init zsh)"

source "${HOMEBREW_PREFIX:-/opt/homebrew}"/share/zsh-autosuggestions/zsh-autosuggestions.zsh
ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE="fg=#6e6a86"
# syntax-highlighting debe ir al final
source "${HOMEBREW_PREFIX:-/opt/homebrew}"/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh

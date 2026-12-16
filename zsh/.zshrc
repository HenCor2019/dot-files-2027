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
# AMP npm authentication is active only inside the AMP workspace.
_amp_npm_load() {
  setopt localoptions noxtrace
  local file="$HOME/.npmrc" encoded
  [[ -f $file && ! -L $file && -O $file && $(stat -f %Lp "$file") == 600 ]] || return 1
  encoded=$(awk '
    $0 == "# BEGIN AMP npm credentials" { managed=1; next }
    $0 == "# END AMP npm credentials" { managed=0 }
    managed && /^\/\/pkgs\.dev\.azure\.com\/AMPparts\/.*:_password=/ {
      sub(/^[^=]*=/, ""); print; exit
    }
  ' "$file") || return 1
  [[ -n $encoded ]] || return 1
  typeset -g _amp_pat_b64="$encoded"
}

_amp_npm_write() {
  setopt localoptions noxtrace
  local file="$HOME/.npmrc" template="$HOME/projects/amp/.npmrc"
  local encoded="${1-}" tmp line
  if [[ -L $file || ( -e $file && ( ! -f $file || ! -O $file ) ) ]]; then
    print -u2 "No se modificó $file: no es un archivo regular de tu propiedad."
    return 1
  fi
  [[ -n $encoded || -f $file ]] || return 0
  tmp=$(mktemp "$HOME/.npmrc.XXXXXXXX") || return 1
  {
    if [[ -f $file ]]; then
      awk '
        $0 == "# BEGIN AMP npm credentials" { managed=1; next }
        $0 == "# END AMP npm credentials" { managed=0; next }
        !managed { print }
        END { if (managed) exit 1 }
      ' "$file" > "$tmp" || return 1
    fi
    if [[ -n $encoded ]]; then
      {
        print -r -- '# BEGIN AMP npm credentials'
        while IFS= read -r line; do
          [[ $line == '//pkgs.dev.azure.com/AMPparts/'* ]] || continue
          print -r -- "${line//\$\{AMP_NPM_PAT_B64\}/$encoded}"
        done < "$template"
        print -r -- '# END AMP npm credentials'
      } >> "$tmp" || return 1
    fi
    chmod 600 "$tmp" && mv -f "$tmp" "$file"
  } always {
    [[ ! -e $tmp ]] || rm -f "$tmp"
  }
}

_amp_npm_scope() {
  setopt localoptions noxtrace
  local root="$HOME/projects/amp"
  local in_amp=0
  if [[ -r "$root/.npmrc" && ( ${PWD:A} == ${root:A} || ${PWD:A} == "${root:A}/"* ) ]]; then
    in_amp=1
    if [[ -z ${_amp_pat_b64:-} && -z ${_amp_npm_file_checked:-} ]]; then
      typeset -g _amp_npm_file_checked=1
      _amp_npm_load || true
    fi
  fi
  if [[ $in_amp == 1 && -n ${_amp_pat_b64:-} ]]; then
    if [[ -z ${_amp_npm_active:-} ]]; then
      typeset -g _amp_npm_previous_set="${+NPM_CONFIG_USERCONFIG}"
      typeset -g _amp_npm_previous="${NPM_CONFIG_USERCONFIG-}"
      typeset -g _amp_npm_active=1
    fi
    export NPM_CONFIG_USERCONFIG="$root/.npmrc"
    export AMP_NPM_PAT_B64="$_amp_pat_b64"
  elif [[ -n ${_amp_npm_active:-} ]]; then
    if [[ $_amp_npm_previous_set == 1 ]]; then
      export NPM_CONFIG_USERCONFIG="$_amp_npm_previous"
    else
      unset NPM_CONFIG_USERCONFIG
    fi
    unset AMP_NPM_PAT_B64 _amp_npm_previous_set _amp_npm_previous _amp_npm_active
  fi
}

amp-token() {
  setopt localoptions noxtrace
  if [[ $# == 1 && $1 == --forget ]]; then
    _amp_npm_write || return 1
    amp-token --clear
    return
  fi
  if [[ $# == 1 && $1 == --clear ]]; then
    unset _amp_pat_b64
    typeset -g _amp_npm_file_checked=1
    _amp_npm_scope
    return
  fi
  if (( $# )); then
    print -u2 'Uso: amp-token [--clear|--forget]. No pases el PAT como argumento.'
    return 2
  fi

  local root="$HOME/projects/amp" pat encoded
  if [[ ! -r "$root/.npmrc" || ! -t 0 ]] ||
     [[ ${PWD:A} != ${root:A} && ${PWD:A} != "${root:A}/"* ]]; then
    print -u2 "Ejecuta amp-token en una terminal dentro de $root."
    return 1
  fi
  IFS= read -rs 'pat?PAT de Azure DevOps (no se muestra): ' || return 1
  print >&2
  [[ -n $pat ]] || return 1
  encoded=$(printf '%s' "$pat" | base64 | tr -d '\r\n') || return 1
  [[ -n $encoded ]] || return 1
  _amp_npm_write "$encoded" || return 1
  typeset -g _amp_pat_b64="$encoded"
  typeset -g _amp_npm_file_checked=1
  _amp_npm_scope
}

autoload -Uz add-zsh-hook
add-zsh-hook chpwd _amp_npm_scope
_amp_npm_scope

# syntax-highlighting debe ir al final
source "${HOMEBREW_PREFIX:-/opt/homebrew}"/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh

#!/usr/bin/env bash
# install.sh — instala y enlaza dot-files-2027 en una Mac nueva.
# Se puede correr varias veces sin romper nada: lo que ya existe se respalda
# en ~/.dotfiles-backup/<fecha>/ antes de reemplazarlo por un enlace.
#
#   ./install.sh            todo
#   ./install.sh --links    solo los enlaces simbólicos (sin instalar nada)
#   ./install.sh --node     solo elegir/instalar la versión de Node (nvm)

set -euo pipefail

DOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
NVM_VERSION="v0.40.4"
ONLY_LINKS=false
ONLY_NODE=false
[ "${1:-}" = "--links" ] && ONLY_LINKS=true
[ "${1:-}" = "--node" ] && ONLY_NODE=true

say()  { printf '\n\033[1;35m==> %s\033[0m\n' "$*"; }
ok()   { printf '    \033[32m✓\033[0m %s\n' "$*"; }

# link <origen en el repo> <destino>
link() {
  local src="$DOT/$1" dst="$2"
  mkdir -p "$(dirname "$dst")"
  if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then ok "$dst"; return; fi
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    mkdir -p "$BACKUP"; mv "$dst" "$BACKUP/"
    printf '    respaldo: %s -> %s\n' "$dst" "$BACKUP/"
  fi
  ln -s "$src" "$dst"; ok "$dst -> $src"
}

# Node con nvm: pregunta qué versión instalar (Enter = la guardada en node/.nvmrc)
# y la deja como default. Sin terminal interactiva usa la guardada.
setup_node() {
  say "Node (nvm)"
  export NVM_DIR="$HOME/.nvm"
  if [ ! -s "$NVM_DIR/nvm.sh" ]; then
    # PROFILE=/dev/null: que no toque ~/.zshrc (ya carga nvm)
    curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/$NVM_VERSION/install.sh" | PROFILE=/dev/null bash
  fi
  set +eu  # nvm.sh no es compatible con -e/-u
  # nvm.sh se instala en tiempo de ejecución, ShellCheck no puede seguirlo
  # shellcheck source=/dev/null
  . "$NVM_DIR/nvm.sh"
  local saved choice
  saved="$(cat "$DOT/node/.nvmrc" 2>/dev/null || echo "lts/*")"
  if [ -t 0 ]; then
    echo "    Versión actual del equipo: $saved"
    echo "    LTS más recientes:"
    nvm ls-remote --lts --no-colors 2>/dev/null | grep 'Latest LTS' | tail -3 | sed 's/^ */      /'
    echo "      Última estable: $(nvm ls-remote --no-colors 2>/dev/null | awk '{print $1}' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | tail -1)"
    read -rp "    ¿Qué versión de Node instalar? (p. ej. 24, 26, lts/*) [Enter = $saved]: " choice
  fi
  choice="${choice:-$saved}"
  if nvm install "$choice" && nvm alias default "$choice" >/dev/null; then
    echo "$choice" > "$DOT/node/.nvmrc"
    ok "Node $(nvm version default) por defecto (guardado en node/.nvmrc)"
  else
    echo "    No se pudo instalar Node \"$choice\"; queda $(nvm version default)"
  fi
  set -eu
}

if $ONLY_NODE; then setup_node; exit 0; fi

# ── 1. Homebrew + paquetes ────────────────────────────────────
if ! $ONLY_LINKS; then
  say "Homebrew"
  if ! command -v brew >/dev/null; then
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  fi
  eval "$(/opt/homebrew/bin/brew shellenv 2>/dev/null || /usr/local/bin/brew shellenv)"
  # Comillas simples a propósito: se escribe literal en .zprofile
  # shellcheck disable=SC2016
  grep -qs 'brew shellenv' "$HOME/.zprofile" || echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> "$HOME/.zprofile"
  brew bundle --file="$DOT/Brewfile"
fi

# ── 2. Enlaces simbólicos ─────────────────────────────────────
say "Enlaces"
link zsh/.zshrc                "$HOME/.zshrc"
link nvim                      "$HOME/.config/nvim"
link tmux                      "$HOME/.config/tmux"
link starship/starship.toml    "$HOME/.config/starship.toml"
link opencode/opencode.jsonc   "$HOME/.config/opencode/opencode.jsonc"
link opencode/AGENTS.md        "$HOME/.config/opencode/AGENTS.md"
link projects/projects.sh      "$HOME/.local/bin/projects"
link claude/CLAUDE.md          "$HOME/.claude/CLAUDE.md"
# Reglas y skills compartidas entre agentes (Claude Code, opencode, Copilot)
link agents                    "$HOME/.config/agents"
link agents/AGENTS.md          "$HOME/.copilot/copilot-instructions.md"
for s in "$DOT"/agents/skills/*/; do
  s="$(basename "$s")"
  link "agents/skills/$s" "$HOME/.claude/skills/$s"   # Claude Code (opencode también la lee)
  link "agents/skills/$s" "$HOME/.agents/skills/$s"   # Copilot (y opencode)
done
mkdir -p "$HOME/projects"

# Docker: se copia (no se enlaza) porque docker guarda credenciales en ese archivo
if [ ! -f "$HOME/.docker/config.json" ]; then
  mkdir -p "$HOME/.docker" && cp "$DOT/docker/config.json" "$HOME/.docker/config.json"
  ok "$HOME/.docker/config.json (copiado)"
fi

# iTerm2: perfil dinámico con tema Rosé Pine + Nerd Font
ITERM_DP="$HOME/Library/Application Support/iTerm2/DynamicProfiles"
mkdir -p "$ITERM_DP" && cp "$DOT/iterm2/rose-pine-profile.json" "$ITERM_DP/"
ok "perfil de iTerm2 \"Rosé Pine\""

$ONLY_LINKS && { say "Listo (solo enlaces)"; exit 0; }

# ── 3. tmux: TPM y plugins ────────────────────────────────────
say "tmux plugins"
[ -d "$HOME/.tmux/plugins/tpm" ] || git clone --depth 1 https://github.com/tmux-plugins/tpm "$HOME/.tmux/plugins/tpm"
"$HOME/.tmux/plugins/tpm/bin/install_plugins" >/dev/null && ok "TPM + plugins"

# ── 4. Node (nvm) ─────────────────────────────────────────────
setup_node

# ── 5. pnpm: herramientas globales ────────────────────────────
say "pnpm globales (opencode, codegraph, copilot)"
export PNPM_HOME="$HOME/Library/pnpm"; export PATH="$PNPM_HOME/bin:$PATH"
pnpm setup >/dev/null 2>&1 || true
pnpm add -g opencode-ai @colbymchenry/codegraph @github/copilot
pnpm approve -g opencode-ai @github/copilot >/dev/null 2>&1 || true

say "opencode: context-mode + codegraph"
opencode plugin context-mode --global || echo "    (revisa: opencode plugin context-mode --global)"

# ── 6. Docker con Colima ──────────────────────────────────────
say "Colima"
brew services start colima >/dev/null 2>&1 || true
docker context use colima >/dev/null 2>&1 && ok "docker context = colima" || true

# ── 7. Neovim: plugins, LSP y parsers (headless) ──────────────
say "Neovim (puede tardar unos minutos)"
nvim --headless "+lua vim.wait(1000)" +qa >/dev/null 2>&1 || true
nvim --headless "+MasonToolsInstallSync" +qa >/dev/null 2>&1 || true
ok "nvim listo"

say "Listo ✨  Abre una terminal nueva. Pasos manuales en el README (iTerm2 y logins)."

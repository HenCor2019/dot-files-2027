#!/usr/bin/env bash
# projects (alias p) — abre un proyecto de ~/projects en tmux
#
#   p              elige un proyecto (fzf) y luego sus repos (TAB marca varios)
#   p <proyecto>   salta directo a ese proyecto (o filtra la lista si no existe exacto)
#   p <proyecto> t-1234   (pendiente) analizar la task con Claude Code
#
# Layout por proyecto:
#   sesión "<proyecto>":        ventana 1 "main" = terminal, ventana 2 = agente
#   sesión "<proyecto>-<repo>": una por repo elegido (salta entre ellas con prefix+s)
#
# Config opcional por proyecto en <proyecto>/.project (solo líneas KEY=VALUE):
#   AGENT=copilot        agente de la ventana 2 (por defecto: $PROJECTS_AGENT o claude)

set -euo pipefail

ROOT="${PROJECTS_ROOT:-$HOME/projects}"
DEFAULT_AGENT="${PROJECTS_AGENT:-claude}"

die() { printf 'projects: %s\n' "$*" >&2; exit 1; }

# tmux no admite '.' ni ':' en nombres de sesión
session_name() { local n="${1#.}"; printf '%s' "${n//[.:]/_}"; }

[ -d "$ROOT" ] || die "no existe $ROOT (créalo o define PROJECTS_ROOT)"
command -v tmux >/dev/null || die "falta tmux"
command -v fzf  >/dev/null || die "falta fzf"

case "${1:-}" in
  -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
esac

# ── 1. Elegir proyecto ────────────────────────────────────────
project=""
if [ -n "${1:-}" ] && [ -d "$ROOT/$1" ]; then
  project="$1"
else
  projects=()
  for d in "$ROOT"/*/; do [ -d "$d" ] && projects+=("$(basename "$d")"); done
  [ ${#projects[@]} -gt 0 ] || die "no hay proyectos en $ROOT"
  project="$(
    printf '%s\n' "${projects[@]}" | fzf \
      --query="${1:-}" --select-1 --exit-0 \
      --prompt='proyecto > ' \
      --header='ENTER abrir · ESC salir' \
      --preview "ls -1 '$ROOT/{}'" \
      --preview-window=right:50%
  )" || true
  [ -n "$project" ] || exit 0
fi

DIR="$ROOT/$project"
SESSION="$(session_name "$project")"

if [ -n "${2:-}" ]; then
  case "$2" in
    t-*|T-*) die "el modo task ($2) todavía no está implementado" ;;
    *) die "argumento desconocido: $2" ;;
  esac
fi

# ── 2. Config del proyecto (.project, sin ejecutar nada) ─────
AGENT="$DEFAULT_AGENT"
if [ -f "$DIR/.project" ]; then
  v="$(sed -n 's/^[[:space:]]*AGENT[[:space:]]*=[[:space:]]*//p' "$DIR/.project" | tail -1 | tr -d "\"'")"
  [ -n "$v" ] && AGENT="$v"
fi

# ── 3. Elegir repos (carpetas de primer nivel con .git) ──────
repos=()
for d in "$DIR"/*/; do
  [ -e "$d/.git" ] && repos+=("$(basename "$d")")
done

selected=()
if [ ${#repos[@]} -gt 0 ]; then
  # Esc o Enter sin marcar = solo abrir la sesión del proyecto
  while IFS= read -r r; do [ -n "$r" ] && selected+=("$r"); done < <(
    printf '%s\n' "${repos[@]}" | fzf --multi \
      --prompt="$project > " \
      --header='TAB marcar · ENTER abrir · ESC ninguno' \
      --preview "git -C '$DIR/{}' branch --show-current; echo; git -C '$DIR/{}' log --oneline -10 --color=always" \
      --preview-window=right:60% || true
  )
fi

# ── 4. Sesión base del proyecto ──────────────────────────────
if ! tmux has-session -t "=$SESSION" 2>/dev/null; then
  tmux new-session -d -s "$SESSION" -n main -c "$DIR"
  if command -v "$AGENT" >/dev/null; then
    tmux new-window -d -t "=$SESSION:" -n "$AGENT" -c "$DIR" "$AGENT; exec \$SHELL"
  else
    tmux new-window -d -t "=$SESSION:" -n "$AGENT" -c "$DIR"
    tmux send-keys -t "=$SESSION:$AGENT" "echo 'projects: no encuentro $AGENT'" Enter
  fi
fi

# ── 5. Una sesión por repo, en segundo plano (sin duplicar) ──
for r in ${selected[@]+"${selected[@]}"}; do
  name="$SESSION-$(session_name "$r")"
  tmux has-session -t "=$name" 2>/dev/null && continue
  tmux new-session -d -s "$name" -n "$r" -c "$DIR/$r"
done

# ── 6. Entrar ─────────────────────────────────────────────────
if [ -n "${TMUX:-}" ]; then
  tmux switch-client -t "=$SESSION"
else
  exec tmux attach-session -t "=$SESSION"
fi

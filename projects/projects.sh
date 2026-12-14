#!/usr/bin/env bash
# projects (alias p) — abre un proyecto de ~/projects en tmux
#
#   p              elige un proyecto (fzf) y luego sus repos (TAB marca varios)
#   p <proyecto>   salta directo a ese proyecto (o filtra la lista si no existe exacto)
#   p <proyecto> -a <agente>   abre ese agente sin preguntar (claude, copilot, opencode o none)
#   p <proyecto> -t <proveedor>=<id>   (pendiente) analizar una task, p. ej. -t azure=1234
#
# Layout por proyecto:
#   sesión "<proyecto>":        ventana 1 "main" = terminal, ventana del agente
#                               (al crearla pregunta cuál, entre los instalados;
#                               queda marcada con @agent)
#                               ventana "stack" = lazydocker, si algún repo elegido
#                               tiene docker-compose/compose o .project dice DOCKER=1
#   sesión "<proyecto>-<repo>": una por repo elegido (salta entre ellas con prefix+s)
#   En nvim, ,ca abre un popup con la ventana del agente de la sesión del proyecto
#
# Config opcional por proyecto en <proyecto>/.project (solo líneas KEY=VALUE):
#   AGENT=opencode       agente preseleccionado (por defecto: $PROJECTS_AGENT o claude)
#   DOCKER=1             abre siempre la ventana "stack" (0 = nunca; sin la línea, se detecta)

set -euo pipefail

ROOT="${PROJECTS_ROOT:-$HOME/projects}"
DEFAULT_AGENT="${PROJECTS_AGENT:-claude}"
AGENTS=(claude copilot opencode)   # agentes que se detectan

die() { printf 'projects: %s\n' "$*" >&2; exit 1; }

# tmux no admite '.' ni ':' en nombres de sesión
session_name() { local n="${1#.}"; printf '%s' "${n//[.:]/_}"; }

[ -d "$ROOT" ] || die "no existe $ROOT (créalo o define PROJECTS_ROOT)"
command -v tmux >/dev/null || die "falta tmux"
command -v fzf  >/dev/null || die "falta fzf"

# ── 0. Argumentos: [proyecto] [-a agente] [-t proveedor=id] ──
AGENT_ARG="" TASK="" args=()
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    -a|--agent) [ -n "${2:-}" ] || die "-a necesita un agente"; AGENT_ARG="$2"; shift 2 ;;
    -a=*|--agent=*) AGENT_ARG="${1#*=}"; shift ;;
    -t|--task) [ -n "${2:-}" ] || die "-t necesita <proveedor>=<id>"; TASK="$2"; shift 2 ;;
    -t=*|--task=*) TASK="${1#*=}"; shift ;;
    -*) die "opción desconocida: $1" ;;
    *) args+=("$1"); shift ;;
  esac
done
[ ${#args[@]} -le 1 ] || die "argumento desconocido: ${args[1]}"

# La task lleva su proveedor (azure=1234, jira=ABC-12…) para no casarse con uno
TASK_PROVIDER="" TASK_ID=""
if [ -n "$TASK" ]; then
  case "$TASK" in
    *=*) TASK_PROVIDER="${TASK%%=*}" TASK_ID="${TASK#*=}" ;;
    *) die "-t espera <proveedor>=<id>, p. ej. -t azure=1234" ;;
  esac
  [ -n "$TASK_PROVIDER" ] && [ -n "$TASK_ID" ] || die "-t espera <proveedor>=<id>, p. ej. -t azure=1234"
fi
set -- ${args[@]+"${args[@]}"}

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

[ -z "$TASK" ] || die "el modo task ($TASK_PROVIDER #$TASK_ID) todavía no está implementado"

# ── 2. Config del proyecto (.project, sin ejecutar nada) ─────
project_conf() {   # project_conf KEY → valor (vacío si no está)
  [ -f "$DIR/.project" ] || return 0
  sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$DIR/.project" | tail -1 | tr -d "\"'"
}
AGENT="$DEFAULT_AGENT"
v="$(project_conf AGENT)"; [ -n "$v" ] && AGENT="$v"
DOCKER="$(project_conf DOCKER)"
case "$DOCKER" in ""|0|1) ;; *) die "DOCKER en $DIR/.project debe ser 1 o 0 (no '$DOCKER')" ;; esac

# Elegir agente: solo si la sesión todavía no existe (si existe, ya tiene el suyo)
if [ -n "$AGENT_ARG" ]; then
  AGENT="$AGENT_ARG"
  case "$AGENT" in none|ninguno) ;; *) command -v "$AGENT" >/dev/null || die "no encuentro $AGENT" ;; esac
elif ! tmux has-session -t "=$SESSION" 2>/dev/null; then
  installed=()
  for a in "${AGENTS[@]}"; do command -v "$a" >/dev/null && installed+=("$a"); done
  if [ ${#installed[@]} -eq 1 ]; then
    AGENT="${installed[0]}"
  elif [ ${#installed[@]} -gt 1 ]; then
    # el preseleccionado va primero; ESC = preseleccionado
    options=()
    for a in "${installed[@]}"; do [ "$a" = "$AGENT" ] && options=("$a"); done
    for a in "${installed[@]}"; do [ "$a" = "$AGENT" ] || options+=("$a"); done
    options+=(none)
    choice="$(
      printf '%s\n' "${options[@]}" | fzf \
        --prompt="$project · agente > " \
        --header='ENTER abrir · ESC el primero · none = sin agente' \
        --height=~10 --reverse --no-sort
    )" || true
    AGENT="${choice:-${options[0]}}"
  fi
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
  # @project: el popup del agente en nvim (,ca) lo usa para encontrar la sesión base
  tmux set-option -t "=$SESSION:" @project "$SESSION"
  if [ "$AGENT" = none ] || [ "$AGENT" = ninguno ]; then
    :
  else
    # @agent marca la ventana: el popup de nvim (,ca) la busca así y no por
    # número, porque sin agente la ventana 2 puede ser "stack" (lazydocker)
    # El agente se escribe en una shell interactiva (no "agente; exec $SHELL"):
    # así corre en primer plano y tmux lo ve en #{pane_current_command}, que es
    # lo que ,ca revisa; al salir del agente quedas en esa misma shell.
    win="$(tmux new-window -d -P -F '#{window_id}' -t "=$SESSION:" -n "$AGENT" -c "$DIR")"
    if command -v "$AGENT" >/dev/null; then
      tmux send-keys -t "$win" "$AGENT" Enter
    else
      tmux send-keys -t "$win" "echo 'projects: no encuentro $AGENT'" Enter
    fi
    tmux set-option -w -t "$win" @agent "$AGENT"
  fi
fi

# ── 4b. Ventana "stack" (lazydocker) ─────────────────────────
# Se abre en la carpeta del proyecto: ahí lazydocker muestra todos los
# contenedores, agrupados por proyecto de compose (= nombre del repo).
has_compose() {
  local f
  for f in docker-compose.yml docker-compose.yaml compose.yml compose.yaml; do
    [ -f "$1/$f" ] && return 0
  done
  return 1
}
want_stack=false
case "$DOCKER" in
  1) want_stack=true ;;
  0) ;;
  *) for r in ${selected[@]+"${selected[@]}"}; do
       has_compose "$DIR/$r" && { want_stack=true; break; }
     done ;;
esac
if $want_stack && command -v lazydocker >/dev/null \
   && ! grep -qx stack < <(tmux list-windows -t "=$SESSION" -F '#W'); then
  tmux new-window -d -t "=$SESSION:" -n stack -c "$DIR" "lazydocker; exec \$SHELL"
fi

# ── 5. Una sesión por repo, en segundo plano (sin duplicar) ──
for r in ${selected[@]+"${selected[@]}"}; do
  name="$SESSION-$(session_name "$r")"
  tmux has-session -t "=$name" 2>/dev/null && continue
  tmux new-session -d -s "$name" -n "$r" -c "$DIR/$r"
  tmux set-option -t "=$name:" @project "$SESSION"
done

# ── 6. Entrar ─────────────────────────────────────────────────
if [ -n "${TMUX:-}" ]; then
  tmux switch-client -t "=$SESSION"
else
  exec tmux attach-session -t "=$SESSION"
fi

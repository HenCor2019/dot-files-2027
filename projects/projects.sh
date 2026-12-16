#!/usr/bin/env bash
# projects (alias p) — abre un proyecto de ~/projects en tmux
#
#   p              elige un proyecto (fzf) y luego sus repos (TAB marca varios)
#   p <proyecto>   salta directo a ese proyecto (o filtra la lista si no existe exacto)
#   p <proyecto> -a <agente>   abre ese agente sin preguntar (claude, copilot, opencode o none)
#   p <proyecto> -t <proveedor>=<id>   analizar una task, p. ej. -t azure=1234:
#                  abre la sesión y una ventana "task-<id>" que trae la task y la
#                  analiza en segundo plano con TASK_AGENT, en solo lectura
#                  y te deja confirmar en fzf los repos que propone; al final abre
#                  una sesión por repo (y "stack") y escribe la ruta del análisis
#                  en el agente, sin Enter
#   p <proyecto> -t azure=1234 --refresh   vuelve a traer y analizar la task
#                  aunque esté en caché (~/.cache/projects/tasks/)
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
#   AGENTS_ALLOWED=copilot,opencode   únicos agentes permitidos para el código del
#                        proyecto (fzf solo ofrece esos y -a con otro falla); sin la
#                        línea, todos
#   AZURE_ORG=mi-org     organización de Azure DevOps para -t azure=<id> (o su URL)
#   AZURE_CONFIG_DIR=~/.azure-mi-org   login de az separado para esta organización
#   TASK_AGENT=copilot   quién analiza las tasks (copilot o claude; por defecto AGENT)
#   COPILOT_LOGIN=usuario   con TASK_AGENT=copilot, la cuenta que debe estar logueada

set -euo pipefail

ROOT="${PROJECTS_ROOT:-$HOME/projects}"
DEFAULT_AGENT="${PROJECTS_AGENT:-claude}"
AGENTS=(claude copilot opencode)   # agentes que se detectan

die() {
  printf 'projects: %s\n' "$*" >&2
  # En la ventana task-<id> nadie está mirando: avisar también en la barra de tmux
  if [ "${TASK_RUN:-0}" = 1 ] && [ -n "${TMUX:-}" ]; then
    tmux display-message "task ${TASK_ID:-?}: error, mira la ventana task-${TASK_ID:-?}" || true
  fi
  exit 1
}

# tmux no admite '.' ni ':' en nombres de sesión
session_name() { local n="${1#.}"; printf '%s' "${n//[.:]/_}"; }

[ -d "$ROOT" ] || die "no existe $ROOT (créalo o define PROJECTS_ROOT)"
command -v tmux >/dev/null || die "falta tmux"
command -v fzf  >/dev/null || die "falta fzf"

# ── 0. Argumentos: [proyecto] [-a agente] [-t proveedor=id] ──
AGENT_ARG="" TASK="" REFRESH=0 TASK_RUN=0 args=()
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) sed -n '2,/^$/p' "$0"; exit 0 ;;
    -a|--agent) [ -n "${2:-}" ] || die "-a necesita un agente"; AGENT_ARG="$2"; shift 2 ;;
    -a=*|--agent=*) AGENT_ARG="${1#*=}"; shift ;;
    -t|--task) [ -n "${2:-}" ] || die "-t necesita <proveedor>=<id>"; TASK="$2"; shift 2 ;;
    -t=*|--task=*) TASK="${1#*=}"; shift ;;
    --refresh) REFRESH=1; shift ;;
    --_task-run) TASK_RUN=1; shift ;;   # interno: lo que corre la ventana task-<id>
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
  case "$TASK_PROVIDER" in
    azure) case "$TASK_ID" in *[!0-9]*) die "el id de Azure es un número: -t azure=1234 (no '$TASK_ID')" ;; esac ;;
    *) die "proveedor de task desconocido: '$TASK_PROVIDER' (por ahora solo azure)" ;;
  esac
fi
[ "$REFRESH" = 0 ] || [ -n "$TASK" ] || die "--refresh solo sirve con -t <proveedor>=<id>"
[ "$TASK_RUN" = 0 ] || [ -n "$TASK" ] || die "--_task-run es interno y necesita -t"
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
# Ruta absoluta de este script: la ventana task-<id> lo vuelve a llamar
SELF="$(cd "$(dirname "$0")" && pwd -P)/$(basename "$0")"


# ── 2. Config del proyecto (.project, sin ejecutar nada) ─────
project_conf() {   # project_conf KEY → valor (vacío si no está)
  [ -f "$DIR/.project" ] || return 0
  sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$DIR/.project" | tail -1 | tr -d "\"'"
}
AGENT="$DEFAULT_AGENT"
v="$(project_conf AGENT)"; [ -n "$v" ] && AGENT="$v"
DOCKER="$(project_conf DOCKER)"
case "$DOCKER" in ""|0|1) ;; *) die "DOCKER en $DIR/.project debe ser 1 o 0 (no '$DOCKER')" ;; esac

# AGENTS_ALLOWED=copilot,opencode: el código del proyecto solo pasa por esos
# agentes (cada uno usa una cuenta distinta). Sin la línea, se permiten todos.
allowed=()
v="$(project_conf AGENTS_ALLOWED)"
if [ -n "$v" ]; then
  IFS=',' read -r -a parts <<< "$v"
  for a in ${parts[@]+"${parts[@]}"}; do
    a="$(printf '%s' "$a" | tr -d '[:space:]')"
    [ -n "$a" ] || continue
    case " ${AGENTS[*]} " in
      *" $a "*) allowed+=("$a") ;;
      *) die "AGENTS_ALLOWED en $DIR/.project: agente desconocido '$a' (usa: ${AGENTS[*]})" ;;
    esac
  done
  [ ${#allowed[@]} -gt 0 ] || die "AGENTS_ALLOWED en $DIR/.project está vacío"
fi
agent_allowed() {   # agent_allowed <agente> → 0 si el proyecto lo permite (none siempre)
  case "$1" in none|ninguno) return 0 ;; esac
  [ ${#allowed[@]} -eq 0 ] && return 0
  case " ${allowed[*]} " in *" $1 "*) return 0 ;; esac
  return 1
}
allowed_list() { if [ ${#allowed[@]} -gt 0 ]; then local IFS=,; printf '%s' "${allowed[*]}"; fi; }
# Si el preseleccionado no está permitido, se usa el primero de la lista
agent_allowed "$AGENT" || AGENT="${allowed[0]}"


# ── Abrir repos: lo usan el modo normal (pasos 4b y 5) y el modo task ──
# Ventana "stack" (lazydocker), en la carpeta del proyecto: ahí lazydocker
# muestra todos los contenedores, agrupados por proyecto de compose (= repo).
has_compose() {
  local f
  for f in docker-compose.yml docker-compose.yaml compose.yml compose.yaml; do
    [ -f "$1/$f" ] && return 0
  done
  return 1
}
open_stack() {   # open_stack <repo>…: si DOCKER=1, o si algún repo tiene compose
  local want=false r
  case "$DOCKER" in
    1) want=true ;;
    0) ;;
    *) for r in "$@"; do
         has_compose "$DIR/$r" && { want=true; break; }
       done ;;
  esac
  if $want && command -v lazydocker >/dev/null \
     && ! grep -qx stack < <(tmux list-windows -t "=$SESSION" -F '#W'); then
    tmux new-window -d -t "=$SESSION:" -n stack -c "$DIR" "lazydocker; exec \$SHELL"
  fi
  return 0
}
open_repo_sessions() {   # open_repo_sessions <repo>…: una sesión por repo, sin duplicar
  local r name
  for r in "$@"; do
    name="$SESSION-$(session_name "$r")"
    tmux has-session -t "=$name" 2>/dev/null && continue
    tmux new-session -d -s "$name" -n "$r" -c "$DIR/$r"
    tmux set-option -t "=$name:" @project "$SESSION"
  done
  return 0
}

# ── 2b. Modo task: traer la task (lo hace el script, no el agente) ──
# Cada proveedor tiene su task_fetch_<proveedor>, que deja en $TASK_BASE:
#   .task.md   la task en markdown corto (nunca el JSON crudo: ahorra tokens)
TASK_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/projects/tasks"
TASK_BASE="$TASK_CACHE/$TASK_PROVIDER-$TASK_ID"

# Funciones de jq para pasar el HTML de Azure a texto y recortar lo largo
# shellcheck disable=SC2016  # los $ son variables de jq, no de bash
JQ_LIB='
def text: (. // "") | tostring
  | gsub("<br\\s*/?>|</(p|div|li|tr|ul|ol|table|h[1-6])>"; "\n"; "i")
  | gsub("<li[^>]*>"; "- "; "i")
  | gsub("<[^>]+>"; "")
  | gsub("&nbsp;"; " ") | gsub("&lt;"; "<") | gsub("&gt;"; ">")
  | gsub("&quot;"; "\"") | gsub("&#39;"; "\u0027") | gsub("&amp;"; "&")
  | gsub("[ \t]+\n"; "\n") | gsub("\n{3,}"; "\n\n") | gsub("^\\s+|\\s+$"; "");
def cut($n): if length > $n then .[0:$n] + " …(recortado)" else . end;
def section($title): if . == "" then empty else "\n## \($title)\n\n\(.)" end;
'

AZ_ORG="" AZ_ERR=""
# az_json <salida> <args de az…>: guarda el JSON; si falla, deja el error en AZ_ERR
az_json() {
  local out="$1"; shift
  if az "$@" --org "$AZ_ORG" -o json >"$out" 2>"$out.err"; then
    rm -f "$out.err"; return 0
  fi
  AZ_ERR="$(tail -3 "$out.err")"; rm -f "$out.err"; return 1
}
azure_setup() {
  local v
  v="$(project_conf AZURE_ORG)"
  [ -n "$v" ] || die "falta AZURE_ORG en $DIR/.project (p. ej. AZURE_ORG=mi-org)"
  case "$v" in http*) AZ_ORG="${v%/}" ;; *) AZ_ORG="https://dev.azure.com/$v" ;; esac
  # Un login por organización: az guarda tokens (y extensiones) en AZURE_CONFIG_DIR
  v="$(project_conf AZURE_CONFIG_DIR)"
  if [ -n "$v" ]; then
    v="${v/#\~/$HOME}"
    export AZURE_CONFIG_DIR="$v"
  fi
  command -v az >/dev/null || die "falta az: brew install azure-cli"
  command -v jq >/dev/null || die "falta jq: brew install jq"
  az extension show --name azure-devops >/dev/null 2>&1 \
    || die "falta la extensión de az: ${AZURE_CONFIG_DIR:+AZURE_CONFIG_DIR=$AZURE_CONFIG_DIR }az extension add --name azure-devops"
}
task_fetch_azure() {   # task_fetch_azure <id>
  local id="$1" tmp ids
  azure_setup
  tmp="$(mktemp -d)"
  if ! az_json "$tmp/wi.json" boards work-item show --id "$id"; then
    rm -rf "$tmp"
    case "$AZ_ERR" in
      *login*|*Login*|*401*|*nauthori*|*credential*|*PAT*)
        die "sin login en $AZ_ORG: corre ${AZURE_CONFIG_DIR:+AZURE_CONFIG_DIR=$AZURE_CONFIG_DIR }az login (o az devops login con un PAT)" ;;
      *) die "no pude traer la task $id de $AZ_ORG: $AZ_ERR" ;;
    esac
  fi

  # Parent, hijos y relacionados: id y título (una sola consulta WIQL, máx. 20)
  ids="$(jq -r '[.relations[]? | .url | capture("/workItems/(?<n>[0-9]+)$").n] | unique | .[:20] | join(",")' "$tmp/wi.json")"
  echo '[]' > "$tmp/rel.json"
  if [ -n "$ids" ]; then
    az_json "$tmp/rel.json" boards query \
        --wiql "SELECT [System.Id], [System.Title], [System.WorkItemType], [System.State] FROM workitems WHERE [System.Id] IN ($ids)" \
      || { printf 'projects: aviso: sin títulos de los relacionados: %s\n' "$AZ_ERR" >&2; echo '[]' > "$tmp/rel.json"; }
  fi

  # Comentarios (los 10 más recientes); si falla, se sigue sin ellos
  echo '{}' > "$tmp/comments.json"
  # shellcheck disable=SC2016  # $top es un parámetro de la API de Azure
  az_json "$tmp/comments.json" devops invoke --area wit --resource comments \
      --route-parameters "project=$(jq -r '.fields["System.TeamProject"] // ""' "$tmp/wi.json")" "workItemId=$id" \
      --query-parameters '$top=10' order=desc --api-version 7.1-preview.4 \
    || { printf 'projects: aviso: sin comentarios: %s\n' "$AZ_ERR" >&2; echo '{}' > "$tmp/comments.json"; }

  jq -r --slurpfile rel "$tmp/rel.json" --slurpfile com "$tmp/comments.json" "$JQ_LIB"'
    .fields as $f
    | ($rel[0] // [] | map({key: (.id|tostring), value: .fields}) | from_entries) as $info
    | "# \($f["System.WorkItemType"] // "Work item") \(.id): \($f["System.Title"] // "")",
      "",
      "- Estado: \($f["System.State"] // "?") · Area: \($f["System.AreaPath"] // "-") · Tags: \(($f["System.Tags"] // "-") | gsub("; "; ", "))",
      ($f["System.Description"] | text | cut(6000) | section("Descripción")),
      ($f["Microsoft.VSTS.Common.AcceptanceCriteria"] | text | cut(4000) | section("Criterios de aceptación")),
      ($f["Microsoft.VSTS.TCM.ReproSteps"] | text | cut(4000) | section("Repro steps")),
      ([.relations[]? | select(.url | test("/workItems/[0-9]+$"))
        | (.url | capture("/workItems/(?<n>[0-9]+)$").n) as $n
        | "- \(.attributes.name // .rel) #\($n): \($info[$n]["System.Title"] // "(sin título)")"
          + (if $info[$n] then " (\($info[$n]["System.WorkItemType"]), \($info[$n]["System.State"]))" else "" end)]
        | join("\n") | section("Relacionados")),
      ([$com[0].comments // [] | reverse[]
        | "- **\(.createdBy.displayName // "?")** (\(.createdDate // "" | .[0:10])): \(.text | text | gsub("\n+"; " ") | cut(1500))"]
        | join("\n") | section("Comentarios"))
  ' "$tmp/wi.json" > "$tmp/task.md"

  mkdir -p "$TASK_CACHE"
  mv "$tmp/task.md" "$TASK_BASE.task.md"
  rm -rf "$tmp"
}
task_fetch() {   # trae la task si no está en caché (o con --refresh)
  if [ "$REFRESH" = 0 ] && [ -s "$TASK_BASE.task.md" ]; then return 0; fi
  case "$TASK_PROVIDER" in
    azure) task_fetch_azure "$TASK_ID" ;;
    *) die "proveedor de task desconocido: $TASK_PROVIDER" ;;
  esac
}

# Repos del proyecto: carpetas de primer nivel con .git
list_repos() {
  local d
  for d in "$DIR"/*/; do
    [ -e "$d/.git" ] && basename "$d"
  done
  return 0
}

# ── 2c. Modo task: análisis en solo lectura con TASK_AGENT ──
# TASK_AGENT=copilot elige quién analiza (por defecto, el agente del proyecto).
# Corre sin interacción y en solo lectura (probado con cada CLI):
#   copilot … --deny-tool write < prompt: no edita ni crea archivos, y sin
#                    interacción rechaza los comandos de shell que no son de lectura
#   claude -p --tools Read,Grep,Glob < prompt: solo tiene herramientas de lectura
# opencode no: su agente "plan" no escribe porque el modelo obedece, no porque
# se lo impidan.
TASK_AGENT="$(project_conf TASK_AGENT)"; [ -n "$TASK_AGENT" ] || TASK_AGENT="$AGENT"
copilot_login() {   # login activo de la Copilot CLI (su config.json trae comentarios //)
  local f="${COPILOT_HOME:-$HOME/.copilot}/config.json"
  [ -f "$f" ] || return 0
  sed '/^[[:space:]]*\/\//d' "$f" | jq -r '.lastLoggedInUser.login // empty' 2>/dev/null || true
}
task_agent_check() {
  local want have
  case "$TASK_AGENT" in
    copilot|claude) ;;
    opencode) die "TASK_AGENT=opencode: no puedo garantizar que analice en solo lectura; usa copilot o claude en $DIR/.project" ;;
    none|ninguno) die "el modo task necesita un agente que analice: define TASK_AGENT=copilot o claude en $DIR/.project" ;;
    *) die "TASK_AGENT en $DIR/.project: agente desconocido '$TASK_AGENT' (usa copilot o claude)" ;;
  esac
  agent_allowed "$TASK_AGENT" \
    || die "TASK_AGENT=$TASK_AGENT no está en AGENTS_ALLOWED ($(allowed_list)) de $DIR/.project"
  command -v "$TASK_AGENT" >/dev/null || die "no encuentro $TASK_AGENT (TASK_AGENT)"
  command -v jq >/dev/null || die "falta jq: brew install jq"
  # COPILOT_LOGIN=usuario: que el código no pase por otra cuenta de Copilot
  want="$(project_conf COPILOT_LOGIN)"
  if [ "$TASK_AGENT" = copilot ] && [ -n "$want" ]; then
    have="$(copilot_login)"
    [ "$have" = "$want" ] \
      || die "Copilot está logueado como '${have:-nadie}', no como $want (COPILOT_LOGIN en $DIR/.project): corre copilot login"
  fi
}

task_prompt() {   # el prompt del análisis: instrucciones, repos y la task en markdown
  cat <<EOF
Analiza la task de abajo en modo SOLO LECTURA. No crees, edites ni borres
archivos, no hagas commits ni cambies de rama, no instales nada ni levantes
servicios: solo lee código y usa comandos de lectura (git log, git grep, ls).

Estás en $DIR. Cada carpeta de la lista es un repo git. Decide cuáles hay que
tocar para resolver la task. No escribas la solución ni listes archivos a
cambiar: eso lo hará otro agente leyendo el código.

Repos:
$(list_repos | sed 's/^/- /')

Responde en markdown con una sección corta (máximo 5 puntos):

## Dudas y riesgos
- Lo que la task no aclara (cosas que habría que preguntarle al humano) o lo
  que el cambio podría romper

Y termina con una línea por cada repo que hay que tocar, en este formato exacto
y sin nada después (solo nombres de la lista; la evidencia es una sola ruta,
relativa al repo, que muestre por qué):
REPO: <repo> | alta|media|baja | <por qué, una línea> | <ruta/de/evidencia>
Si no puedes determinar qué repos tocar, escribe en su lugar una sola línea:
SIN_REPOS: <por qué>

# La task

EOF
  cat "$TASK_BASE.task.md"
}

task_analyze() {   # deja el análisis en $TASK_BASE.md (lo reutiliza salvo --refresh)
  local out="$TASK_BASE.md" tmp pfile rc=0
  if [ "$REFRESH" = 0 ] && [ -s "$out" ]; then
    printf 'projects: reutilizo el análisis de %s (--refresh para rehacerlo)\n\n' "$out"
    cat "$out"
    return 0
  fi
  # El prompt va por stdin, no como argumento: con un argumento de más de
  # ~1000 caracteres el proceso muere al arrancar (Killed: 9, probablemente el
  # antivirus de la máquina vigilando líneas de comando largas)
  pfile="$(mktemp)"
  task_prompt > "$pfile"
  tmp="$(mktemp)"
  printf 'projects: analizando %s-%s con %s en solo lectura (tarda unos minutos)…\n\n' \
    "$TASK_PROVIDER" "$TASK_ID" "$TASK_AGENT"
  case "$TASK_AGENT" in
    # Con stdin redirigido copilot corre sin interacción, igual que con -p
    copilot) (cd "$DIR" && copilot -s --no-ask-user --no-auto-update \
                --deny-tool write --deny-tool memory < "$pfile") | tee "$tmp" || rc=$? ;;
    claude)  (cd "$DIR" && claude -p --tools Read,Grep,Glob < "$pfile") | tee "$tmp" || rc=$? ;;
  esac
  rm -f "$pfile"
  if [ "$rc" != 0 ] || [ ! -s "$tmp" ]; then
    rm -f "$tmp"
    [ "$rc" != 137 ] || die "$TASK_AGENT murió por una señal externa (Killed: 9: el antivirus, una actualización o falta de memoria); reintenta con: p $project -t $TASK"
    die "$TASK_AGENT terminó con error (código $rc); no guardé el análisis"
  fi
  # El archivo se basta solo: el agente que implementa lo lee sin más contexto
  {
    printf '# Task %s-%s: análisis para implementar\n\n' "$TASK_PROVIDER" "$TASK_ID"
    printf '> Lo analizó %s en solo lectura el %s, sin cambiar nada.\n' "$TASK_AGENT" "$(date '+%Y-%m-%d %H:%M')"
    printf '> Es un punto de partida: verifica las rutas antes de cambiar nada y\n'
    printf '> revisa los criterios de aceptación de la task.\n\n'
    sed 's/^# /## /' "$TASK_BASE.task.md"
    printf '\n---\n\n# Análisis\n\n'
    cat "$tmp"
  } > "$out.tmp"
  mv "$out.tmp" "$out"
  rm -f "$tmp"
}

notify() { [ -z "${TMUX:-}" ] || tmux display-message "$*"; }

trim() { local v="$1"; v="${v#"${v%%[![:space:]]*}"}"; printf '%s' "${v%"${v##*[![:space:]]}"}"; }

# ── Task 4. Validar la propuesta del análisis ──
# Lee las líneas "REPO: repo | confianza | por qué | evidencia" y deja en
# $TASK_BASE.proposal "repo|confianza|por qué|evidencia|aviso" (con | y no tab:
# bash junta tabs seguidos y se perderían los campos vacíos),
# de confianza alta a baja. Ignora (con aviso) los repos que no existen.
task_proposal() {
  local line repo conf why ev warn rank
  : > "$TASK_BASE.proposal.tmp"
  while IFS= read -r line; do
    IFS='|' read -r repo conf why ev <<< "${line#REPO:}"
    repo="$(trim "${repo//\`/}")"
    conf="$(trim "$conf" | tr '[:upper:]' '[:lower:]')"
    why="$(trim "$why")"
    ev="$(trim "${ev//\`/}")"
    ev="$(trim "${ev%%|*}")"   # si el agente puso un | de más, sobra lo que sigue
    ev="${ev%%:[0-9]*}"   # src/x.ts:26 → src/x.ts
    if [ -z "$repo" ] || [ ! -e "$DIR/$repo/.git" ]; then
      printf 'projects: aviso: ignoro "%s": no es un repo de %s\n' "$repo" "$project" >&2
      continue
    fi
    grep -qxF "$repo" < <(cut -d'|' -f2 "$TASK_BASE.proposal.tmp") && continue
    warn=""
    if [ -z "$ev" ] || { [ ! -e "$DIR/$repo/$ev" ] && [ ! -e "$DIR/$ev" ]; }; then
      warn="⚠ evidencia no encontrada"
    fi
    case "$conf" in alta) rank=1 ;; media) rank=2 ;; baja) rank=3 ;; *) rank=4 ;; esac
    printf '%s|%s|%s|%s|%s|%s\n' "$rank" "$repo" "$conf" "$why" "$ev" "$warn" >> "$TASK_BASE.proposal.tmp"
  done < <(grep '^REPO:' "$TASK_BASE.md" || true)
  sort -t '|' -k1,1n -s "$TASK_BASE.proposal.tmp" | cut -d'|' -f2- > "$TASK_BASE.proposal"
  rm -f "$TASK_BASE.proposal.tmp"
}

# ── Task 4b. Confirmar en fzf: propuestos arriba, después el resto de repos.
# Marcados: los que elegiste la última vez (si retomas la task) o, la primera
# vez y con --refresh, los de confianza alta. Deja la elección en $TASK_BASE.selected
task_confirm() {
  local width=0 r bind="" i=0 list preview header
  local marked=()
  while IFS= read -r r; do [ ${#r} -gt "$width" ] && width=${#r}; done < <(list_repos)
  list="$(
    while IFS='|' read -r r conf _ _ warn; do
      printf '%-*s  %-5s %s\n' "$width" "$r" "$conf" "$warn"
    done < "$TASK_BASE.proposal"
    list_repos | while IFS= read -r r; do
      grep -qxF "$r" < <(cut -d'|' -f1 "$TASK_BASE.proposal") || printf '%-*s  -\n' "$width" "$r"
    done
  )"
  if [ "$REFRESH" = 0 ] && [ -s "$TASK_BASE.selected" ]; then
    while IFS= read -r r; do [ -n "$r" ] && marked+=("$r"); done < "$TASK_BASE.selected"
    header="TAB marcar · ENTER abrir · ESC ninguno (marcados: tu elección anterior)"
  else
    while IFS='|' read -r r conf _; do [ "$conf" = alta ] && marked+=("$r"); done < "$TASK_BASE.proposal"
    header="TAB marcar · ENTER abrir · ESC ninguno (alta ya marcados)"
  fi
  # pos(N)+select por cada repo marcado, según su lugar en la lista
  while IFS= read -r r; do
    i=$((i + 1))
    case " ${marked[*]+"${marked[*]}"} " in *" $r "*) bind="${bind}pos($i)+select+" ;; esac
  done < <(printf '%s\n' "$list" | awk '{ print $1 }')
  preview="awk -F '|' -v r={1} '\$1 == r { f = 1; print \"Confianza: \" \$2; print \"Por qué:   \" \$3; print \"Evidencia: \" \$4 \" \" \$5 }
    END { if (!f) print \"(no lo propuso el análisis)\" }' $(printf '%q' "$TASK_BASE.proposal")
    echo; git -C $(printf '%q' "$DIR")/{1} branch --show-current
    echo; git -C $(printf '%q' "$DIR")/{1} log --oneline -10 --color=always"
  printf '%s\n' "$list" | fzf --multi --no-sort \
      --prompt="task $TASK_ID > " \
      --header="$header" \
      --bind "load:${bind}first" \
      --preview "$preview" --preview-window=right:60%:wrap \
    | awk '{ print $1 }' > "$TASK_BASE.selected.new" || true
}

# Lo que corre la ventana task-<id> (p <proyecto> --_task-run -t <proveedor>=<id>)
task_run() {
  local n reason
  task_agent_check
  task_fetch
  task_analyze
  task_proposal
  n="$(grep -c '' "$TASK_BASE.proposal" || true)"
  if [ "${n:-0}" -eq 0 ]; then
    reason="$(sed -n 's/^SIN_REPOS:[[:space:]]*//p' "$TASK_BASE.md" | head -1)"
    notify "task $TASK_ID: no pude determinar los repos${reason:+: $reason}"
    printf '\nprojects: el análisis no propone repos%s\nprojects: revisa %s\n' "${reason:+ ($reason)}" "$TASK_BASE.md"
    return 0
  fi
  notify "task $TASK_ID: análisis listo ($n repos propuestos): confírmalos en la ventana task-$TASK_ID"
  task_confirm
  # ESC o nada marcado: no se abre nada y se conserva la elección anterior
  if [ ! -s "$TASK_BASE.selected.new" ]; then
    rm -f "$TASK_BASE.selected.new"
    printf '\nprojects: no elegiste repos; el análisis queda en %s\n' "$TASK_BASE.md"
    return 0
  fi
  mv "$TASK_BASE.selected.new" "$TASK_BASE.selected"
  task_open
}

# ── Task 5. Abrir los repos elegidos y pasarle el análisis al agente ──
task_open() {
  local chosen=() r win cmd w a c
  while IFS= read -r r; do [ -n "$r" ] && chosen+=("$r"); done < "$TASK_BASE.selected"
  open_stack ${chosen[@]+"${chosen[@]}"}
  open_repo_sessions ${chosen[@]+"${chosen[@]}"}

  # El archivo del análisis lleva los repos confirmados (se reemplaza al repetir)
  awk '/^## Repos confirmados$/ { exit } { print }' "$TASK_BASE.md" > "$TASK_BASE.md.tmp"
  {
    printf '## Repos confirmados\n\n'
    for r in ${chosen[@]+"${chosen[@]}"}; do
      printf -- '- %s (%s, sesión tmux %s)\n' "$r" "$DIR/$r" "$SESSION-$(session_name "$r")"
    done
  } >> "$TASK_BASE.md.tmp"
  mv "$TASK_BASE.md.tmp" "$TASK_BASE.md"

  # Como ,ca en nvim: la ruta en el input del agente, sin Enter, para que
  # completes tú la instrucción. No se manda si en la ventana solo hay una shell.
  win="" cmd=""
  while IFS='|' read -r w a c; do
    [ -n "$a" ] && { win="$w"; cmd="$c"; break; }
  done < <(tmux list-windows -t "=$SESSION" -F '#{window_id}|#{@agent}|#{pane_current_command}')
  if [ -z "$win" ]; then
    printf 'projects: la sesión %s no tiene ventana de agente; el análisis está en %s\n' "$SESSION" "$TASK_BASE.md"
  else
    case "$cmd" in
      zsh|bash|sh|fish) printf 'projects: en la ventana del agente solo hay una shell (%s); no le mando la ruta\n' "$cmd" ;;
      *) tmux send-keys -t "$win" -l "$TASK_BASE.md " ;;
    esac
  fi

  printf '\nprojects: task %s lista: %s\n' "$TASK_ID" "${chosen[*]}"
  printf 'projects: análisis en %s\n' "$TASK_BASE.md"
  notify "task $TASK_ID lista"
}

if [ "$TASK_RUN" = 1 ]; then
  task_run
  exit 0
fi
# Fallar antes de abrir nada si el análisis no va a poder correr
[ -z "$TASK" ] || task_agent_check

# Elegir agente: solo si la sesión todavía no existe (si existe, ya tiene el suyo)
if [ -n "$AGENT_ARG" ]; then
  AGENT="$AGENT_ARG"
  agent_allowed "$AGENT" \
    || die "$project solo permite $(allowed_list) (AGENTS_ALLOWED en $DIR/.project), no '-a $AGENT'"
  case "$AGENT" in none|ninguno) ;; *) command -v "$AGENT" >/dev/null || die "no encuentro $AGENT" ;; esac
elif tmux has-session -t "=$SESSION" 2>/dev/null; then
  # La sesión ya tiene su agente: solo avisar si quedó uno que ya no está permitido
  while IFS= read -r a; do
    [ -n "$a" ] && ! agent_allowed "$a" \
      && printf 'projects: aviso: la sesión %s tiene abierto %s, que no está en AGENTS_ALLOWED (%s)\n' \
           "$SESSION" "$a" "$(allowed_list)" >&2
  done < <(tmux list-windows -t "=$SESSION" -F '#{@agent}')
else
  installed=()
  for a in "${AGENTS[@]}"; do
    command -v "$a" >/dev/null && agent_allowed "$a" && installed+=("$a")
  done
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
while IFS= read -r r; do repos+=("$r"); done < <(list_repos)

selected=()
# En modo task los repos los propone el análisis (fase 4), no se eligen aquí
if [ -z "$TASK" ] && [ ${#repos[@]} -gt 0 ]; then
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

# ── 4b y 5. Ventana "stack" y una sesión por repo elegido ──
open_stack ${selected[@]+"${selected[@]}"}
open_repo_sessions ${selected[@]+"${selected[@]}"}

# ── 5b. Modo task: ventana task-<id> que analiza en segundo plano ──
if [ -n "$TASK" ]; then
  twin="task-$TASK_ID"
  if grep -qx "$twin" < <(tmux list-windows -t "=$SESSION" -F '#W'); then
    printf 'projects: ya hay una ventana %s en %s; la dejo como está\n' "$twin" "$SESSION" >&2
  else
    cmd="$(printf '%q ' "$SELF" "$project" --_task-run -t "$TASK")"
    [ "$REFRESH" = 0 ] || cmd="$cmd--refresh "
    # Al terminar queda una shell en la ventana, con el análisis a la vista
    tmux new-window -d -t "=$SESSION:" -n "$twin" -c "$DIR" "$cmd; exec \$SHELL"
  fi
fi

# ── 6. Entrar ─────────────────────────────────────────────────
if [ -n "${TMUX:-}" ]; then
  tmux switch-client -t "=$SESSION"
else
  exec tmux attach-session -t "=$SESSION"
fi

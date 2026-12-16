# 🌙 dot-files-2027

Mi entorno de desarrollo en macOS, todo con la paleta **Rosé Pine**:
iTerm2 + zsh + starship + tmux + Neovim, Docker con Colima, y agentes de IA
(Claude Code, Copilot CLI, opencode).

> Antes este repo se llamaba `minimal-vim`. La config de Neovim sigue aquí, en [`nvim/`](nvim/README.md).

---

## 📑 Contenido

| Carpeta | Qué es | Se instala en |
|---|---|---|
| [`nvim/`](nvim/README.md) | Neovim minimalista (`vim.pack` + `mini.nvim`), LSP, DAP, vista de cambios git | `~/.config/nvim` |
| `tmux/` | tmux: prefix `Ctrl+b`, barra arriba con carpeta · rama · hora | `~/.config/tmux` |
| `zsh/` | `.zshrc`: alias, autosuggestions, syntax highlighting, `z` + tmux | `~/.zshrc` |
| `starship/` | Prompt estilo píldoras | `~/.config/starship.toml` |
| `projects/` | Comando `p`: abre un proyecto y sus repos en tmux | `~/.local/bin/projects` |
| `opencode/` | opencode con context-mode y el MCP de codegraph | `~/.config/opencode/` |
| `agents/AGENTS.md` | Reglas para cualquier agente (Docker sin bloquearse, commit/PR solo con tu aprobación, proponer grill-me en las decisiones). Claude lo importa desde `claude/CLAUDE.md`, opencode con `instructions` y Copilot lo lee directo | `~/.config/agents/`, `~/.copilot/copilot-instructions.md` |
| `agents/skills/` | Skills para los tres agentes: `grill-me` (te interroga sobre un plan), `grill-with-docs` (igual, pero escribe `GLOSSARY.md` y ADRs), de [mattpocock/skills](https://github.com/mattpocock/skills) (MIT). `/grill-me` en Claude y Copilot, `@grill-me` en opencode | `~/.claude/skills/`, `~/.agents/skills/` |
| `claude/CLAUDE.md` | Instrucciones de Claude Code: importa `agents/AGENTS.md` | `~/.claude/CLAUDE.md` |
| `docker/` | Docker CLI apuntando a Colima | `~/.docker/config.json` (copia) |
| `iterm2/` | Tema Rosé Pine + perfil con Nerd Font | Perfil dinámico de iTerm2 |
| `node/` | `.nvmrc` con la versión de Node del equipo (nvm) | `nvm alias default` |
| `Brewfile` | Todos los paquetes de Homebrew | — |
| `install.sh` | Instala y enlaza todo | — |

Los archivos se **enlazan** (symlink) a este repo: lo que edites en `~/.config/...`
queda directamente aquí, listo para commit.

---

## 🚀 Instalación en una Mac nueva

```bash
# 1. Herramientas de línea de comandos de Apple (git, compilador)
xcode-select --install

# 2. Clonar el repo
git clone https://github.com/HenCor2019/dot-files-2027.git ~/dot-files-2027
cd ~/dot-files-2027

# 3. Instalar todo (Homebrew, paquetes, enlaces, plugins, Colima, Neovim)
./install.sh
```

El script se puede correr cuantas veces quieras. Si ya tienes un archivo
(p. ej. `~/.zshrc`), lo mueve a `~/.dotfiles-backup/<fecha>/` antes de enlazar.
Para solo rehacer los enlaces sin instalar nada: `./install.sh --links`.

**Node (nvm):** el script te muestra las LTS más recientes y pregunta qué versión
instalar (Enter = la guardada en `node/.nvmrc`). Para actualizar más adelante:
`./install.sh --node`, y luego commitea el `node/.nvmrc` nuevo.

### Pasos manuales después del script

1. **iTerm2 → tema y fuente**
   `Settings → Profiles`, selecciona **Rosé Pine** y pulsa *Other Actions… → Set as Default*.
   Ese perfil ya trae los colores y la fuente `MesloLGL Nerd Font Mono 14`
   (sin ella los íconos salen como `?`).
   *Alternativa manual:* doble clic en `iterm2/rose-pine.itermcolors` y en
   `Profiles → Text → Font` elige **MesloLGL Nerd Font Mono**.
2. **Abre una terminal nueva** (o `source ~/.zshrc`).
3. **tmux:** abre `tmux` y si faltan plugins pulsa `Ctrl+b` `I`.
4. **Logins:**
   ```bash
   gh auth login        # GitHub
   copilot              # Copilot CLI (/login la primera vez)
   claude               # Claude Code
   ```
   Claude Code se instala aparte: `curl -fsSL https://claude.ai/install.sh | bash`.
5. **Neovim:** ábrelo una vez y espera a que Mason termine (LSP, formateadores).
   Copilot en Neovim: `:Copilot auth`.

---

## ⌨️ Chuleta

### Alias de zsh

| Alias | Hace |
|---|---|
| `e` | `nvim` (dentro de un repo con cambios abre la vista de cambios) |
| `npm` | `pnpm` |
| `p` | `projects` |
| `ls` / `ll` / `la` / `tree` | `eza` con íconos y estado git |
| `cat` | `bat` |

### `z` — saltar a carpetas (zoxide) en su propia sesión de tmux

zoxide recuerda las carpetas que visitas; escribes un pedazo del nombre y salta a la más usada.

| Comando | Hace |
|---|---|
| `z orders` | Salta a la carpeta que coincida y la abre en **su sesión de tmux** (si ya existe, solo cambia a ella) |
| `zi` | Igual, pero eliges la carpeta con fzf |
| `z` / `z -` | Se comportan como siempre (home / carpeta anterior) |

### `p` — proyectos

Organiza tu trabajo así:

```
~/projects/
├── acme/             ← proyecto (cliente, empresa…)
│   ├── .project      ← opcional: AGENT=opencode, DOCKER=1
│   ├── orders-api/   ← repos git
│   └── users-api/
└── personal/
```

| Comando | Hace |
|---|---|
| `p` | Elige un proyecto con fzf y luego sus repos (`TAB` marca varios, `ESC` ninguno) |
| `p acme` | Va directo al proyecto `acme` |

Abre:
- Sesión **`<proyecto>`**: ventana `main` (terminal) + ventana con el agente.
  Al crearla te pregunta cuál abrir entre los que tengas instalados (`claude`,
  `copilot`, `opencode` o `none`); el de `AGENT=` en `.project` (o `claude`)
  sale primero. Para no preguntar: `p <proyecto> -a opencode`.
- Ventana **`stack`** con `lazydocker`, si algún repo elegido tiene
  `docker-compose.yml`/`compose.yaml` (o siempre con `DOCKER=1` en `.project`;
  nunca con `DOCKER=0`). Ahí ves lo que levanta el agente.
- Una sesión **`<proyecto>-<repo>`** por cada repo elegido.

Para limitar qué agentes ven el código de un proyecto (cada uno usa una cuenta
distinta), agrega `AGENTS_ALLOWED=copilot` (o `copilot,opencode`) a su `.project`:
fzf solo ofrece esos y `-a` con otro falla. Sin la línea, se permiten todos.

**Modo task**: `p <proyecto> -t azure=1234` abre la sesión
del proyecto y una ventana **`task-1234`** que, en segundo plano:

1. trae la task de Azure DevOps con `az` y la guarda como markdown corto en
   `~/.cache/projects/tasks/azure-1234.task.md` (descripción, criterios, repro
   steps, parent/relacionados y los últimos comentarios);
2. la analiza con `TASK_AGENT` **en solo lectura** (`copilot` sin permiso de
   escritura, o `claude -p` solo con Read/Grep/Glob; el prompt va por stdin) y
   deja en `azure-1234.md` la task, una sección corta de "Dudas y riesgos" y una
   línea `REPO: <repo> | alta|media|baja | <por qué> | <ruta de evidencia>` por
   repo a tocar (o `SIN_REPOS: <por qué>`). Ese archivo es el que lee después el
   agente que programa;
3. te muestra un fzf con los repos propuestos arriba (los de confianza alta ya
   marcados) y el resto debajo. En el preview: confianza, por qué, evidencia
   (`⚠ evidencia no encontrada` si la ruta no existe) y el `git log`. Si no
   propone ningún repo, solo te avisa;
4. abre una sesión por repo elegido (y `stack` si alguno tiene compose), agrega
   al análisis la sección "Repos confirmados" y escribe la ruta del archivo en
   el input del agente, **sin Enter** (como `,ca`), para que completes tú la
   instrucción. Al final, `task 1234 lista` en la barra de tmux.

Si ya está en caché lo reutiliza; `--refresh` vuelve a traer y analizar. Para
retomar una task (p. ej. después de apagar la compu) corre lo mismo otra vez: no
vuelve a llamar al agente que analiza y el fzf marca los repos que elegiste la
última vez. El agente que programa arranca una conversación nueva; para seguir la
anterior, en su ventana: `opencode --continue` (o `claude --continue`). Si algo
falla, te avisa en la barra de tmux. Una task a la vez. Necesita en `.project`:

```
AZURE_ORG=mi-org                    # o https://dev.azure.com/mi-org
AZURE_CONFIG_DIR=~/.azure-mi-org    # opcional: login de az aparte para esa organización
TASK_AGENT=copilot                  # quién analiza: copilot o claude (por defecto, AGENT)
COPILOT_LOGIN=mi-usuario            # opcional: falla si Copilot tiene otra cuenta logueada
```

`TASK_AGENT` tiene que estar en `AGENTS_ALLOWED`. opencode no se acepta para
analizar: su agente `plan` no escribe porque el modelo obedece, no porque se lo
impidan.

Una vez: `az extension add --name azure-devops` y `az login` (con el mismo
`AZURE_CONFIG_DIR=... ` delante si lo usas).

Salta entre ellas con `Ctrl+b` `s`. Variables opcionales: `PROJECTS_ROOT`
(por defecto `~/projects`) y `PROJECTS_AGENT` (por defecto `claude`).

### tmux (prefix `Ctrl+b`)

| Tecla | Hace |
|---|---|
| `prefix` `\|` / `-` | Split vertical / horizontal |
| `prefix` `c` | Ventana nueva |
| `prefix` `h` `j` `k` `l` | Moverse entre panes |
| `prefix` `H` `J` `K` `L` | Redimensionar |
| `Ctrl+h/j/k/l` | Moverse entre panes **y** splits de Neovim (smart-splits) |
| `prefix` `s` | Lista de sesiones |
| `prefix` `r` | Recargar config |
| `prefix` `I` | Instalar plugins (TPM) |
| `v` / `y` en copy mode | Seleccionar / copiar al portapapeles |

### Neovim (líder `,`)

Detalle completo en [`nvim/README.md`](nvim/README.md). Lo más nuevo:

| Tecla | Hace |
|---|---|
| `e` en un repo con cambios | Vista de cambios: lista (20%) + diff (80%) |
| `,gc` / `:Changes` | Reabrir la vista de cambios |
| En la lista: `j`/`k` · `Enter` · `a` · `A` · `r` · `q` | Previsualizar · abrir · stage/unstage · stage todo · refrescar · cerrar |
| `,ca` | Popup con la ventana del agente del proyecto (misma conversación) y la ruta del archivo ya escrita; en visual, con las líneas (`ruta:L10-20`). Cierra con `prefix` `d` |
| `,bb` | Explorador solo en la carpeta del archivo actual; dentro, `a` pide un nombre y crea el archivo (o `carpeta/`) |

### Docker (Colima)

[Colima](https://github.com/abiosoft/colima) es el motor (la máquina virtual que corre
los contenedores, en lugar de Docker Desktop). `lazydocker` es solo una interfaz para verlos.

```bash
colima status                # ¿está corriendo?
brew services start colima   # arrancar (y al iniciar sesión)
docker compose up -d         # levantar un repo
lazydocker                   # interfaz en terminal
```

lazydocker en 30 segundos: `←`/`→` (o `[` `]`) cambia de panel (proyecto,
contenedores, imágenes…), `↑`/`↓` elige, y a la derecha ves **logs**, stats y
config. Sobre un contenedor: `r` reiniciar, `s` parar, `E` abrir shell, `d`
borrar, `x` menú de acciones, `?` ayuda, `q` salir.

Los agentes (`claude/CLAUDE.md`, `opencode/AGENTS.md`) levantan con
`docker compose up -d` y leen logs con `--tail`, nunca `-f`, para no quedarse
bloqueados. Tú los ves en la ventana `stack`.

---

## 🔄 Mantenerlo al día

```bash
cd ~/dot-files-2027
brew bundle dump --force --file=Brewfile   # si instalaste algo nuevo con brew (revisa el diff)
git add -A && git commit -m "..." && git push
```

# CLAUDE.md — Guía para agentes de IA

Repo de dotfiles para macOS. Para dejar una Mac nueva lista:

1. Si el repo no está clonado: `git clone https://github.com/HenCor2019/dot-files-2027.git ~/dot-files-2027`.
2. Ejecuta `~/dot-files-2027/install.sh` (idempotente; respalda lo existente en `~/.dotfiles-backup/`).
3. Verifica: `nvim --version`, `tmux -V`, `docker ps` (Colima), `projects --help`, `opencode --version`.
4. Indica al usuario los pasos manuales del [README](README.md#pasos-manuales-después-del-script)
   (perfil de iTerm2 por defecto y logins). No hagas logins por él.

Reglas:
- Los archivos de `~/.config/...` son **symlinks** a este repo: edita aquí, no copies.
- `docker/config.json` se copia, no se enlaza (Docker guarda credenciales ahí). Nunca lo subas con `auths` llenos.
- No subas nada de `~/.config/github-copilot` ni tokens.
- Detalles de Neovim: [`nvim/CLAUDE.md`](nvim/CLAUDE.md).

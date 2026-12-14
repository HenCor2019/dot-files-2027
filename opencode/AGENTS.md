<!-- CODEGRAPH_START -->
## CodeGraph

In repositories indexed by CodeGraph (a `.codegraph/` directory exists at the repo root), reach for it BEFORE grep/find or reading files when you need to understand or locate code:

- **MCP tool** (when available): `codegraph_codegraph_explore` answers most code questions in one call — the relevant symbols' verbatim source plus the call paths between them, including dynamic-dispatch hops grep can't follow. Name a file or symbol in the query to read its current line-numbered source. If it's listed but deferred, load it by name via tool search.
- **Shell** (always works): `codegraph explore "<symbol names or question>"` prints the same output.

If there is no `.codegraph/` directory, skip CodeGraph entirely — indexing is the user's decision.

OpenCode puts the MCP server's key in front of each tool's name, so it lists this tool as `codegraph_codegraph_explore` where other agents list `codegraph_explore`; if the server is registered under another key, that key replaces the first `codegraph_`.
<!-- CODEGRAPH_END -->

## Docker / servicios

Cuando tengas que levantar o revisar servicios de un repo con `docker-compose.yml` o `compose.yaml`:

- Levanta siempre en segundo plano con `docker compose up -d [--build] [servicio]`. Nunca uses `docker compose up` sin `-d`: se queda bloqueado esperando.
- Para leer logs usa `docker compose logs --tail=200 [servicio]`. Nunca uses `-f`, que tampoco termina.
- Para el estado usa `docker compose ps`. Para reiniciar, `docker compose restart <servicio>`. Para ejecutar algo dentro, `docker compose exec -T <servicio> <cmd>`.
- Ejecuta los comandos desde la carpeta del repo, sin cambiar el nombre del proyecto (`-p`). Así el usuario los ve agrupados en lazydocker (ventana `stack` de tmux).
- Pregunta antes de `docker compose down -v`, `docker system prune` o de borrar volúmenes o imágenes: se pierden datos.

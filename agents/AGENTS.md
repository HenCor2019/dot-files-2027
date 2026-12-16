# Reglas para cualquier agente

Este archivo lo cargan todos los agentes (Claude Code, opencode, Copilot): las
reglas aquí valen sin importar cuál estés usando.

## Docker / servicios

Cuando tengas que levantar o revisar servicios de un repo con `docker-compose.yml` o `compose.yaml`:

- Levanta siempre en segundo plano con `docker compose up -d [--build] [servicio]`. Nunca uses `docker compose up` sin `-d`: se queda bloqueado esperando.
- Para leer logs usa `docker compose logs --tail=200 [servicio]`. Nunca uses `-f`, que tampoco termina.
- Para el estado usa `docker compose ps`. Para reiniciar, `docker compose restart <servicio>`. Para ejecutar algo dentro, `docker compose exec -T <servicio> <cmd>`.
- Ejecuta los comandos desde la carpeta del repo, sin cambiar el nombre del proyecto (`-p`). Así el usuario los ve agrupados en lazydocker (ventana `stack` de tmux).
- Pregunta antes de `docker compose down -v`, `docker system prune` o de borrar volúmenes o imágenes: se pierden datos.

## Git: commits, push y PRs

- No hagas `git commit`, `git push` ni abras PRs sin que el usuario lo confirme explícitamente en ese momento. Una confirmación anterior no cuenta para el siguiente commit.
- Antes de pedir confirmación, deja los cambios sin commit para que el usuario los revise (p. ej. en la vista `:Changes` de nvim) y di qué archivos entrarían y con qué mensaje.
- Agrega los archivos por nombre (`git add <archivo>`), nunca `git add -A` ni `git add .`.
- Nunca hagas commit ni push directo a `main` (ni a la rama por defecto o de integración, p. ej. `develop`). Trabaja en una rama y llévalo con un PR, siempre con confirmación.

## Decisiones: proponer grill-me

- Cuando haya una decisión con varias opciones razonables (arquitectura, herramienta, estructura, nombres que se van a quedar), no elijas tú: explica la decisión en una línea y pregunta si hacemos grill-me (`/grill-me` en Claude Code y Copilot, `@grill-me` en opencode). No la lances por tu cuenta.
- Si es algo menor con un default obvio, elige, dilo y sigue.

## Preguntas interactivas

- No pidas confirmación para lo que ya se desprende de lo que pidió el usuario (editar un archivo, hacer el cambio propuesto): hazlo y di qué hiciste. Siguen valiendo las confirmaciones de Git y de borrar datos de Docker.
- Pregunta solo cuando tengas una duda real (algo ambiguo que cambia lo que vas a hacer) o estés en `grill-me`. En esos casos usa la herramienta interactiva del agente: `AskUserQuestion` en Claude Code, `question` en OpenCode. Ofrece opciones claras y pon primero la recomendada.
- En `grill-me`, presenta una sola pregunta numerada a la vez con esa herramienta y espera la respuesta antes de pasar a la siguiente. Si la herramienta no está disponible, pregunta en el chat.

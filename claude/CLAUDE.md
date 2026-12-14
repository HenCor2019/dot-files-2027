## Docker / servicios

Cuando tengas que levantar o revisar servicios de un repo con `docker-compose.yml` o `compose.yaml`:

- Levanta siempre en segundo plano con `docker compose up -d [--build] [servicio]`. Nunca uses `docker compose up` sin `-d`: se queda bloqueado esperando.
- Para leer logs usa `docker compose logs --tail=200 [servicio]`. Nunca uses `-f`, que tampoco termina.
- Para el estado usa `docker compose ps`. Para reiniciar, `docker compose restart <servicio>`. Para ejecutar algo dentro, `docker compose exec -T <servicio> <cmd>`.
- Ejecuta los comandos desde la carpeta del repo, sin cambiar el nombre del proyecto (`-p`). Así el usuario los ve agrupados en lazydocker (ventana `stack` de tmux).
- Pregunta antes de `docker compose down -v`, `docker system prune` o de borrar volúmenes o imágenes: se pierden datos.

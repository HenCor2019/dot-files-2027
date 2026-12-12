#!/bin/sh
# Imprime la rama git de la carpeta dada (con estilo para la barra de tmux)
b=$(git -C "$1" branch --show-current 2>/dev/null)
[ -n "$b" ] && printf ' #[fg=#191724,bg=#ebbcba,bold]  %s #[fg=#ebbcba,bg=default,nobold]' "$b"
exit 0

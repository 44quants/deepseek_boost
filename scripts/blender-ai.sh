#!/usr/bin/env bash
# blender-ai [file.blend]: Blender that an AI agent can control through the official Blender Lab MCP add-on (docs/blender.md).
#
# The agent sends Python code, and that code can do anything Blender can. So this Blender runs in a sandbox: it can read your
# files, but it can write only to the project folder, Blender's own settings and caches. ~/.ssh and ~/Documents are hidden.
# It guards against accidents, not against a determined attacker: the network stays on.
#
# Options, set before the command: PROJECT=~/blender-ai (the folder it may write to), MCP_PORT=9876
# NO_SANDBOX=1 starts it without the sandbox.
set -euo pipefail
case "${1:-}" in -h|--help|help) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
PROJECT=$(readlink -f "${PROJECT:-$HOME/blender-ai}"); MCP_PORT=${MCP_PORT:-9876}; RUN=${XDG_RUNTIME_DIR:?}
if [ -n "${1:-}" ]; then
  FILE=$(readlink -f "$1"); [ -f "$FILE" ] || { echo "No such file: $1"; exit 1; }
  case $FILE in "$PROJECT"/*) ;; *) echo "Note: $FILE is outside $PROJECT, so you can open it but must save it under $PROJECT." ;; esac
  set -- "$FILE" "${@:2}"
fi
mkdir -p "$PROJECT/tmp" ~/.config/blender ~/.cache/{blender,nvidia,cycles}
if ss -ltn | grep -q "127.0.0.1:$MCP_PORT "; then echo "Port $MCP_PORT is in use: an AI-controlled Blender is already open."; exit 1; fi
START="import bpy
def go():
    r = bpy.ops.blmcp.server_start()
    print('blender-ai: listening on port $MCP_PORT', r)
p = [a.preferences for a in bpy.context.preferences.addons if a.module.endswith('.mcp')][0]
p.port = $MCP_PORT
bpy.context.preferences.use_preferences_save = False
bpy.context.preferences.view.show_splash = False
bpy.app.timers.register(go, first_interval=1.0)"
BLENDER=(blender --online-mode "$@" --python-expr "$START")
cd "$PROJECT"; export TMPDIR=$PROJECT/tmp
[ -z "${NO_SANDBOX:-}" ] || exec "${BLENDER[@]}"
BOX=(--ro-bind / / --dev-bind /dev /dev --proc /proc --tmpfs /tmp --tmpfs "$RUN" --unshare-pid --die-with-parent)
for f in "$RUN/${WAYLAND_DISPLAY:-wayland-1}" "$RUN"/pipewire-0 "$RUN"/pulse; do [ ! -e "$f" ] || BOX+=(--bind "$f" "$f"); done
[ ! -d /tmp/.X11-unix ] || BOX+=(--ro-bind /tmp/.X11-unix /tmp/.X11-unix)
for f in ~/.ssh ~/.gnupg ~/Documents; do [ ! -d "$f" ] || BOX+=(--tmpfs "$(readlink -f "$f")"); done
for f in "$PROJECT" ~/.config/blender ~/.cache/{blender,nvidia,cycles}; do BOX+=(--bind "$f" "$f"); done
exec bwrap "${BOX[@]}" --chdir "$PROJECT" "${BLENDER[@]}"

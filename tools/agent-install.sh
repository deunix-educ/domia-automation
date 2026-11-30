#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# Installs the local assistant on the inference machine: Qwen3-8B model + systemd (user) service for llama-server.
# Usage: tools/agent-install.sh --llama-dir <llama-server folder> [--models-dir D] [--model-file F.gguf] [--model-url URL]
#                              [--port 8081] [--host 0.0.0.0] [--dry-run]
# Another model: --model-file F.gguf (already in the models folder, or downloaded from --model-url).
# Nothing is run as root; the service is created in ~/.config/systemd/user.
set -euo pipefail

DEFAULT_MODEL_FILE="Qwen3-8B-Q4_K_M.gguf"
DEFAULT_MODEL_URL="https://huggingface.co/Qwen/Qwen3-8B-GGUF/resolve/main/${DEFAULT_MODEL_FILE}"
MODEL_FILE="$DEFAULT_MODEL_FILE"
MODEL_URL=""
MODELS_DIR="$HOME/IA/models"
PORT=8081
HOST=127.0.0.1
LLAMA_DIR=""
DRY=0

while [ $# -gt 0 ]; do
  case "$1" in
    --llama-dir) LLAMA_DIR="$2"; shift 2 ;;
    --models-dir) MODELS_DIR="$2"; shift 2 ;;
    --model-file) MODEL_FILE="$2"; shift 2 ;;
    --model-url) MODEL_URL="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --host) HOST="$2"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    *) echo "option inconnue : $1" >&2; exit 2 ;;
  esac
done

[ -n "$LLAMA_DIR" ] || { echo "--llama-dir <dossier de llama-server> requis (binaire llama.cpp avec CUDA)" >&2; exit 2; }
[ -x "$LLAMA_DIR/llama-server" ] || { echo "$LLAMA_DIR/llama-server introuvable ou non executable" >&2; exit 1; }

case "$MODEL_FILE" in
  */*|.*|"") echo "--model-file: a file name, without a folder (it lives in --models-dir)" >&2; exit 2 ;;
  *.gguf) ;;
  *) echo "--model-file: the name must end in .gguf" >&2; exit 2 ;;
esac
case "$MODEL_URL" in
  ""|https://*) ;;
  *) echo "--model-url: https only" >&2; exit 2 ;;
esac
# The default model has a known address; another model needs its own, or must already be on the disk.
if [ -z "$MODEL_URL" ] && [ "$MODEL_FILE" = "$DEFAULT_MODEL_FILE" ]; then MODEL_URL="$DEFAULT_MODEL_URL"; fi

run() { if [ "$DRY" = 1 ]; then echo "[essai] $*"; else "$@"; fi; }

# 1. Model (5 GB), resumed if the download was interrupted.
run mkdir -p "$MODELS_DIR"
if [ -f "$MODELS_DIR/$MODEL_FILE" ]; then
  echo "modele deja present : $MODELS_DIR/$MODEL_FILE"
elif [ -z "$MODEL_URL" ]; then
  echo "$MODELS_DIR/$MODEL_FILE not found: put the file there or pass --model-url <https address of the .gguf>" >&2
  exit 1
else
  run curl -fL -C - -o "$MODELS_DIR/$MODEL_FILE" "$MODEL_URL"
fi

# 2. User systemd service: 16k context, tool calls (--jinja), one request at a time.
UNIT_DIR="$HOME/.config/systemd/user"
UNIT="$UNIT_DIR/dominet-llm.service"
CONTENT="[Unit]
Description=DomiNet assistant local (llama-server, ${MODEL_FILE%.gguf})
After=network.target

[Service]
Environment=LD_LIBRARY_PATH=$LLAMA_DIR
ExecStart=$LLAMA_DIR/llama-server -m $MODELS_DIR/$MODEL_FILE --host $HOST --port $PORT -c 16384 --jinja -np 1
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
"
if [ "$DRY" = 1 ]; then
  echo "[essai] ecrirait $UNIT :"; echo "$CONTENT"
  echo "[essai] systemctl --user daemon-reload && systemctl --user enable --now dominet-llm.service"
  exit 0
fi
mkdir -p "$UNIT_DIR"
printf '%s' "$CONTENT" > "$UNIT"
systemctl --user daemon-reload
systemctl --user enable --now dominet-llm.service
echo "service demarre ; pour qu'il survive a la deconnexion : sudo loginctl enable-linger $USER"
echo "dans DomiNet (Reglages > Assistant) : AGENT_LLM_URL=http://<cette machine>:$PORT  AGENT_MODEL=${MODEL_FILE%.gguf}"

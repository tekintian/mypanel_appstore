#!/bin/sh
# /usr/local/bin/start.sh
exec /usr/local/bin/llama-server \
  --model "${MODEL_PATH:-/models/model.gguf}" \
  --ctx-size "${CTX_SIZE:-4096}" \
  --n-gpu-layers "${N_GPU_LAYERS:-0}" \
  --threads "${THREADS:-4}" \
  --host "${HOST:-0.0.0.0}" \
  --port "${PORT:-8080}" \
  ${CHAT_TEMPLATE:+--chat-template "$CHAT_TEMPLATE"} \
  ${API_KEY:+--api-key "$API_KEY"} \
  ${EXTRA_ARGS}
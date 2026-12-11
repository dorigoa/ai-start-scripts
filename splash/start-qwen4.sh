#!/bin/bash

brew update incoai/tap/splash

splash serve \
  --model unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_XL \
  --port 8000 --host 192.168.1.101 \
  --no-webui \
  --max-context 65k \
  --ple-memory off \
  --kv-format int8 \
  --served-model-name qwen4 \
  --reasoning-effort low \
  --thinking-token-budget 8192 \
  --activations auto

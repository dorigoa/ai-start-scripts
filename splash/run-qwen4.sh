#!/bin/bash

# Resolve the primary IPv4 of the interface that owns the default route
# (the one associated with the gateway). Falls back to the first
# non-loopback IPv4, then to the hardcoded default.
resolve_default_host() {
  local iface ip

  iface=$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')
  if [ -n "$iface" ]; then
    ip=$(ipconfig getifaddr "$iface" 2>/dev/null)
    if [ -n "$ip" ]; then
      echo "$ip"
      return
    fi
  fi

  # Fallback: first non-loopback IPv4 found
  ip=$(ifconfig 2>/dev/null | awk '/inet / && $2 != "127.0.0.1" {print $2; exit}')
  if [ -n "$ip" ]; then
    echo "$ip"
    return
  fi

  echo "192.168.1.101"
}

# Default values
MAX_CONTEXT="128k"
MAX_MEMORY="20G"
PORT="8000"
HOST="$(resolve_default_host)"
REASONING_EFFORT="low"

#INSTALLED_MEMORY=$(system_profiler -detailLevel mini -json SPHardwareDataType|jq -r '.SPHardwareDataType[0].physical_memory | split(" ")[0]')
#MAX_MEMORY=$(( INSTALLED_MEMORY * 3 / 4 ))

MAX_MEMORY=$(system_profiler -detailLevel mini -json SPHardwareDataType | jq -r '.SPHardwareDataType[0].physical_memory | split(" ")[0] | tonumber | [ (. * 0.75 | floor), (. - 10) ] | min | if . < 0 then 0 else . end')

# Parse command line arguments
while [[ $# -gt 0 ]]; do
  case $1 in
    --context)
      MAX_CONTEXT="$2"
      shift 2
      ;;
    --memory)
      MAX_MEMORY="$2"
      shift 2
      ;;
    --port)
      PORT="$2"
      shift 2
      ;;
    --host)
      HOST="$2"
      shift 2
      ;;
    --reasoning-effort)
      REASONING_EFFORT="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1"
      echo "Usage: $0 [--context SIZE] [--memory SIZE] [--port PORT] [--host HOST] [--reasoning-effort LEVEL]"
      echo "  --context SIZE           Context size (default: 128k)"
      echo "  --memory SIZE            Maximum memory to use in GB units (default: auto)"
      echo "  --port PORT              Port number (default: 8000)"
      echo "  --host HOST              Hostname/IP address (default: auto-detected primary IP)"
      echo "  --reasoning-effort LEVEL Reasoning effort: off, low, high, xhigh (default: low)"
      exit 1
      ;;
  esac
done

# Validate reasoning effort
if [[ ! "$REASONING_EFFORT" =~ ^(off|low|high|xhigh)$ ]]; then
  echo "Invalid reasoning effort: $REASONING_EFFORT"
  echo "Must be one of: off, low, high, xhigh"
  exit 1
fi

brew update incoai/tap/splash

splash serve \
  --model unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_XL \
  --port "$PORT" \
  --host "$HOST" \
  --allowed-host 0.0.0.0 \
  --no-webui \
  --max-context "$MAX_CONTEXT" \
  --max-memory "${MAX_MEMORY}G" \
  --kv-format int8 \
  --served-model-name "default" \
  --default-reasoning-effort "$REASONING_EFFORT" \
  --thinking-token-budget 16384 \
  --activations auto \
  --persistent-cache \
  --language-only

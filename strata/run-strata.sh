#!/bin/bash

set -euo pipefail

DATA_DIR="/nvme/Strata-data"
MODELS_DIR="$DATA_DIR/models"
INSTALL_DIR="$HOME/.local/share/strata/install"
STRATA_BIN="$HOME/.local/bin/strata"

usage() {
    cat <<'EOF'
Usage: run-strata.sh --model <model> [opzioni]

Qwen3.8-Flash-Next (via --model-path):
  iq4_xs-v31   unsloth-UD-IQ4_XS-v31   drafting auto
  q4_k_xl      unsloth-UD-Q4_K_XL      drafting mtp
  q5_k_xl      unsloth-UD-Q5_K_XL      drafting mtp   (no run config: alias not usable)
  q6_k_xl      unsloth-UD-Q6_K_XL      drafting mtp
  q8_k_xl      unsloth-UD-Q8_K_XL      drafting mtp   (symlink -> Q8_0)

Qwen4-35B-A3B (via --model/--family, catalogo):
  qwen4-q4     UD-Q4_K_XL              drafting mtp
  qwen4-q6     UD-Q6_K_XL              drafting mtp
  qwen4-q8     UD-Q8_K_XL              drafting mtp   (requires patch of the pin in qwen4_family.py)

Opzioni:
  --gpu <ids>       default 0,1
  --context <size>  default 256k
  --host <ip>       default 192.168.1.200
  --port <n>        default 8000
  --kv <formato>    default int8
  --no-mtp          disable MTP (drafting off)
  --drafting <m>    forces auto|mtp|dflash2|dfly|off
  --plan            show plan and nothing changes
  --dry-run         print the command without executing it
  -h, --help
EOF
    exit "${1:-0}"
}

MODEL=""
GPU="0,1"
CTX="256k"
HOST="192.168.1.200"
PORT="8000"
KV="int8"
MTP="on"
DRAFTING_OVERRIDE=""
PLAN=0
DRY_RUN=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --model)    MODEL="$2";              shift 2 ;;
        --gpu)      GPU="$2";                shift 2 ;;
        --context)  CTX="$2";                shift 2 ;;
        --host)     HOST="$2";               shift 2 ;;
        --port)     PORT="$2";               shift 2 ;;
        --kv)       KV="$2";                 shift 2 ;;
        --drafting) DRAFTING_OVERRIDE="$2";  shift 2 ;;
        --no-mtp)   MTP="off";               shift 1 ;;   # era un bug: mancava il ';'
        --plan)     PLAN=1;                  shift 1 ;;
        --dry-run)  DRY_RUN=1;               shift 1 ;;
        -h|--help)  usage ;;
        *) echo "Opzione sconosciuta: $1" >&2; usage 1 ;;
    esac
done

[[ -n "$MODEL" ]] || { echo "Errore: --model e' obbligatorio" >&2; usage 1; }

MODE=""; MODEL_PATH=""; BUILD=""; FAMILY=""; DRAFTING=""; CONFIG=""; CUSTOM_LABEL=""
EXTRA=()

case "$MODEL" in
    iq4_xs-v31)
        MODE=path; MODEL_PATH="$MODELS_DIR/unsloth-UD-IQ4_XS-v31"; DRAFTING=auto
        CONFIG="$INSTALL_DIR/strata-unsloth-ud-iq4_xs-v31.json"
        EXTRA+=(--set STRATA_PIPELINE_AUTO=0) ;;
    q4_k_xl)
        MODE=path; MODEL_PATH="$MODELS_DIR/unsloth-UD-Q4_K_XL"; DRAFTING=mtp
        CONFIG="$INSTALL_DIR/strata-unsloth-ud-q4_k_xl.json"
        EXTRA+=(--set STRATA_PIPELINE_AUTO=0) ;;
    q5_k_xl)
        MODE=path; MODEL_PATH="$MODELS_DIR/unsloth-UD-Q5_K_XL"; DRAFTING=mtp
        CONFIG=""   
        EXTRA+=(--set STRATA_PIPELINE_AUTO=0) ;;
    q6_k_xl)
        MODE=path; MODEL_PATH="$MODELS_DIR/unsloth-UD-Q6_K_XL"; DRAFTING=mtp
        CONFIG="$INSTALL_DIR/strata-unsloth-ud-q6_k_xl.json"
        EXTRA+=(--set STRATA_PIPELINE_AUTO=0) ;;
    q8_k_xl)
        MODE=path; MODEL_PATH="$MODELS_DIR/unsloth-UD-Q8_K_XL"; DRAFTING=mtp
        CONFIG="$INSTALL_DIR/strata-unsloth-q8_0.json"
        EXTRA+=(--set STRATA_PIPELINE_AUTO=0) ;;

    qwen4-q4)
        MODE=catalog; BUILD="UD-Q4_K_XL"; FAMILY="qwen4-35b-a3b"; DRAFTING=mtp
        CONFIG="$INSTALL_DIR/strata-qwen4-35b-a3b-ud-q4_k_xl.json" ;;
    qwen4-q6)
        MODE=catalog; BUILD="UD-Q6_K_XL"; FAMILY="qwen4-35b-a3b"; DRAFTING=mtp
        CONFIG="$INSTALL_DIR/strata-qwen4-35b-a3b-ud-q6_k_xl.json" ;;
    
    qwen4-q8)
        MODE=catalog; BUILD="UD-Q8_K_XL"; FAMILY="qwen4-35b-a3b"; DRAFTING=mtp
        CONFIG="$INSTALL_DIR/strata-qwen4-35b-a3b-ud-q8_k_xl.json" ;;

    *) echo "Error: unknown model '$MODEL'" >&2; usage 1 ;;
esac

[[ -n "$DRAFTING_OVERRIDE" ]] && DRAFTING="$DRAFTING_OVERRIDE"
[[ "$MTP" == "off" ]] && DRAFTING="off"

if [[ "$MODE" == "path" && ! -e "$MODEL_PATH" ]]; then
    echo "Error: model path is missing: $MODEL_PATH" >&2
    exit 1
fi

if [[ -n "$CONFIG" ]]; then
    if [[ -f "$CONFIG" ]]; then
        python3 -I - "$CONFIG" <<'PY'
import json, sys
p = sys.argv[1]
with open(p) as fh:
    d = json.load(fh)
if d.get("aliases") != ["qwen", "local"]:
    d["aliases"] = ["qwen", "local"]
    tmp = p + ".tmp"
    with open(tmp, "w") as fh:
        json.dump(d, fh, indent=1)
    import os
    os.replace(tmp, p)
    print(f"alias aggiornati in {p}", file=sys.stderr)
PY
    else
        echo "Note: run config not yet present ($CONFIG); alias from next run." >&2
    fi
else
    echo "Note: '$MODEL' doesn't have any installed run config; alias not usable." >&2
fi

ARGS=(launch)
if [[ "$MODE" == "path" ]]; then
    ARGS+=(--model-path "$MODEL_PATH")
    if [[ -n "$CUSTOM_LABEL" ]]; then
        ARGS+=(--custom-label "$CUSTOM_LABEL")
    fi
else
    ARGS+=(--model "$BUILD" --family "$FAMILY")
fi

ARGS+=(--data-dir "$DATA_DIR")

ARGS+=(
    --context "$CTX"
    --kv "$KV"
    --vision off
    --parallel 1
    --gpu "$GPU"
    --access lan
    --port "$PORT"
    --listen "$HOST"
    --no-tui
    --no-api-key
    --mtp "$MTP"
    --draft-vocab en
    --drafting "$DRAFTING"
    --backend intel
    --save-preset ${FAMILY}-${MODEL}-${CTX}
)
ARGS+=("${EXTRA[@]+"${EXTRA[@]}"}")
[[ "$PLAN" -eq 1 ]] && ARGS+=(--plan)

{
    printf '+ '
    printf '%q ' "$STRATA_BIN" "${ARGS[@]}"
    printf '\n'
} >&2

if [[ "$DRY_RUN" -eq 1 ]]; then
    exit 0
fi

exec "$STRATA_BIN" "${ARGS[@]}"

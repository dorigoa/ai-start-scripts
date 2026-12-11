#!/bin/bash
# Launcher Strata per Arc Pro B70 x2 (SYCL).
# Copre sia Qwen3.8-Flash-Next (famiglia "unsloth", via --model-path)
# sia Qwen4-35B-A3B (famiglia "qwen4-35b-a3b", via --model/--family).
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
  q5_k_xl      unsloth-UD-Q5_K_XL      drafting mtp   (nessun run config: alias non applicabili)
  q6_k_xl      unsloth-UD-Q6_K_XL      drafting mtp
  q8_k_xl      unsloth-UD-Q8_K_XL      drafting mtp   (symlink -> Q8_0)

Qwen4-35B-A3B (via --model/--family, catalogo):
  qwen4-q4     UD-Q4_K_XL              drafting mtp
  qwen4-q6     UD-Q6_K_XL              drafting mtp
  qwen4-q8     UD-Q8_K_XL              drafting mtp   (richiede patch del pin in qwen4_family.py)

Opzioni:
  --gpu <ids>       default 0,1
  --context <size>  default 256k
  --host <ip>       default 192.168.1.200
  --port <n>        default 8000
  --kv <formato>    default int8
  --no-mtp          disattiva MTP (drafting off)
  --drafting <m>    forza auto|mtp|dflash2|dfly|off
  --plan            mostra il piano e non cambia nulla
  --dry-run         stampa il comando senza eseguirlo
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

# MODE=path     -> --model-path <dir>
# MODE=catalog  -> --model <build> --family <famiglia> --data-dir <dir>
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
        CONFIG=""   # nessun run config installato per questa quantizzazione
        EXTRA+=(--set STRATA_PIPELINE_AUTO=0) ;;
    q6_k_xl)
        MODE=path; MODEL_PATH="$MODELS_DIR/unsloth-UD-Q6_K_XL"; DRAFTING=mtp
        CONFIG="$INSTALL_DIR/strata-unsloth-ud-q6_k_xl.json"
        EXTRA+=(--set STRATA_PIPELINE_AUTO=0) ;;
    q8_k_xl)
        MODE=path; MODEL_PATH="$MODELS_DIR/unsloth-UD-Q8_K_XL"; DRAFTING=mtp
        CONFIG="$INSTALL_DIR/strata-unsloth-q8_0.json"   # il nome NON segue lo schema ud-*
        EXTRA+=(--set STRATA_PIPELINE_AUTO=0) ;;

    qwen4-q4)
        MODE=catalog; BUILD="UD-Q4_K_XL"; FAMILY="qwen4-35b-a3b"; DRAFTING=mtp
        CONFIG="$INSTALL_DIR/strata-qwen4-35b-a3b-ud-q4_k_xl.json" ;;
    qwen4-q6)
        MODE=catalog; BUILD="UD-Q6_K_XL"; FAMILY="qwen4-35b-a3b"; DRAFTING=mtp
        CONFIG="$INSTALL_DIR/strata-qwen4-35b-a3b-ud-q6_k_xl.json" ;;
    # Q8: via catalogo, MA richiede una patch locale del pin SHA-256 in
    #   components/control/<ver>/strata_control/qwen4_family.py
    #   riga "UD-Q8_K_XL" -> "shard1": (nome, dimensione, sha256)
    # Il 2026-12-07 Unsloth ha riscritto lo shard 1 in place per il nuovo draft layer
    # MTP di Qwen: stessa dimensione (40530169952 byte), nuovo sha256
    #   30782cc438e6bf541166a1794252426276413fcb038ad1acd742ebc543011ee8
    # mentre Control 0.1.78 pinnava ancora fd55f4db...7fa9c7. Le righe Q4 e Q6 erano
    # gia' state aggiornate: la Q8 e' stata dimenticata. Verificato contro l'API di
    # Hugging Face e con sha256sum sul file locale il 2026-12-09.
    # ATTENZIONE: la patch vive dentro components/control/<ver>/ e va RIAPPLICATA
    # dopo ogni `strata update` che cambia la versione di Control.
    # La via --model-path non e' un'alternativa: rifiuta la build con
    # "this is not a model size Strata knows", anche se `strata scan` la da' ready.
    qwen4-q8)
        MODE=catalog; BUILD="UD-Q8_K_XL"; FAMILY="qwen4-35b-a3b"; DRAFTING=mtp
        CONFIG="$INSTALL_DIR/strata-qwen4-35b-a3b-ud-q8_k_xl.json" ;;

    *) echo "Errore: modello sconosciuto '$MODEL'" >&2; usage 1 ;;
esac

[[ -n "$DRAFTING_OVERRIDE" ]] && DRAFTING="$DRAFTING_OVERRIDE"
[[ "$MTP" == "off" ]] && DRAFTING="off"

if [[ "$MODE" == "path" && ! -e "$MODEL_PATH" ]]; then
    echo "Errore: percorso modello assente: $MODEL_PATH" >&2
    exit 1
fi

# Alias del modello (come llama-server --alias): il server risponde anche a "qwen" e "local".
# Vivono nel run config, che Strata scrive al primo avvio di una quantizzazione:
# per una build appena installata valgono dal secondo avvio in poi.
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
        echo "Nota: run config non ancora presente ($CONFIG); alias dal prossimo avvio." >&2
    fi
else
    echo "Nota: '$MODEL' non ha un run config installato; alias non applicabili." >&2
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

# --data-dir vale per entrambe le vie, non solo per i download: decide anche dove
# finiscono i file preparati (il trunk, ~38.8 GB per il Q8). Senza, finiscono nella
# data dir di default in home.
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
)
ARGS+=("${EXTRA[@]+"${EXTRA[@]}"}")
[[ "$PLAN" -eq 1 ]] && ARGS+=(--plan)

# Stampa sempre il comando completo (su stderr, per non sporcare un eventuale pipe).
{
    printf '+ '
    printf '%q ' "$STRATA_BIN" "${ARGS[@]}"
    printf '\n'
} >&2

if [[ "$DRY_RUN" -eq 1 ]]; then
    exit 0
fi

exec "$STRATA_BIN" "${ARGS[@]}"

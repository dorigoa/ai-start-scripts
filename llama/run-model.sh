#!/bin/bash

set -euo pipefail

VALID_SPLITS=(layer tensor row none)
VALID_MODELS=(gemma4 qwen3 qwen4 mistral5)

is_valid_split() {
    local p
    for p in "${VALID_SPLITS[@]}"; do
        [[ "$1" == "$p" ]] && return 0
    done
    return 1
}

is_valid_model() {
    local p
    for p in "${VALID_MODELS[@]}"; do
        [[ "$1" == "$p" ]] && return 0
    done
    return 1
}

family=""
split="layer"
no_mtp="no"
host="0.0.0.0"
port="8000"
quant="no"
context="262144"
log="./llama-server-$(date +%Y%m%d-%H%M%S).log"
llama="/opt/llama.cpp/llama-server"
gguf_prefix="/nvme/gguf"
kv="f16"
#vq="f16"
batch="512"
temp="0.6"
jinja=""
extras=""
modelquant="UD-Q8_K_XL"
dry="no"

usage() {
    echo "Usage: $0 -model-family <gemma|qwen3|qwen4|mistral5> [options]" >&2
    echo ""
    echo "Options:"
    echo "  -model-family <name> Model family to run: gemma4 (gemma-4-31B-it) | qwen3 (Qwen3.8-27B) | qwen4 (Qwen4-35B-A3B) | mistral5 (Mistral-5-Nano)"
    echo "  -split <splitmode>   Split mode (layer | tensor | row | none - default: ${split})"
    echo "  -port <number>       Port number (default: ${port})"
    echo "  -host <address>      Host address (default: ${host})"
    echo "  -quant-model         Choose low quantization Unsloth instead of the default ${modelquant}"
    echo "                       (gemma4: qat-UD-Q4_K_XL; qwen3: UD-Q4_K_XL; qwen4: UD-Q6_K_XL; Mistra-5-Nano: UD-Q8_K_XL)"
    echo "  -kv8                 Chose 8 bits quantization for KV cache (default: 16 bit)"
    echo "  -no-mtp              Disable multi token prediction (default: enabled)"
    echo "  -ctx <context>       Context size in tokens (integer, default = ${context})"
    echo "  -batch <batch>       Size of batch higher is better for large prompt processing (default = ${batch})"
    #echo "  -temp <float>        Temperature (default = ${temp})"
    echo "  -log <file>          Log file for stdout+stderr"
    echo "                       (default: ./llama-server-<timestamp>.log)"
    echo "  -llama-server <path> path to llama-server engine (default: ${llama})"
    echo "  -dry-run             Just prints the command to be executed and exits"
    echo "                       "
    exit 1
}



while [[ $# -gt 0 ]]; do
    case "$1" in
        -model-family)
            family="$2"
            shift 2
            ;;
        -split)
            split="$2"
            shift 2
            ;;
        -host)
            host="$2"
            shift 2
            ;;
        -port)
            port="$2"
            shift 2
            ;;
        # -temp)
        #     temp="$2"
        #     shift 2
        #     ;;
        -quant-model)
            quant="yes"
            shift 1
            ;;
        -kv8)
            kv="q8_0"
            shift 1
            ;;
        -ctx)
            context="$2"
            shift 2
            ;;
        -batch)
            batch="$2"
            shift 2
            ;;
        -log)
            log="$2"
            shift 2
            ;;
        -llama-server)
            llama="$2"
            shift 2
            ;;
        -no-mtp)
            no_mtp="yes"
            shift
            ;;
        -dry-run)
            dry="yes"
            shift;
            ;;
        -help)
            usage
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage
            ;;
    esac
done

if [[ -z "$family" ]]; then
    echo "Error: -model-family is required (gemma | qwen3 | qwen4 | mistral5)" >&2
    usage
fi

if ! is_valid_model "$family"; then
    echo "Error: Invalid model family: $family (expected: gemma | qwen3 | qwen4 | mistral5)" >&2
    usage
fi

if ! is_valid_split "$split"; then
    echo "Error: Invalid split mode: $split" >&2
    usage
fi

if ! : >>"$log"; then
    echo "Error: cannot write log file: $log" >&2
    exit 1
fi

mtp_md=""

case "$family" in
    gemma4)
        model_name="gemma-4-31B-it"
        model_dir="${gguf_prefix}/gemma-4"
        if [[ "$quant" == "yes" ]]; then
            quant="qat-UD-Q4_K_XL"
            mtp_md="${model_dir}/mtp-gemma-4-31B-it-Q4_0.gguf"
        else
            quant="$modelquant"
            mtp_md="${model_dir}/mtp-gemma-4-31B-it-Q8_0.gguf"
        fi
        model=$(ls -1 ${model_dir}/${model_name}-${quant}*.gguf|head -1)
        #model="${model_dir}/${model_name}-${quant}.gguf"
        # Gemma always needs an explicit MTP draft model
        mtp="--spec-type draft-mtp --spec-draft-n-max 3 -md ${mtp_md}"
        jinja="${model_dir}/gemma-4-31b.jinja"
        extras="--load-mode none --fit off --chat-template-file $jinja"
        if [ "$context" -gt 262144 ]; then
            context="262144"
        fi
        ;;
    qwen3)
        model_name="Qwen3.8-27B"
        model_dir="${gguf_prefix}/qwen3.8"
        if [[ "$quant" == "yes" ]]; then
            quant="UD-Q4_K_XL"
            mtp_md="${model_dir}/mtp-Qwen3.8-27B-Q4_0.gguf"
        else
            quant="$modelquant"
            mtp_md=""
        fi
        #model="${model_dir}/${model_name}-${quant}.gguf"
        model=$(ls -1 ${model_dir}/${model_name}-${quant}*.gguf|head -1)
        # Qwen needs an explicit draft model only in 4bit mode
        mtp="--spec-type draft-mtp --spec-draft-n-max 3"
        [[ -n "$mtp_md" ]] && mtp+=" -md ${mtp_md}"
        jinja="${model_dir}/qwen3.8-27b.jinja"
        extras="--load-mode none --fit off --chat-template-file $jinja"
        if [ "$context" -gt 262144 ]; then
            context="262144"
        fi
        ;;
    qwen4)
        model_name="Qwen4-35B-A3B"
        model_dir="${gguf_prefix}/qwen4"
        if [[ "$quant" == "yes" ]]; then
            quant="UD-Q6_K_XL"
        else
            quant="$modelquant"
            mtp_md=""
        fi
        #model="${model_dir}/${model_name}-${quant}.gguf"
        model=$(ls -1 ${model_dir}/${model_name}-${quant}*.gguf|head -1)
        mtp="--spec-type draft-mtp --spec-draft-n-max 3"
        [[ -n "$mtp_md" ]] && mtp+=" -md ${mtp_md}"
        extras="-ot per_layer_token_embd=CPU --load-mode mmap --lazy-mode auto --fit on"
        if [ "$context" -gt 1048576 ]; then
            context="1048576"
        fi
	;;
    mistral5)
        model_name="NemoChonk-Nano-95B-A7B-Preview"
        model_dir="${gguf_prefix}/mistral-5-nano"
	    mtp_md="${model_dir}/mtp-NemoChonk-Nano-95B-A7B-Preview-Q8_0.gguf"
        if [[ "$quant" == "yes" ]]; then
            quant="MXFP4"
            mtp_md="${model_dir}/mtp-NemoChonk-Nano-95B-A7B-Preview-${quant}.gguf"
        else
            quant="$modelquant"
        fi
        model=$(ls -1 ${model_dir}/${model_name}-${quant}*.gguf|head -1)
        mtp="--spec-type draft-mtp --spec-draft-n-max 3"
        [[ -n "$mtp_md" ]] && mtp+=" -md ${mtp_md}"
        extras="--load-mode mmap --fit on"
        if [ "$context" -gt 1048576 ]; then
            context="1048576"
        fi
esac

if [[ "$no_mtp" == "yes" ]]; then
    mtp=""
fi

echo "Chosen model        : $(basename "$model")"
echo "Context size        : $context"
echo "Speculative decode  : [$mtp]"
echo "Split mode          : $split"
echo "Extra commands      : $extras"
echo "Endpoint            : ${host}:${port}"
echo "Log file            : $log"

set +eu
source /opt/intel/oneapi/setvars.sh --force
set -eu

#
# We hard coded sampling parameter temp/min-p/top-p/top-k to the value
# reccomended by Alibaba for thinking enabled
# For gemma there is only thinking on/off (without) effort level.
# 

# cmd=(
#     env
#     GGML_SYCL_XMX_GATHER_TYPES=0 ONEAPI_DEVICE_SELECTOR=level_zero:* GGML_SYCL_DEV2DEV_MEMCPY=2
#     $llama
#     --alias $family
#     -dev SYCL0,SYCL1
#     -m $model $mtp
#     -c "$context"
#     -ngl 999
#     --host $host --port "$port"
#     -fa on
#     --cache-type-k $kv --cache-type-v $kv
#     -b 4096 -ub $batch
#     -np 1
#     --jinja
#     --reasoning on
#     --temp 0.6 --top-p 0.95 --top-k 20 --min-p 0.0 --presence-penalty 0.0 --repeat-penalty 1.0
#     -sm ${split}
#     --metrics
#     -lv 4
#     $extras
# )

cmd=(
    env
    GGML_SYCL_XMX_GATHER_TYPES=0 ONEAPI_DEVICE_SELECTOR=level_zero:* GGML_SYCL_DEV2DEV_MEMCPY=2
    $llama
    --alias $family
    -dev SYCL0,SYCL1
    -m $model $mtp
    -c "$context"
    --host $host --port "$port"
    -fa on
    --cache-type-k $kv --cache-type-v $kv
    -b 4096 -ub $batch
    -np 1
    --jinja
    --reasoning on
    --temp 0.6 --top-p 0.95 --top-k 20 --min-p 0.0 --presence-penalty 0.0 --repeat-penalty 1.0
    -sm ${split}
    --metrics
    -lv 4
    $extras
)

{ printf '%q ' "${cmd[@]}"; printf '\n'; } | tee -a "$log"

if [[ "$dry" == "yes" ]]; then
    echo "DRY RUN: Exiting..."
    exit 0
fi

"${cmd[@]}" 2>&1 \
  | grep -v --line-buffered "update_slots: all slots are idle" >>"$log" 2>&1 &
## Working configuration

- OS: Ubuntu 26.10
- Kernel: 7.3.0-11-generic
- firmware GuC: linux-firmware-intel-graphics_20260319
  - downloadable from here
- llama.cpp: Officiale release 1.0.0

## Notes on run and performance
For MoE models, a larger context may result in a greater number of experts being stored in RAM, which in turn leads to a loss of performance during generation, unless there is sufficient VRAM to accommodate the KV cache and all the weights.

## Notes on installation for SYCL (Intel ARC B70) on Ubuntu 26.10
For llama.cpp (1.0.0) download as pre-built binaries, ubuntu 26.10, SVML is required; we will install the openAPI stack:
```
wget -O- https://apt.repos.intel.com/intel-gpg-keys/GPG-PUB-KEY-INTEL-SW-PRODUCTS.PUB \
  | sudo gpg --dearmor -o /usr/share/keyrings/oneapi-archive-keyring.gpg

echo "deb [signed-by=/usr/share/keyrings/oneapi-archive-keyring.gpg] https://apt.repos.intel.com/oneapi all main" \
  | sudo tee /etc/apt/sources.list.d/oneAPI.list

sudo apt update

sudo apt install intel-oneapi-runtime-libs

ldconfig -p | grep libsvml

ldd <path>/llama-server -h
```
## Sampling settings for agentic coding with local LLMs

Settings for running open-weight models as coding agents, **with thinking enabled**. Last checked: 2026-12-23.

| Model | temperature | top_p | top_k | min_p | presence_penalty | repeat_penalty |
|---|---:|---:|---:|---:|---:|---:|
| Qwen3.8-27B | 1.0 | 0.95 | 20 | 0 | 0 | 1.0 |
| Qwen3.8-Flash-Next | 1.0 | 0.95 | 20 | 0 | 0 | 1.0 |
| Qwen4-35B-A3B | 1.0 | 0.95 | 20 | 0 | 0 | 1.0 |
| Gemma 4 26B A4B / 31B | 1.0 | 0.95 | 64 | 0 \* | 0 \* | 1.0 \* |
| Mistral 5 Nano (95B A7B) | 1.0 | 1.0 | 0 \* | 0.005 | 0 \* | 1.0 \* |

\* Not specified in the sources below. The value shown disables the sampler.

### Thinking mode

| Model | Default | Notes |
|---|---|---|
| Qwen3.8-27B, Qwen3.8-Flash-Next, Qwen4-35B-A3B | On | Nothing to change |
| Gemma 4 | Enable explicitly | Use `--reasoning on` |
| Mistral 5 Nano | On | `reasoning_effort`: `low`, `high` (default), `max` |

### llama.cpp flags

Set every value explicitly. If a parameter is missing from both the command line and the GGUF metadata, `llama-server` uses its own defaults: temperature 0.8, top_p 0.95, top_k 40, min_p 0.05. Values sent by the client in a request override these flags.

```bash
# Qwen3.8 / Qwen4
llama-server -m "$MODEL" --jinja --reasoning on \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0 \
  --presence-penalty 0 --repeat-penalty 1.0

# Gemma 4
llama-server -m "$MODEL" --jinja --reasoning on \
  --temp 1.0 --top-p 0.95 --top-k 64 --min-p 0 \
  --presence-penalty 0 --repeat-penalty 1.0

# Mistral 5 Nano
llama-server -m "$MODEL" --jinja \
  --temp 1.0 --top-p 1.0 --top-k 0 --min-p 0.005 \
  --presence-penalty 0 --repeat-penalty 1.0
```

### Notes

- **Do not mix Qwen presets.** `presence_penalty=1.5` belongs to the non-thinking preset (temperature 0.7, top_p 0.80, top_k 20).
- **Avoid very low temperatures.** Reasoning models tend to loop at low temperature or with greedy decoding ([arXiv:2512.12895](https://arxiv.org/abs/2512.12895), tested on math problems).
- **If Qwen loops,** raise `presence_penalty` in small steps (range 0 to 2). High values can cause language mixing and slightly worse results.

### Sources

- [Qwen3.8-27B model card](https://huggingface.co/Qwen/Qwen3.8-27B)
- [Qwen3.8-Flash-Next, Unsloth guide](https://unsloth.ai/docs/models/qwen3.8-next)
- [Qwen4-35B-A3B, Unsloth GGUF card](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF)
- [Gemma 4, Unsloth guide](https://unsloth.ai/docs/models/gemma-4)
- [Mistral 5 Nano model card](https://huggingface.co/mistralai/NemoChonk-Nano-95B-A7B-Preview)
- [llama.cpp source](https://github.com/ggml-org/llama.cpp), commit `cbe12fc` (server defaults)

## Working configuration

- OS: Ubuntu 26.10
- Kernel: 7.3.0-11-generic
- firmware GuC: linux-firmware-intel-graphics_20260319
  - downloadable from here
- llama.cpp: Officiale release 1.0.0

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

## Test to get stats

```bash
curl -s http://192.168.1.101:8000/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"mlx-community/Qwen3.8-27B-4bit",
       "messages":[{"role":"user","content":"Write a story about the Moon that is about 200 words long."}],
       "max_tokens":2000}' | \
  jq '{
    tok_s:            ((.timings.predicted_per_second * 100 | round) / 100),
    draft_accept_pct: ((.timings.draft_n_accepted / .timings.draft_n * 10000 | round) / 100)
  }'

```
## Stress test
To stress the prefill (prompt full) use the `ctx-stress.py` script:
```bash
seq 1 500 | xargs -P 4 -I{} bash -c 'n=$((RANDOM%800+100)); p=$(shuf -n $((RANDOM%40+5)) /usr/share/dict/words 2>/dev/null | tr "\n" " " || echo "Explain quantum mechanics"); curl -s --max-time 180 -o /dev/null -w "[%{http_code}] %{time_total}s\n" http://192.168.1.200:8080/v1/chat/completions -H "Content-Type: application/json" -d "{\"messages\":[{\"role\":\"user\",\"content\":\"Write a detailed text on: $p\"}],\"max_tokens\":$n}"'
```


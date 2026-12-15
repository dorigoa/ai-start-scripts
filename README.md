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

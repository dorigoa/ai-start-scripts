brew update llama.cpp

llama-server \
  -m /Volumes/Home/gguf/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf \
  --lazy-mode on --load-mode mmap \
  -b 1024 -ub 512 -c 65536 \
  -np 1 \
  --host 192.168.1.101 --port 8000 \
  -fa on \
  --jinja \
  --reasoning on \
  --metrics \
  --spec-type draft-mtp --spec-draft-n-max 3 \
  -ctk q8_0 -ctv q8_0 \
  --no-webui --no-ui --no-warmup \
  -lv 4 \
  2>&1 | tee llama-server.log

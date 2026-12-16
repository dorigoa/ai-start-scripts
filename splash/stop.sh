#!/bin/bash
# splash serve è una catena: run-qwen4.sh -> python3 -m server.server -> engine splash.
# killall splash da solo lascia vivo il wrapper Python, che rilancia il motore:
# uccidere tutti e tre, wrapper prima del motore. Nessun assunto sul percorso
# di installazione: killall matcha il motore per nome di processo.
pkill -KILL -f '[r]un-qwen4.sh' || true
pkill -KILL -f '[-]m server[.]server' || true
killall -q -KILL splash || true

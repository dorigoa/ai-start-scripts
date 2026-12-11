# Strata su Ubuntu con 2× Intel Arc Pro B70 — guida operativa

Stato: 2026-12-08. Terminal 0.2.27, Control 0.1.78, feed sequence 154, canale stable.
Hardware di riferimento: Ryzen 9 5950X, 2× Arc Pro B70 32 GB (BMG-G31, driver `xe`), ~121 GB RAM usabile, data dir su `/nvme/Strata-data`.

## 0. Cosa è verificato e cosa no

Distinzione importante, perché questo documento nasce dopo aver trovato più punti in cui la documentazione upstream — e il precedente doc interno — dicono il falso.

- **Verificato sulla macchina il 2026-12-08**: i controlli di sistema della §1.2, tutta la parte su data dir, ispezione, catalogo modelli, famiglie, download e lancio di Qwen4-35B-A3B, e le misure di throughput.
- **Non rieseguito da zero**: l'installazione vera e propria (§1.1, §1.3) e l'installazione del compilatore oneAPI (§1.2.1). Ricostruite da `docs/INSTALL.md` e `docs/INTEL_ARC.md` del repo, letti il 2026-12-08 per la versione 0.2.29. Non provate su una Ubuntu pulita.

---

## 1. Installazione da zero su Ubuntu

### 1.1 Driver e runtime Intel

È l'unica parte che richiede `apt`. Strata non la fornisce: il pacchetto engine porta le proprie librerie runtime oneAPI, ma **il driver kernel, il compute runtime e il loader Level Zero restano del sistema**.

```sh
sudo apt update
sudo apt install intel-opencl-icd libze1 libze-intel-gpu1 clinfo
sudo usermod -aG render "$USER"
```

Poi **logout/login** (o riavvio): l'appartenenza al gruppo `render` non è attiva nella sessione corrente.

`clinfo` non è richiesto da Strata, ma è lo strumento più leggero per verificare che le schede siano viste (§1.2).

Il driver kernel può essere `xe` (consigliato su Battlemage) o `i915`. Su una Ubuntu recente è già presente. Per driver più aggiornati di quelli in archivio esiste la guida Intel Client GPU, ma non è necessaria per partire.

Nota CPU: **non serve AVX-512**. Vale per le cartelle modello che contengono `native_experts.txt` (IQ3_XXS, IQ3_S, NVFP4, build Unsloth). Fanno eccezione le vecchie cartelle `Q2_0` prive di quel file, il cui kernel CPU richiede AVX-512: in quel caso l'engine si ferma con *"this CPU cannot run the expert kernel"*.

### 1.2 Verifica delle schede, prima di installare Strata

Tutti comandi provati su questa macchina il 2026-12-08.

```sh
# 1. nodi render: uno per scheda
ls -l /dev/dri/render*

# 2. appartenenza al gruppo render
id -nG | tr ' ' '\n' | grep -x render || echo "gruppo render: NON presente"

# 3. Level Zero — e' il runtime che Strata usa davvero
ldconfig -p | grep -E 'libze_loader\.so\.1|libze_intel_gpu\.so\.1'

# 4. schede viste dal runtime
clinfo -l
```

Attese, con due B70:

- `/dev/dri/renderD128` e `renderD129`, gruppo `render`;
- entrambe le librerie Level Zero presenti in `/usr/lib/x86_64-linux-gnu/`;
- in `clinfo -l`, una `Platform ... Intel(R) OpenCL Graphics` con due `Device ... Intel(R) Arc(TM) Pro B70 Graphics`.

Nota: `clinfo` elenca piattaforme **OpenCL**, non Level Zero. Sono due controlli distinti, e il punto 3 copre Level Zero.

**Questi quattro controlli bastano.** `sycl-ls` non serve e non va usato come prerequisito: non è fornito dai pacchetti sopra.

### 1.2.1 `sycl-ls` — opzionale, e perché quasi mai conviene

`sycl-ls` è lo strumento che elenca i device SYCL con la riga `[level_zero:gpu]` per ciascuna scheda. Fa parte di **oneAPI**, non dei pacchetti runtime Intel, e **non è necessario a Strata**: il pacchetto engine porta le proprie librerie oneAPI e non richiede `setvars.sh`.

Tre casi distinti, da non confondere:

| situazione | sintomo | cosa fare |
| --- | --- | --- |
| oneAPI non installato | `/opt/intel/oneapi` assente | installarlo solo se serve davvero (sotto) |
| oneAPI **toolkit** installato | `/opt/intel/oneapi/compiler/<ver>/bin/sycl-ls` esiste, ma non è in PATH | `source /opt/intel/oneapi/setvars.sh` |
| solo pacchetti **runtime** | `/opt/intel/oneapi` esiste ma contiene solo `redist/lib`, nessun binario CLI | `sycl-ls` non c'è e `setvars.sh` non lo materializza |

Per capire in quale caso sei:

```sh
find /opt/intel/oneapi -name sycl-ls -type f 2>/dev/null
```

Nessun output significa che il binario non è presente, indipendentemente dal fatto che `/opt/intel/oneapi` esista.

**Il caso di questa macchina**, verificato il 2026-12-08: oneAPI è installato con i soli pacchetti *runtime*

```
intel-oneapi-runtime-dpcpp-cpp  intel-oneapi-runtime-mkl
intel-oneapi-runtime-openmp     intel-oneapi-runtime-dnnl   intel-oneapi-umf
```

messi per llama.cpp SYCL e documentati in `llamacpp-sycl-intel-arc-b70-setup.md`. Installano le librerie sotto `/opt/intel/oneapi/redist/lib` — ed è la riga che `ldconfig` mostra per `libze_trace_collector.so` — ma **non contengono alcun binario CLI**. Di conseguenza il pacchetto runtime "leggero" **non è un'alternativa** per avere `sycl-ls`: quel binario arriva solo con il compilatore DPC++.

Per installarlo serve il repository apt di Intel — oneAPI non è nei repository Ubuntu:

```sh
wget -qO- https://apt.repos.intel.com/intel-gpg-keys/GPG-PUB-KEY-INTEL-SW-PRODUCTS.PUB \
  | sudo gpg --dearmor -o /usr/share/keyrings/oneapi-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/oneapi-archive-keyring.gpg] https://apt.repos.intel.com/oneapi all main" \
  | sudo tee /etc/apt/sources.list.d/oneAPI.list
sudo apt update
sudo apt install intel-oneapi-compiler-dpcpp-cpp

source /opt/intel/oneapi/setvars.sh
sycl-ls
```

**Non verificato**: la ricetta del repository viene da `docs/INTEL_ARC.md` (che la usa per la build da sorgente) e dal doc llama.cpp interno; l'installazione del compilatore non è stata eseguita qui. Sono **diversi GB** per uno strumento puramente diagnostico che Strata non usa.

Se oneAPI è stato installato con l'installer offline anziché via apt, `dpkg -S` non lo traccia e i pacchetti non compaiono in `apt list --installed`.

### 1.3 Terminal

Su Intel Arc **esiste solo la via Terminal**: `docs/INSTALL.md` dichiara esplicitamente che non c'è un installer desktop per Intel e che Arc gira solo su Linux attraverso il Terminal. L'AppImage non è un'opzione.

```sh
curl -fsSL --connect-timeout 15 --max-time 120 \
  https://github.com/Niko1221/Strata/releases/latest/download/install.sh -o install.sh && sh install.sh
strata --version
```

Se `strata` non è nel PATH è in `~/.local/bin/strata`.

### 1.4 Python, uv, pip — cosa serve davvero

**Per Strata: niente.** Il Terminal include il proprio interprete, come conferma l'output di `strata --version`:

```
strata 0.2.27 (build 0.1.74.4; python 3.12.15 at
  /home/<user>/.local/share/strata/components/control/0.1.74.4/python/bin/python3.12)
```

Nessun venv, nessun `pip install`, nessuna dipendenza Python da gestire. Un ambiente `uv`/`conda` sulla macchina è irrilevante per Strata e non va mescolato con esso.

`uv` o `pipx` servono solo per strumenti accessori **tuoi**, tipicamente la CLI di Hugging Face per scaricare GGUF a mano:

```sh
uv tool install "huggingface_hub[cli]"     # oppure: pipx install "huggingface_hub[cli]"
hf download <repo> --include "UD-Q4_K_XL/*" --local-dir /nvme/Strata-data/models
```

Da evitare `pip install --user` o `pip install` di sistema: Ubuntu risponde `externally-managed-environment`. Vale la pena saperlo perché è lo stesso errore che fa fallire `engine/sycl/setup_intel.py` se lo si lancia a mano, come avverte `docs/INTEL_ARC.md`.

Dal 2026-11 inoltre la CLI di Hugging Face serve molto meno: Strata scarica i modelli anche su Intel (§5.3).

### 1.5 Primo aggiornamento e verifica

```sh
strata update --check     # mostra quale pacchetto engine viene scelto per questo PC
strata update
strata doctor             # inventario componenti
```

`strata update --check` elenca anche i pacchetti **scartati**, con una riga di motivazione ciascuno (`... is a cuda engine, this PC needs sycl`). È il modo più rapido per capire se Strata ha riconosciuto le Intel.

`strata doctor` senza argomenti fa l'inventario dei componenti. La sonda hardware vera richiede un profilo:

```sh
strata doctor --live --profile ~/.local/share/strata/install/strata-<famiglia>-<build>.json
```

Senza `--profile`, `--live` si ferma con `PROFILE_NOT_SELECTED_FOR_LIVE_PROBE`. `--profile` accetta il nome di un profilo salvato oppure il percorso di un run config JSON.

Il pacchetto SYCL è SPIR-V: i kernel GPU vengono compilati **al primo avvio**, non in build. Un crash del compilatore Intel si manifesta quindi all'avvio.

`strata update` fa un test-start prima di commutare e tiene la versione precedente; `strata components rollback` torna indietro.

Se un modello è in esecuzione, `strata update` lo segnala e chiede. In uno script non chiede: `--yes` da solo non ferma mai un modello (esce 7 senza cambiare nulla); servono `--stop-model` e `--start-again` (esce 8 se non è riuscito a riavviarlo).

### 1.6 Scelta del backend, una volta sola

Su un PC con sole schede Intel non serve. Se convivono più marche:

```sh
strata launch --backend intel      # la scelta viene ricordata per i lanci successivi
strata launch --backend auto       # torna alla scelta automatica
```

Attenzione: una volta impostato, compare in ogni piano come `[!] The engine for Intel cards is used (your saved choice)`.

---

## 2. Impostare la data dir in un percorso a scelta

### 2.1 Come Strata decide dove stanno i modelli

Due regimi distinti, ed è la fonte di quasi tutta la confusione:

| caso | da dove viene il percorso |
| --- | --- |
| modello **già installato** | dal suo run config, `~/.local/share/strata/install/strata-<famiglia>-<build>.json` |
| modello **nuovo** | data dir di default: `~/.local/share/strata/Strata-data` |

Quindi la data dir **non è un'impostazione globale unica**: è per-modello, registrata nel run config, con un default per ciò che non esiste ancora. `strata models explain <BUILD>` lo dice esplicitamente:

```
Data folder: /nvme/Strata-data (from the installed run config /home/.../strata-unsloth-ud-q4_k_xl.json)
```

Non esiste un comando per cambiare il default globale: `strata config` riguarda le impostazioni di connessione del client, non le cartelle.

### 2.2 Modelli nuovi: passare `--data-dir`

```sh
strata launch --plan --model UD-Q4_K_XL --family qwen4-35b-a3b --data-dir /nvme/Strata-data
```

Il piano stampa la destinazione effettiva, e va letta:

```
About 38.9 GB to download: the model (38.9 GB). 2488 GB are free where it goes (/nvme/Strata-data).
```

Senza `--data-dir` quella riga indica la cartella home. **Usare sempre `--plan` prima di un download**: è l'unico punto in cui la destinazione è visibile prima che i GB si muovano.

Una volta scaricato con `--data-dir`, il percorso finisce nel run config e non va più ripetuto per quel modello.

### 2.3 Spostare una data dir esistente

```sh
strata models move --plan /nvme/Strata-data                       # dry-run, dalla data dir in uso
strata models move --plan --from /vecchia/radice /nvme/Strata-data
strata models move --install-dir ~/.local/share/strata /nvme/Strata-data
```

Il comando copia, verifica e **poi** rimuove gli originali. `--status`, `--resume` e `--leave` gestiscono un'interruzione; `--cancel-file PATH` ferma l'operazione in modo pulito quando quel file appare.

**Due avvertenze non negoziabili.**

**(a) `--install-dir` non riscrive i run config.** Documentato come *"absolute path to a Strata installation whose run configs should follow the files"*, ma verificato il 2026-12-08: dopo lo spostamento i config puntavano ancora alla vecchia cartella, senza alcun avviso, lasciando tutti i modelli non avviabili. La correzione va fatta a mano:

```sh
cp -a ~/.local/share/strata/install ~/.local/share/strata/install.bak-$(date +%Y%m%d-%H%M)

sed -i 's#/home/<user>/\.local/share/strata/Strata-data/packs#/nvme/Strata-data/packs#g' \
  ~/.local/share/strata/install/*.json

# verifica obbligatoria dopo un sed su JSON
for f in ~/.local/share/strata/install/*.json; do
  python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$f" && echo "ok $(basename "$f")"
done
```

Sostituire in modo **mirato**, non l'intera radice: `models move` sposta `packs/` ma lascia `dflash2/` dov'è, quindi una sostituzione cieca di `.../Strata-data` romperebbe il drafter. Censire prima i percorsi effettivi:

```sh
grep -oh '/home/<user>/\.local/share/strata/Strata-data/[^"]*' \
  ~/.local/share/strata/install/*.json | sed 's#/[^/]*$##' | sort -u
```

**(b) Attenzione ai symlink.** Se la sorgente è un symlink che punta alla destinazione — per esempio `~/Strata/Strata-data -> /nvme/Strata-data` — `models move --from` vede sorgente e destinazione coincidenti. Il comando è documentato come "copia, verifica, rimuove le copie vecchie": con i percorsi coincidenti il terzo passo opera sugli originali. **Risolvere sempre i symlink con `readlink -f` prima di passare un percorso a `models move`.**

Il segnale d'allarme è il totale riportato dal `--plan`: se dichiara i GB dei pesi invece di quelli dei soli indici, sta risolvendo un symlink.

### 2.4 `--data-dir --move-data` non funziona

`strata launch --help` documenta `--move-data` come *"with --data-dir: move the models you already have into the new folder"*. Verificato il 2026-12-08: il flag viene **scartato in silenzio**. Lo si vede nella riga `same as` del piano, che normalizza il comando e non lo riporta. Usare `strata models move`.

---

## 3. Ispezionare la data dir — report completo

### 3.1 Sequenza di comandi

```sh
# --- componenti installati e aggiornamenti ---
strata --version
strata update --check
strata components                # inventario read-only
strata doctor                    # inventario componenti
strata doctor --live --profile ~/.local/share/strata/install/<run-config>.json

# --- run config conosciuti da Strata ---
strata models list               # tag, stato, nome completo
strata models inspect <tag>      # percorso config, numero componenti, issues

# --- dove stanno davvero i file di una build ---
strata models explain <BUILD>    # data folder, percorsi cercati, file trovati con dimensioni

# --- contenuto di una cartella, file per file ---
strata scan /nvme/Strata-data/models/<cartella>

# --- vista a filesystem (quella che non mente) ---
du -sh /nvme/Strata-data/*/ | sort -h
ls -la /nvme/Strata-data/models/
ls -la ~/.local/share/strata/install/
```

### 3.2 Cosa restituisce ciascuno, e i tranelli

| comando | cosa dà | tranello |
| --- | --- | --- |
| `models list` | tag, `present` / `missing_or_invalid`, nome | `present` significa **run config valido**, non file presenti |
| `models inspect` | percorso del config, `Components: N, issues: N` | molto laconico, nessun percorso dei file |
| `models explain` | data folder, percorsi cercati con esito, elenco file e dimensioni | vuole il **nome di una build**, non di una famiglia; senza `--family` risolve sulla famiglia sbagliata |
| `doctor --live` | confronto fra device scelti e host | **richiede `--profile`**, altrimenti `PROFILE_NOT_SELECTED_FOR_LIVE_PROBE` |
| `scan <dir>` | identifica i file di **una** cartella | **non è ricorsivo**: puntato su `models/` vede solo i file sciolti al primo livello |
| `du -sh */` | dimensioni reali | il glob `*/` **salta le cartelle con punto** iniziale, tipo `.cache` |
| `models move --plan` | numero modelli e GB | conta in **GB decimali**, `du -h` in GiB: 683 GiB ≈ 733 GB, non è un file mancante |

### 3.3 Il run config, che è la fonte di verità

```sh
python3 -m json.tool ~/.local/share/strata/install/strata-<famiglia>-<build>.json
```

Chiavi che contano:

| chiave | significato |
| --- | --- |
| `exe` | famiglia di engine, es. `component:strata-engine` |
| `args[--pack]` | indice interno costruito da Strata (piccolo: ~1–3 GB) |
| `args[--native]` | **i GGUF veri**, dove stanno i pesi |
| `args[--expert-profile]` | profilo esperti, sotto `terminal/<versione>/data/` |
| `cwd` | cartella del componente terminal usato |
| `backend` | `sycl` |
| `aliases` | nomi alternativi con cui il server risponde |
| `env` | variabili passate all'engine, es. `STRATA_RAM_KEEP_GIB` |

Il pack è un **indice**, non i pesi: i pesi restano nei GGUF nativi. È il motivo per cui una data dir può pesare 6 GB mentre i modelli ne occupano 700.

Verificare anche che `cwd` ed `expert-profile` non puntino a una versione di terminal superata: è una causa nota del messaggio `engine compatibility unverified`.

### 3.4 Anatomia di una data dir

```
/nvme/Strata-data/
├── models/              # i GGUF, la quasi totalità dello spazio
│   ├── .cache/          # nascosta: invisibile a `du -sh */`
│   ├── mmproj-*.gguf    # lettore di immagini, file sciolto
│   └── <build>/         # una cartella per quantizzazione (anche symlink fra loro)
├── packs/               # indici interni, uno per build preparata
├── mtp/                 # draft layer Multi-Token Prediction
└── dflash2/             # drafter DFlash2 (NVIDIA; presente anche se inutilizzabile)
```

In più, fuori dalla data dir:

```
~/.local/share/strata/
├── components/          # engine e Control
├── install/             # run config *.json, log, e i run-*.sh generati da Strata
└── terminal/<ver>/
~/.local/state/strata/   # stato e log di launch, preset
```

### 3.5 Incoerenze da cercare

- **cartelle senza run config**: GGUF presenti che Strata non conosce. Si scopre confrontando `ls models/` con `models list`.
- **run config senza file**: stato `missing_or_invalid`.
- **pack orfani**: in `packs/` c'è un indice il cui modello non esiste più.
- **symlink fra build**: es. `unsloth-UD-Q8_K_XL -> Q8_0`. Innocui a filesystem, ma creano ambiguità con i nomi di build di altre famiglie.

---

## 4. Vedere i modelli disponibili

### 4.1 Le famiglie

Non c'è un comando dedicato. Il modo più rapido è passare un valore non valido e leggere l'elenco nell'errore:

```sh
strata launch --plan --model UD-Q4_K_XL --family xxx
```

```
Families: qwen, swift, coder, unsloth, gyro, nvfp4, qwen36, ornith,
          hy4-flash, inkling-2-mini, ling-3.2-air, qwen4-35b-a3b
```

Nota che **`unsloth` è una famiglia a sé** e mappa su Qwen3.8-Flash-Next. Non è il nome del quantizzatore.

### 4.2 Le build

Stesso trucco:

```sh
strata models explain xxx
```

```
Models: Q2_0, IQ2_XS, IQ3_XXS, IQ3_S, IQ1_M, UD-IQ4_XS, UD-Q4_K_XL, UD-Q5_K_XL,
UD-Q6_K_XL, Q8_0, UD-IQ1_M, UD-Q2_0, UD-IQ2_XS, UD-Q2_K_XL, UD-IQ3_XXS, UD-Q3_K_XL,
UD-IQ4_XS-v31, Gyro-S, Gyro-M, NVFP4, NVFP4-NVIDIA, NVFP4-QAD, Q4_K_M, Q5_K_M, Q6_K,
SQ-64, SQ-96, SQ-128, Q4_K_M_MTP_Q8_0, Q4_K_M_MTP_Q8_0_Prune25, SQ-20, SQ-15, SQ-10,
GSQ-RCO-IQ3_S, Compact, Balanced, Ultra, UD-Q8_K_XL, GSQ-RCO-IQ2_S,
GSQ-RCO-Q2_K_XL, GSQ-RCO-IQ3_XXS
```

L'elenco è **trasversale a tutte le famiglie**. Il catalogo visibile dipende dalla versione di Control: le build Qwen4 (`Compact`, `Balanced`, `Ultra`, `UD-Q8_K_XL`, `GSQ-RCO-*`) compaiono solo da Control 0.1.74 in poi.

### 4.3 I nomi di build si ripetono fra famiglie — specificare sempre `--family`

Questo è il tranello più costoso:

```sh
strata launch --plan --model UD-Q4_K_XL                        # → Qwen3.8-Flash-Next, 111 GB
strata launch --plan --model UD-Q4_K_XL --family qwen4-35b-a3b # → Qwen4-35B-A3B, 39 GB
```

Senza `--family` si ottiene la famiglia sbagliata e **75 GB di download inutile**. Leggere sempre la riga `model` del piano prima di procedere.

### 4.4 Il piano prima del download

```sh
strata launch --plan --model <BUILD> --family <FAMIGLIA> --data-dir /nvme/Strata-data \
  --context 256k --vision off
```

Il piano riporta: modello e dimensione, contesto, GB da scaricare e **cartella di destinazione**, engine da installare, drafting proposto, avvisi hardware, e la riga `same as` con la forma canonica del comando. Chiude con `Nothing was changed.`

### 4.5 Cosa è disponibile e cosa no su Arc (stato 2026-12-08)

| via | stato su Arc B70 |
| --- | --- |
| GGUF Unsloth `UD-*` | **funziona**, è la via supportata |
| tier `.strata` (Compact/Balanced/Ultra) | **non partono**: il pacchetto SYCL non contiene il binario `strata-q4-lite` (issue #7968) |
| build `GSQ-RCO-*` | **niente kernel SYCL** per quelle classi (issue #7973) |
| drafter DFlash2 su Qwen4 | solo NVIDIA con compute capability ≥ 7.5 |
| drafter MTP | funziona (vedi §6.3) |
| lettura immagini | engine SYCL privo di picture reader in questa build |

Engine: le note della 0.2.29 dichiarano i nuovi engine Qwen4 0.1.77 per sola NVIDIA, *"Mac and Intel Arc: later"*. Su Intel resta l'engine precedente.

### 4.6 `strata install`: da evitare su Arc

`strata install` è solo un involucro che passa gli argomenti a `setup.py`. Non riconosce i flag di `launch` (fra cui `--data-dir`, quindi i GB finirebbero nella cartella di default), ed è il percorso che la issue #7960 riporta come rifiutare Qwen4 su Arc (*"not offered on Intel Arc cards in this release"*). Usare `strata launch`.

---

## 5. Lanciare un modello con `run-strata.sh`

Lo script copre entrambe le vie: Qwen3.8-Flash-Next via `--model-path`, Qwen4-35B-A3B via `--model`/`--family`.

### 5.1 Target

| target | build | via |
| --- | --- | --- |
| `iq4_xs-v31` | `unsloth-UD-IQ4_XS-v31` | `--model-path` |
| `q4_k_xl` | `unsloth-UD-Q4_K_XL` | `--model-path` |
| `q5_k_xl` | `unsloth-UD-Q5_K_XL` | `--model-path` |
| `q6_k_xl` | `unsloth-UD-Q6_K_XL` | `--model-path` |
| `q8_k_xl` | `unsloth-UD-Q8_K_XL` | `--model-path` |
| `qwen4-q4` | `UD-Q4_K_XL` | catalogo, famiglia `qwen4-35b-a3b` |
| `qwen4-q6` | `UD-Q6_K_XL` | catalogo |
| `qwen4-q8` | `UD-Q8_K_XL` | catalogo |

### 5.2 Uso

```sh
./run-strata.sh --model qwen4-q4 --dry-run     # stampa il comando, non esegue
./run-strata.sh --model qwen4-q4 --plan        # piano di Strata, non scarica né avvia
./run-strata.sh --model qwen4-q4               # lancio
./run-strata.sh --model qwen4-q4 --no-mtp      # baseline senza drafter
./run-strata.sh --model qwen4-q4 --context 768k --kv q4_0
```

Opzioni: `--gpu` (default `0,1`), `--context` (`256k`), `--host` (`192.168.1.200`), `--port` (`8000`), `--kv` (`int8`), `--drafting auto|mtp|dflash2|dfly|off`, `--no-mtp`, `--plan`, `--dry-run`.

Lo script stampa sempre il comando completo su stderr prefissato da `+`, quotato con `%q` e quindi ricopiabile.

### 5.3 Scaricare una build nuova

Non serve `hf download`. Da Control 0.1.78 Strata scarica i modelli anche su Intel: basta lanciare un target non ancora presente, dopo averlo verificato con `--plan`.

```sh
./run-strata.sh --model qwen4-q6 --plan
./run-strata.sh --model qwen4-q6
```

Il primo avvio di una build: scarica l'engine se manca, scarica i GGUF, costruisce il pack (alcuni minuti, una volta sola), scrive il run config, avvia il server.

Gli alias `qwen` e `local` vengono scritti nel run config, che esiste solo **dopo** il primo avvio: valgono quindi dal secondo lancio in poi. Lo script lo segnala.

### 5.4 Gestione del server

Con `--no-tui` il server resta in background:

```sh
strata launch --status
strata connect           # stampa la configurazione per un client
strata launch --stop
strata launch --restart  # sostituisce un run con impostazioni diverse
```

### 5.5 Monitoraggio consigliato

Il B70 è una scheda su cui l'engine è ancora acerbo. In un secondo pane:

```sh
sudo dmesg -wT | grep -iE 'xe .*(reset|timedout|fault|CAT)'
```

Log dell'engine: `~/.local/state/strata/launch/<preset>.engine.log` e `~/.local/share/strata/install/strata-<famiglia>-<build>.log`.

---

## 6. Qwen4-35B-A3B sul B70 — stato e misure

### 6.1 Configurazione

Build `UD-Q4_K_XL`, 39 GB, contesto 256K, KV `int8`, vision off, backend `intel`, 2 schede.
La via GGUF Unsloth è dichiarata fino a **1M** di contesto, i tier `.strata` a 512K (ma su Arc non partono).

### 6.2 Dipendenze di versione

Qwen4 è entrato in Strata con la **0.2.26**, con un engine proprio (`strata-q4-lite`) accanto a quello esistente. Il catalogo Qwen4 compare solo da **Control 0.1.74**; con un Control precedente le build non sono nemmeno elencate e `strata update` non scarica l'engine Qwen4, perché gli engine per-famiglia vengono presi **insieme al primo modello di quella famiglia**, non da `strata update`.

### 6.3 Throughput misurato (2026-12-08)

| configurazione | decode |
| --- | ---: |
| `UD-Q4_K_XL`, MTP **on** | **126 tok/s** |
| `UD-Q4_K_XL`, MTP **off** | 92 tok/s |

MTP rende il **37%**. Per confronto, la issue #7960 riporta ~110 tok/s su hardware equivalente.

**Questo smentisce il default di Strata**, che su Arc imposta `drafting off` motivandolo con *"On Intel Arc, plain decoding with lookup is as fast as the draft layer for this build"*. Chi accetta il default perde circa un quarto del throughput. Attivare sempre MTP.

### 6.4 Rischi noti

- **Issue #8714 (P0)**: deadlock del *verify doorbell* SYCL su Arc Pro B70/B60 con Qwen4 `q4_lite` 0.1.74, versioni 0.2.26–0.2.28. Si manifesta come blocco in fase di verifica a un layer basso.
- **Issue #8116**: su Arc Pro B60, `UD-Q6_K_XL` va in verification timeout al layer 1 e `UD-Q4_K_XL` al layer 2, con reset del compute engine `xe`. Stessa generazione Battlemage: sorvegliare `dmesg` al primo avvio di una build nuova.
- **Issue #8077**: su Arc A770 il pacchetto `q4_lite` 0.1.74 rilasciato produce output incoerente, mentre una build locale con gli stessi flag funziona.

---

## 7. Anomalie della documentazione e del tool

Raccolte verificandole una per una. Utili perché portano fuori strada in modo silenzioso.

| dove | cosa dichiara | realtà |
| --- | --- | --- |
| `docs/INTEL_ARC.md` | *"Models are not downloaded for Intel cards yet. Give the folder with `--model-path`"* | falso da Control 0.1.78: `strata launch` scarica regolarmente |
| `docs/INTEL_ARC.md` | *"The draft layer (MTP) is not built for Intel cards"* | falso: MTP funziona e rende il 37% (§6.3) |
| `docs/INTEL_ARC.md` | *"The maintainers test on an Arc Pro B70 (32 GB)"* | il piano di `strata launch` avverte invece che il B70 *"is new to Strata and we have not tested it ourselves"*. Le due fonti si contraddicono |
| `strata launch --help` | `--move-data` sposta i modelli esistenti | scartato in silenzio, assente dalla riga `same as` |
| `strata models move --help` | `--install-dir`: i run config seguono i file | non riscrive nulla, nessun avviso, modelli non avviabili |
| piano di `strata launch` | su Arc il draft layer non dà vantaggio | smentito da misura a due punti |
| `docs/INTEL.md:28` | `./setup.sh --backend sycl` come primo comando di installazione | è il percorso Docker; `docs/SOURCE_INSTALL.md` classifica gli script `setup.sh` come strumenti da sviluppatori |
| `strata models explain` vs `launch --plan` | risposte opposte su "modello presente" | guardano posti diversi: `explain` la data dir, `launch` il run config. Entrambi corretti, ma nessuno dei due lo dice |

### 7.1 Da segnalare upstream

1. `--move-data` e `--install-dir` che falliscono in silenzio: una combinazione non supportata va rifiutata, non ignorata.
2. `models move` senza protezione contro sorgente e destinazione coincidenti via symlink.
3. Il default `drafting off` su Arc, con misura 126 vs 92 tok/s a supporto. In coda alle issue #7973 e #7960, già benchmark B70.

---

## 8. Promemoria operativi

- **Sempre `--plan` prima di un download.** È l'unico punto in cui si vedono modello, famiglia, dimensione e destinazione prima che si muovano i GB.
- **Sempre `--family`.** I nomi di build si ripetono fra famiglie.
- **Mai `mv` a mano** sui file dei modelli: i run config contengono percorsi assoluti.
- **Backup di `install/` prima di toccarlo**, e validazione JSON dopo ogni `sed`.
- **`readlink -f`** su ogni percorso passato a `models move`.
- **`sycl-ls` non è un prerequisito**: è di oneAPI, non dei pacchetti runtime, e i pacchetti `intel-oneapi-runtime-*` non lo contengono. Usare `clinfo -l` e `ldconfig -p | grep libze`; §1.2.1 spiega come installarlo e perché di solito non conviene.
- **`strata doctor --live` vuole `--profile`.**
- Dopo un aggiornamento di Control, aspettarsi `engine compatibility unverified` sui modelli tarati su un engine precedente: è atteso, non un guasto.

# fergusonllmbot

A Claude-Code-style terminal coding agent that runs on any of my laptops and talks
to the **Ollama** instance on `nathan-legion` over **Tailscale**.

It's a thin wrapper around [Aider](https://aider.chat) (chosen for its reliability
with local models — it constrains the model to diff-based edits) pointed at the
`qwen3-coder:30b` agentic coding model.

## How it works

```
  laptop (bot -> aider)  ──HTTP over Tailscale──►  nathan-legion : 11434 (Ollama)
                                                     qwen3-coder:30b  (agentic)
                                                     qwen2.5-coder:7b / 1.5b
```

- `bot` — launcher: sets the Ollama endpoint + model, then runs `aider` in your cwd.
- `config/aider.model.settings.yml` — per-model settings (notably `num_ctx`).
- `install.sh` — one-shot setup (uv + aider + the `bot` command). **No Python venv to manage.**

## Install (per laptop)

```bash
git clone https://github.com/mortalic/fergusonllmbot.git ~/.fergusonllmbot
~/.fergusonllmbot/install.sh
# ensure ~/.local/bin is on PATH, then start a new shell
```

`install.sh` installs `uv` (a single static binary that bootstraps its own Python)
and uses it to install Aider into an isolated, auto-managed environment — you get a
global `aider`/`bot` command and never touch a venv.

**Prereq:** the laptop must be on the tailnet (`tailscale status` shows `nathan-legion`).
If MagicDNS isn't enabled, use the tailnet IP (see below).

## Use

```bash
cd ~/code/some-project
bot                                   # start the agent (default: qwen3-coder:30b)
bot src/app.py src/util.py            # start with files in the chat
bot -m ollama_chat/qwen2.5-coder:7b   # faster model for simple stuff
```

Inside the session: `/add <file>`, `/drop`, `/model <name>`, `/run <cmd>`, `/undo`, `/help`.

## Configuration

- **Endpoint** (default `http://nathan-legion:11434`):
  ```bash
  OLLAMA_API_BASE=http://100.115.55.31:11434 bot   # use the tailnet IP if no MagicDNS
  ```
- **Default model**: `export BOT_MODEL=ollama_chat/qwen2.5-coder:7b`
- **Context size**: `qwen3-coder:30b` runs at **262,144 tokens — the model's full
  architectural maximum**. Two files must move together (see below):
  `num_ctx` in `config/aider.model.settings.yml` and `max_input_tokens` in
  `config/aider.model.metadata.json`, where
  `max_input_tokens + max_output_tokens == num_ctx`.

## Server-side prerequisites on nathan-legion

The 262,144 window only fits because the KV cache is quantized. These live in
`/etc/systemd/system/ollama.service.d/override.conf` on nathan-legion and are
**not** settable from this repo:

```ini
Environment="OLLAMA_FLASH_ATTENTION=1"   # prerequisite for KV cache quantization
Environment="OLLAMA_KV_CACHE_TYPE=q4_0"
```

Why it matters — KV cache cost is driven by attention shape, not parameter count
(48 layers x 4 KV heads x 256 x 2B = **96 KiB/token** at f16):

| context | KV f16 | KV q8_0 | KV q4_0 |
|---|---|---|---|
| 32,768 | 3.0 GiB | 1.5 GiB | 0.8 GiB |
| 131,072 | 12.0 GiB | 6.0 GiB | 3.0 GiB |
| 262,144 | **24.0 GiB** | 12.0 GiB | **6.0 GiB** |

At f16 the full window needs 24 GiB of cache on top of ~18.5 GB of weights, which
does not fit in 30 GiB. At q4_0 the whole model lands at **26.08 GiB resident**
(4.47 GiB VRAM + 21.61 GiB RAM). If those env vars are ever reverted, a 262,144
load will fail or thrash — `scripts/token-thresholds` prints all three columns so
the mismatch is visible.

Measured 2026-07-31 (Ryzen 5 7640HS, RTX 4050 6 GiB, 30 GiB RAM):

| prompt size | prefill rate | wall |
|---|---|---|
| 5K | 459 tok/s | 0.3 min |
| 83K | 282 tok/s | 4.9 min |
| 167K | 181 tok/s | 15.4 min |

Needle-in-a-haystack recall at **167,395 tokens passed**, so q4_0 quantization did
not break long-range attention. This config deliberately trades speed for window
size. Prefill is a one-time cost per prefix — Ollama reuses the KV cache across
turns sharing a prefix, so only the delta is reprocessed.

> **No separate weak model on the 30b.** Ollama admits models by free *GPU*
> memory, not system RAM. At 262,144 the 30b holds 4.47 GiB of the 6 GiB card,
> leaving ~1.1 GiB — so loading `qwen2.5-coder:1.5b` for a commit message evicts
> it, discarding the KV cache and forcing a cold reprefill of the whole context.
> `weak_model_name` is therefore set to the 30b itself. That is intentional.

> **Long prefills and Tailscale.** A cold 128K+ turn can spend 15+ minutes sending
> nothing over the wire. A non-streaming request will have its TCP connection
> dropped mid-flight (`write: connection timed out`) even though the server
> completes it. Aider streams, which keeps the socket busy during generation, but
> the silent prefill window is still a real risk on flaky links.

## Diagnosing token limits

There are **four** layers, and a gap at any one silently truncates:

1. `num_ctx` / `max_tokens` — `config/aider.model.settings.yml`
2. `max_input_tokens` — `config/aider.model.metadata.json`, the budget Aider
   *plans* the prompt against
3. the `num_ctx` a model was actually loaded with, in Ollama
4. the model's own architectural max

Two failures have come from this. Omitting `max_tokens` dropped Ollama to
`num_predict=128` (~150-token truncation). And `max_input_tokens` exceeding
`num_ctx` makes Aider overpack the window, whereupon Ollama silently discards the
**oldest** tokens — the system prompt and repo map — with no error at all. To see
all four layers at once on any machine (thin clients included — stdlib over HTTP,
no `ollama` binary needed):

```bash
scripts/token-thresholds
```

It also surfaces Claude Code's harness settings, and reminds you that the live
context window is only visible via `/context` inside a session.

## Models available on nathan-legion

| Model | Notes | ~tok/s |
|---|---|---|
| `qwen3-coder:30b` | agentic / tool-use (default), 262K context | ~24 short ctx / ~7 at 64K |
| `qwen2.5-coder:7b` | fully on GPU, snappy | ~40 |
| `qwen2.5-coder:1.5b` | fast, weak model for commit msgs | ~145 |
| `nomic-embed-text` | embeddings | — |

> Local models are not Claude. Expect slower, less polished results than Claude Code —
> `qwen3-coder:30b` is the best of the bunch for multi-step edits.

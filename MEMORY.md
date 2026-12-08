# Project memory

Durable facts about this project that are NOT obvious from the code or git
history: decisions and why they were made, constraints, gotchas that cost real
time, and conventions discovered the hard way.

Maintained by `fergusonllmbot/scripts/memory-sync`; pinned read-only into every
`bot` session. Keep entries short and factual.

## Decisions

- nathan-legion is dedicated to `bot` (2026-12-07): ferguson-assistant will run
  elsewhere. Hence keep-alive forever, one model slot, a boot-time preload, and
  no desktop. Anything that wants a second model resident is out of scope here.
- The weak model is the main model on purpose: at 262K context the 30b holds
  4.47 GiB of the 6 GiB GPU, so loading qwen2.5-coder:1.5b for a commit message
  evicts it and discards the KV cache (a cold reprefill of up to 15 minutes).
- Context is baked into the `qwen3-coder:30b-262k` tag so the server is
  authoritative and every client shares one resident load. Two tags of the same
  weights count as two models to Ollama's scheduler and evict each other.
- memory-sync runs in a temp-dir sandbox with `--no-git`, because under `--yes`
  the 30b emitted an edit to `scripts/memory-sync` itself and Aider applied it.

## Gotchas

- Aider replaces a model's settings wholesale from `--model-settings-file`; it
  does not merge. Omitting `max_tokens` once dropped Ollama to num_predict=128.
- `~/.aider.conf.yml` keys that `bot` does not override still apply. A stale
  `weak-model:` there silently beat the settings file for months (found 2026-12-07).
  The home model files are now symlinks into this repo's `config/`.
- A model resident with 0 GiB VRAM means Ollama started before the NVIDIA module
  was ready (akmods rebuilds it on the first boot after a kernel upgrade) and is
  running CPU-only, ~100x slower, with no error. Restart ollama. A systemd
  drop-in now orders it after akmods.
- Aider caps `max_chat_history_tokens` at 8192 regardless of budget; `bot`
  passes 65536 explicitly or the big window never reaches the conversation.

## Conventions

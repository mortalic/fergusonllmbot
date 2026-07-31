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
- **Context size**: edit `num_ctx` in `config/aider.model.settings.yml` (default 16384;
  raise to 32768 for more context at the cost of more RAM).

## Diagnosing token limits

Aider (num_ctx / max_tokens), Ollama (the num_ctx a model is loaded with), and
the model's own architectural max are three separate layers, and a gap at any
one silently truncates output — omitting `max_tokens` once dropped Ollama to
`num_predict=128`. To see all three layers at once on any machine (thin clients
included — it uses only stdlib over HTTP, no `ollama` binary needed):

```bash
scripts/token-thresholds
```

It also surfaces Claude Code's harness settings, and reminds you that the live
context window is only visible via `/context` inside a session.

## Models available on nathan-legion

| Model | Notes | ~tok/s |
|---|---|---|
| `qwen3-coder:30b` | agentic / tool-use (default) | ~29 |
| `qwen2.5-coder:7b` | fully on GPU, snappy | ~40 |
| `qwen2.5-coder:1.5b` | fast, weak model for commit msgs | ~145 |
| `nomic-embed-text` | embeddings | — |

> Local models are not Claude. Expect slower, less polished results than Claude Code —
> `qwen3-coder:30b` is the best of the bunch for multi-step edits.

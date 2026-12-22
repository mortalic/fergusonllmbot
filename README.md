# fergusonllmbot

A Claude-Code-style terminal coding agent that runs on any of my laptops and talks
to the **Ollama** instance on `nathan-legion` over **Tailscale**. Nothing leaves the
tailnet: the model is `qwen3-coder:30b-262k` on that box, and the client is
[OpenCode](https://opencode.ai), an open-source agent with a real tool loop. It
reads and edits files, runs shell commands, runs the tests and iterates, and
uses git, on its own, without a cloud account or API key.

Before 2026-12-21 the client was [Aider](https://aider.chat). It is still here as
a fallback (`BOT_ENGINE=aider bot`); see [Why OpenCode](#why-opencode-not-aider-2026-12-21)
and the [Aider engine](#aider-engine-bot_engineaider) section at the end.

## How it works

```
  laptop (bot -> opencode)  ──HTTP over Tailscale──►  nathan-legion : 11434 (Ollama)
                                                        qwen3-coder:30b-262k  (agentic)
                                                        qwen2.5-coder:7b-16k
```

- `bot` — launcher: picks the endpoint, model and permission mode, opens a feature
  branch and a commit/push loop, then runs `opencode` in your cwd.
- `config/opencode/opencode.json` — OpenCode's global config: the Ollama provider
  (the only one enabled), the models and their limits, deny rules, update checks
  and sharing off. `install.sh` symlinks it to `~/.config/opencode/opencode.json`.
- `config/opencode/AGENTS.md` — standing instructions for the model in every
  session (what `bot` does with git, when to commit, what is denied). Symlinked
  to `~/.config/opencode/AGENTS.md`.
- `config/ollama/*.Modelfile` — the `-262k` and `-16k` model tags; make the server authoritative for context.
- `install.sh` — one-shot setup (OpenCode binary + config links + the `bot` command). **Nothing to activate.**
- `scripts/update-all` — brings a box fully up to date, OpenCode, Ollama and models included.

## Install (per laptop)

```bash
git clone https://github.com/mortalic/fergusonllmbot.git ~/.fergusonllmbot
~/.fergusonllmbot/install.sh
# ensure ~/.local/bin is on PATH, then start a new shell
```

`install.sh` downloads the OpenCode binary into `~/.opencode/bin` (no Node, no
Python), links it and `bot` into `~/.local/bin`, and symlinks this repo's config
into `~/.config/opencode/`. Because they are symlinks, `git pull` in this repo
updates every laptop's settings. Rerun `install.sh` after pulling if `bot` says
`opencode` is missing.

**Prereq:** the laptop must be on the tailnet (`tailscale status` shows `nathan-legion`).
If MagicDNS isn't enabled, use the tailnet IP (see below).

### Update (per laptop)

```bash
git -C ~/.fergusonllmbot pull          # or wherever this repo is cloned on that laptop
~/.fergusonllmbot/install.sh
```

The pull brings in the new `bot`, config and scripts; `install.sh` is what
actually switches the laptop over. It installs or updates the OpenCode binary,
links it into `~/.local/bin`, and (re)creates the config symlinks. Skipping it
after the 2026-12-21 switch leaves `bot` saying `opencode` not found. A
hand-written `~/.config/opencode/opencode.json` or `AGENTS.md` is kept next to
the symlink as `*.bak`. Then check, in any repo:

```bash
cd ~/code/some-project
bot run "Reply with the single word pong. Use no tools."
```

That should print `pong` within a minute over Tailscale. A warning that Ollama
is unreachable means Tailscale is down or MagicDNS is off; use
`OLLAMA_API_BASE=http://100.115.55.31:11434 bot`.

Aider stays installed where it was and `BOT_ENGINE=aider bot` keeps working,
but nothing updates it any more unless you run `BOT_INSTALL_AIDER=1 ./install.sh`.
A laptop with the nightly memory timer needs nothing extra: `memory-sync` finds
OpenCode on its own. Rerun `scripts/install-memory-timer` only if you want the
unit file's updated PATH line.

## Use

```bash
cd ~/code/some-project
bot                                   # interactive session (default: qwen3-coder:30b-262k, yolo on)
bot run "fix the failing tests and commit"   # one task, no UI, exits when done
bot -p "read src/app.py and tell me what it does"   # open the UI with a first prompt
bot --continue                        # resume the last session in this repo
bot --model ollama/qwen2.5-coder:7b-16k   # faster, weaker model for simple stuff
BOT_YOLO=0 bot                        # OpenCode asks before each edit and command
BOT_YOLO=2 bot                        # unattended edits, every shell command denied
BOT_PUSH_EVERY=5 bot                  # commit strays + push the branch every 5 min (default 10)
BOT_BRANCH=fix-login bot              # work on this branch (created off the default branch if new)
BOT_BRANCH=0 BOT_PUSH_EVERY=0 bot     # no branching, no pushing
BOT_GUI=1 bot                         # web UI in the browser instead of the terminal (see below)
BOT_ENGINE=aider bot                  # the old Aider session
```

In a git repo with an `origin` remote, `bot` fetches, starts a feature branch
`bot/YYYYMMDD-HHMM` off the default branch, and commits and pushes on a cadence.
See [Feature branch and push cadence](#feature-branch-and-push-cadence).

Inside the session OpenCode has its own commands: `/help`, `/models`, `/sessions`,
`/compact`, `/undo`, `/redo`. Type a task in plain words; the model reads the
files it needs, there is no `/add`.

Any other flag is passed straight to `opencode`, so `bot --session <id>` works.
`bot run ...` maps to `opencode run`, OpenCode's non-interactive mode.

### Yolo mode (`BOT_YOLO`)

The equivalent of Claude Code's `bypassPermissions`, and **the default** (`BOT_YOLO=1`):
`bot` exists for unattended runs, and in interactive mode a missed permission
prompt looks exactly like the model silently doing nothing. OpenCode has a real
permission system (allow / ask / deny rules per tool and resource), so yolo is
`--auto`: approve everything that is not explicitly denied.

| `BOT_YOLO` | OpenCode                                         | Shell commands |
|------------|--------------------------------------------------|----------------|
| `0`        | its own prompts for each edit and command        | asks first |
| unset / `1` | `--auto` (default)                              | run, unless they match a deny rule |
| `2`        | `--auto` plus a rule denying every shell command | never run |

**Deny rules.** `config/opencode/opencode.json` and `bot` both deny anything
that needs root or a password (`sudo`, `su`, `doas`, `pkexec`, `run0`), force
pushes, and edits to `MEMORY.md` (which has one writer, `scripts/memory-sync`).
`BOT_DENY` is a `|`-separated list of OpenCode shell patterns that replaces the
default list for one run: whole-command globs where `*` matches anything and a
trailing `*` also matches the bare command, e.g. `BOT_DENY='sudo *|rm -rf *|git push*'`.
(Under `BOT_ENGINE=aider` it is a Python regex instead.) A denied command shows
up in the session as `Permission denied: shell`; `AGENTS.md` tells the model to
print such commands for you to run yourself and continue.

The safety net is git, as before: the model commits its own finished work
(`AGENTS.md` asks it to, in small commits with a reason in the body), the
launcher sweeps anything uncommitted into `bot: checkpoint` commits, and the
branch is pushed, so an unattended run is a chain of small commits you can
inspect with `git log` and undo with `git revert`. There is no sandbox.

**Pushing to GitHub.** `bot` pushes the branch itself on a cadence (next
section); the model is told not to push. The push runs as you, in your shell,
so it needs the credentials your shell has. On each laptop: `gh auth login`
then `gh auth setup-git` (installs `gh` as git's credential helper for HTTPS
remotes).

### Feature branch and push cadence

OpenCode never pushes and never branches, and only commits when the model
decides to, so an unattended run could pile work onto whatever branch was
checked out and leave it on that laptop. When the working directory is a git
repo with an `origin` remote, `bot` does three things around the session:

1. **Fetches origin and finds its default branch** (`origin/HEAD`, else
   `main`/`master`).
2. **Opens a feature branch.** If the default branch (or a detached HEAD) is
   checked out, it creates `bot/YYYYMMDD-HHMM` from the default branch's tip:
   origin's tip, or the local one when that is ahead of origin, so unpushed
   local commits ride along. If you are already on some other branch it stays
   there: you chose it. The local default branch is fast-forwarded to origin
   while it is not checked out, so the next session starts from current code.
   If uncommitted changes would be clobbered by the switch, `bot` stops with
   an error instead of guessing.
3. **Commits and pushes on a cadence.** Every `BOT_PUSH_EVERY` minutes
   (default 10) and once more when the session exits, a background loop commits
   anything left uncommitted (files the model wrote but did not commit, your
   own edits) as a `bot: checkpoint` commit, then runs `git push -u origin <branch>`
   if the branch has commits origin lacks. At startup it also stages new files
   (`git add -A`). The loop writes to `.git/bot-push.log` in the repo rather
   than the terminal; the last line and the branch name are printed when `bot`
   exits, along with a `gh pr create` hint. Nothing opens a pull request for you.

| Variable          | Default   | Meaning |
|-------------------|-----------|---------|
| `BOT_BRANCH`      | unset     | unset: auto `bot/YYYYMMDD-HHMM` when on the default branch, else stay. `name`: switch to/create that branch. `0`: never touch branches. |
| `BOT_PUSH_EVERY`  | `10`      | Minutes between checkpoint commit + push. `0` disables the loop and the exit-time push (branching still happens unless `BOT_BRANCH=0`). |

Details worth knowing:

- Pushes run with `GIT_TERMINAL_PROMPT=0` and `ssh -o BatchMode=yes`, so a
  missing credential helper (HTTPS) or a passphrase-locked key with no
  `ssh-agent` (SSH) fails the push, logged and retried next tick, instead of
  hanging the loop on a hidden prompt.
- The model knows about all this from `config/opencode/AGENTS.md`: it may
  commit, it must not push or switch branches, and asked to "save and push" it
  should say pushes are automatic and carry on.
- Checkpoint commits use `--no-verify`, and `git add -A` stages new files too.
  Keep secrets in `.gitignore`.
- A checkpoint can land between the model's `git add` and `git commit` for the
  same files; the model then sees "nothing to commit". The edit is already in
  the checkpoint commit, nothing is lost.
- Not in a git repo, or no `origin` remote: none of this runs and `bot`
  `exec`s OpenCode directly.

## Web UI (`BOT_GUI`)

OpenCode's web app is served by the same server that drives the terminal
client. `BOT_GUI=1 bot` runs that server (`opencode serve`) in the foreground
instead of the terminal UI: same model, endpoint, deny rules and instructions,
same feature branch and push loop around it, with this directory as the
project (the UI can open others too).

```bash
cd ~/code/some-project
BOT_GUI=1 bot                              # then open the printed link from a tailnet device
BOT_GUI=1 BOT_GUI_PORT=9000 bot            # another port (one server per port)
BOT_GUI=1 BOT_GUI_BIND=0.0.0.0 bot         # also reachable from the home LAN, not just the tailnet
BOT_GUI=1 BOT_GUI_PASSWORD=secret bot      # fixed password instead of a generated one
```

`bot` prints three lines once the server answers: the address, a **one-time
sign-in link** (`/auth/connect/<code>`, valid 5 minutes, sets a browser cookie
that lasts), and the **server password** for later sign-ins (the web app's
connect screen, or `?password=...` on the URL). Unlike Aider's page, **there is
a login**: the API answers 401 without the password. It still binds to this
machine's Tailscale address by default; `BOT_GUI_BIND=0.0.0.0` opens it to
every network the machine is on. Never forward the port from the internet.
Ctrl-C in the terminal stops it and runs the final checkpoint and push.

Yolo in the browser: `--auto` is a flag of the terminal client and does not
reach web sessions, so under `BOT_YOLO=1`/`2` the server config gets an
allow-everything rule first and the deny rules after it (last match wins), which
`/api/config` shows and a scripted run confirmed (2026-12-21: `ls` ran without a
prompt, `sudo true` was denied). `BOT_YOLO=0` leaves every edit and command to
be approved in the browser.

## Configuration

- **Endpoint** (default `http://nathan-legion:11434`):
  ```bash
  OLLAMA_API_BASE=http://100.115.55.31:11434 bot   # use the tailnet IP if no MagicDNS
  ```
  `bot` passes it to OpenCode as the provider's `baseURL` (`<endpoint>/v1`,
  Ollama's OpenAI-compatible API) through `OPENCODE_CONFIG_CONTENT`, a JSON
  overlay OpenCode merges over its config files. The same overlay carries the
  model and the deny rules, which is how one config file serves every laptop.
- **Default model**: `export BOT_MODEL=ollama/qwen2.5-coder:7b-16k` (the old
  `ollama_chat/` spelling is accepted too). `bot` checks the tag exists on the
  server before launching: OpenCode offers every tag Ollama has, and an unknown
  name does not fail, it silently falls back to the first tag in the list,
  `qwen2.5-coder:1.5b`, which produces word salad on this server (seen 2026-12-21).
- **Context size**: `qwen3-coder:30b` runs at **262,144 tokens**, the model's
  architectural maximum, baked into the `-262k` tag (below). OpenCode sends no
  `num_ctx`, so the server's value is the one that applies; the `limit.context`
  in `config/opencode/opencode.json` only tells OpenCode when to compact. Keep
  the two equal.
- **Instructions the model always sees**: `~/.config/opencode/AGENTS.md` (this
  repo's `config/opencode/AGENTS.md`), then the repo's own `AGENTS.md` (or
  `CLAUDE.md` where there is no `AGENTS.md`), plus `CONVENTIONS.md` and
  `MEMORY.md` when the project has them (the `instructions` list in the config).
- **Sessions** persist in `~/.local/share/opencode/`; `bot --continue` resumes
  the last one in this repo. OpenCode compacts the conversation itself when the
  window fills (`compaction` in the config if the defaults need tuning).
- **Standalone server**: `bot` always passes `--standalone`, a private server per
  session, because OpenCode's background service keeps the environment of the
  first session that started it and would ignore later `OLLAMA_API_BASE`,
  model or `BOT_YOLO` changes.
- **Update checks and sharing are off** (`autoupdate: false`, `share: disabled`):
  the only network the client touches is the Ollama endpoint. Updates come from
  `scripts/update-all`.

## Network: what a session actually talks to

The experiment requires the model to be self-hosted and the agent to stay
offline apart from it. Measured on 2026-12-21 with `tcpdump` (DNS questions and
every outbound TCP connection, host-wide) plus per-process socket polling,
during one-shot `bot run` sessions on nathan-legion:

| Destination | What | Status |
|---|---|---|
| Ollama host, port 11434 | the model | expected |
| loopback | OpenCode's own client/server | expected |
| `models.opencode.ai` (Cloudflare), one HTTPS GET | OpenCode's model catalogue, refreshed when its cache is stale | **disabled** by `bot` via `OPENCODE_DISABLE_MODELS_FETCH=1`; Ollama tags come from `/api/tags`, and a session with no catalogue cached at all was verified to work |
| opencode.ai update check | autoupdate | off (`autoupdate: false` in config and `OPENCODE_DISABLE_AUTOUPDATE=1` from `bot`) |
| share links | `share: "disabled"` in config | off |

Things that DO reach out, once, and are not part of a session: `install.sh`
downloads the OpenCode installer from opencode.ai, and OpenCode's first run
downloads ripgrep and its pty helper from GitHub into `~/.cache/opencode/bin`.
`update-all` is the only other thing that talks to the internet, on purpose.

Two more things the audit turned up, both fixed on 2026-12-21:

- **The plain `opencode` CLI starts a background service.** Commands such as
  `opencode models` spawn `opencode serve --service` on port 49374, which
  outlives the command, fetches the catalogue and keeps a TLS connection to
  Cloudflare open. `bot` never uses that service (`--standalone` for terminal
  sessions, a private `serve` for the web UI). If you have run bare `opencode`
  commands, `opencode service stop` ends it.
- **The Aider engine had analytics ON.** Aider's one-time opt-in prompt was
  answered by `--yes-always`, so every Aider session since reported to PostHog;
  Aider also checked PyPI for updates, litellm fetched its price table from
  GitHub, and the Streamlit web chat sent usage stats. `BOT_ENGINE=aider` now
  passes `--no-analytics --no-check-update` and sets
  `LITELLM_LOCAL_MODEL_COST_MAP=True` and
  `STREAMLIT_BROWSER_GATHER_USAGE_STATS=false`. To make the analytics choice
  permanent outside `bot` too, run `aider --analytics-disable` once.

Verify it yourself on any laptop with the bundled watcher, in a second
terminal while `bot` runs:

```
bot-netwatch            # until Ctrl-C
bot-netwatch 600        # for ten minutes
```

It prints every DNS name looked up, every outbound connection (classed `local`
or `SUSPECT`), and a per-process table so you can tell the agent's own
connections from, say, a browser tab or the OS update check. With passwordless
`sudo` it uses tcpdump and catches connections shorter than a second; without,
it falls back to polling sockets and says so.

## Why OpenCode, not Aider (2026-12-21)

Aider is a pair programmer: one prompt, one reply with edit blocks, apply,
commit. It has no tool loop. It will suggest a shell command and, under the
yolo shim, run it once, but it never sees the result and decides what to do
next; it waits for a human. Everything in `bot` and `aider_yolo.py` that tried
to make it act on its own was fighting that design, and the author keeps it
non-agentic on purpose.

The thing that justified Aider, "local models can't tool-call", stopped being
true for `qwen3-coder:30b` (the Claude Code smoke test of 2026-12-07 showed the
loop working). What was missing was a self-hosted client with that loop.
OpenCode is that: MIT licensed, no account, discovers Ollama models, and its
tool loop, permissions and compaction are already built. Claude Code against
Ollama's Anthropic-compatible API also works, but the client is closed and
phones home for updates and telemetry, which rules it out for an experiment
that must stay self-hosted.

First test, 2026-12-21, scratch repo with two bugs and a failing `unittest`,
`bot run` with the 30b on this box: it listed the files, read both, ran the
tests, made one correct edit, re-ran, committed with a sensible message, and
verified. 1 min 51 s wall clock, about 13 tool calls, no human input. Expect
more waiting than Aider per turn (every turn carries OpenCode's system prompt
and tool schemas) and more mistakes late in long sessions; that is the
experiment. If it turns out worse than Aider, `BOT_ENGINE=aider bot` is the
old session, unchanged.

## The `-262k` model tag

`qwen3-coder:30b-262k` is `qwen3-coder:30b` with `PARAMETER num_ctx 262144` baked
in via `config/ollama/qwen3-coder-30b-262k.Modelfile`. Same blobs, no extra disk.
Two reasons:

1. **The server is authoritative.** A client that sends no `num_ctx` (OpenCode through
   the OpenAI-compatible API, ferguson-assistant, plain `curl`) gets the full window
   instead of Ollama's default. Aider still sends `num_ctx`; the values agree.
2. **One resident load.** Ollama's scheduler treats two tags of the same weights as two
   models, so `bot` on one tag and another client on the other would evict each other.
   Everything should use `-262k`.

Recreate it on nathan-legion after an `ollama pull qwen3-coder:30b`:

```bash
ollama create qwen3-coder:30b-262k -f config/ollama/qwen3-coder-30b-262k.Modelfile
```

## nathan-legion is dedicated to `bot` (2026-12-07)

ferguson-assistant will not run on this box, so the server is tuned for one
user, one model, always warm:

- `OLLAMA_KEEP_ALIVE=-1` and `OLLAMA_MAX_LOADED_MODELS=1`: the 30b never unloads
  and nothing can evict it, so its KV prefix cache stays warm between sessions.
- `ollama-preload.service` loads the 30b at boot and after every Ollama restart
  (`PartOf=ollama.service`), so the first turn after a reboot is not a 1-2 min wait.
- The desktop is off (`multi-user.target`); KRDP is started on demand.
- tuned `throughput-performance`, performance governor. The 30b's 21 GiB of
  weights in RAM are processed on the CPU, so generation speed is memory
  bandwidth bound; there is nothing left to tune there.
- `bot` history budget raised to 131,072.

Considered and rejected: KV cache at q8_0 instead of q4_0 would double the cache
to 12 GiB and not fit; the needle test at 167K passed on q4_0, so there is no
quality reason to pay for it. Reference copies of the server units are in
`config/systemd/`. Note for systemd drop-ins: `Environment=` lines must not carry
trailing `# comments`; systemd parses the words as extra (invalid) assignments.

## Server-side prerequisites on nathan-legion

The 262,144 window only fits because the KV cache is quantized. These live in
`/etc/systemd/system/ollama.service.d/override.conf` on nathan-legion and are
**not** settable from this repo:

```ini
Environment="OLLAMA_FLASH_ATTENTION=1"   # prerequisite for KV cache quantization
Environment="OLLAMA_KV_CACHE_TYPE=q4_0"
```

The full file, including the keep-alive and single-slot settings, is reproduced in
`config/systemd/ollama.service.d/override.conf`.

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
> completes it. Both clients stream, which keeps the socket busy during generation, but
> the silent prefill window is still a real risk on flaky links.

### Ollama must start after the NVIDIA module exists

On the first boot after a kernel upgrade, akmods rebuilds `nvidia-kmod` for about
40 s. Ollama's stock unit only orders itself after the network, so on 2026-12-07 it
started mid-rebuild, found no GPU, and served the 30b **CPU-only** for the rest
of the day with no error anywhere: prefill fell from ~450 to ~4 tok/s and every
Claude Code request timed out. A drop-in now orders Ollama after `akmods.service`
and waits up to 2 min for `nvidia-smi` to answer; the reference copy is
`config/systemd/ollama.service.d/10-after-akmods.conf`. `scripts/token-thresholds`
flags a resident model with 0 GiB VRAM, which is the symptom. Fix on the spot:
`sudo systemctl restart ollama`.

## Updating the box: `scripts/update-all`

One command for everything, in the right order, with a reboot verdict at the end:

```bash
scripts/update-all                      # dnf, flatpak, firmware, agent (opencode, aider if present), ollama, models
scripts/update-all --skip-models        # metered connection
scripts/update-all --only ollama,models # just the LLM stack
scripts/update-all --dry-run            # show what would run
```

Why a script instead of Discover plus `ollama pull`:

- **The NVIDIA driver trap.** A driver upgrade leaves the old kernel module
  loaded under new userspace libraries. `dnf needs-restarting` says no reboot is
  needed, but `nvidia-smi` fails with "Driver/library version mismatch" and
  Ollama will come back CPU-only if it restarts before the reboot (seen
  2026-12-09). The summary compares `/sys/module/nvidia/version` with the
  installed `xorg-x11-drv-nvidia` and says REBOOT NEEDED when they differ.
- **Derived tags go stale.** `qwen3-coder:30b-262k` shares blobs with
  `qwen3-coder:30b`; after a pull of the base it still points at the old weights
  until `ollama create` runs again. The script rebuilds any tag listed in its
  `DERIVED` table whose base digest changed, then restarts `ollama-preload` so
  the new weights are what is resident. Add a line to `DERIVED` for every new
  Modelfile in `config/ollama/`.
- **OpenCode is not an RPM either.** `install.sh` puts the binary in
  `~/.opencode/bin` and its own update check is off, so the `agent` step runs
  `opencode upgrade` (and `uv tool upgrade aider-chat` where Aider is still
  installed). The config is a symlink into this repo; `git pull` updates it.
- **Ollama is not an RPM.** It was installed with the official installer into
  `/usr/local/bin`, so nothing else updates it. The script compares the running
  version with the latest GitHub release and reruns the installer only when
  they differ. The installer restarts `ollama.service`; our drop-ins survive and
  the preload reloads the 30b, so expect a 1-2 minute cold load.

Output is also appended to `~/.local/state/fergusonllmbot/update-all.log`.

## Memory and compaction

Neither OpenCode nor Aider has a memory feature, and Ollama is a stateless
inference server. What follows is built from the parts that do exist.

**Compaction is built in.** OpenCode summarizes the conversation when the
window fills, using `limit.context` from `config/opencode/opencode.json` to know
where that is; `/compact` does it on demand. (Aider's compaction was mis-tuned:
an 8K hard ceiling, see the Aider section.)

**Memory is a file plus a convention.** Every session loads the project's
`CONVENTIONS.md` and `MEMORY.md` when they exist (the `instructions` list in the
OpenCode config; `--read` under Aider), and an edit-deny rule keeps `MEMORY.md`
read-only, so a coding session cannot quietly rewrite its own memory. The single
writer is:

```bash
scripts/memory-sync [REPO]        # fold new commits into that repo's MEMORY.md
MEMORY_DRY_RUN=1 scripts/memory-sync   # print the prompt, call nothing
```

It no-ops when nothing has landed since its last run (marker in
`.git/fergusonllmbot-memory-marker`) and runs `opencode run` (`BOT_ENGINE=aider`
for the old Aider run) in a temp-dir sandbox that holds only `MEMORY.md`, with
the shell denied, so the change lands in the working tree for you to review.

The prompt feeds commit **bodies**, not just subjects, and tells the model that
anything reconstructible from the diff or subject does not belong: an entry must
name a decision *and* its reason, and "no change" is the expected outcome of most
runs. The first months of output were changelog restatements ("Implemented X"),
which is what git log is for. Reasoning only reaches MEMORY.md if it is in the
commit message, so write it there.

**Cadence is external**, since neither tool schedules anything:

```bash
scripts/install-memory-timer          # systemd user timer, nightly 02:30
scripts/install-memory-timer --uninstall
```

The repo list is per-machine and **not** in git — x1carbon has `~/src/demiourgos`,
nathan-legion does not — so each box declares its own in
`~/.config/fergusonllmbot/memory-repos`. The installer seeds it from `~/src/*`,
enables linger (user timers otherwise die at logout), and points at
`localhost:11434` when installed on nathan-legion itself. `Persistent=true` means
a laptop that was asleep at 02:30 runs at next wake instead of skipping the day.

## Aider engine (`BOT_ENGINE=aider`)

Everything below applies only to the fallback engine. `BOT_INSTALL_AIDER=1
./install.sh` installs it; `BOT_ENGINE=aider bot` runs the pre-2026-12-21
session unchanged: `config/aider.model.settings.yml`, the `whole` edit format,
`aider_yolo.py`, `--read` pinning, Aider's Streamlit `BOT_GUI`, `BOT_ADD_ALL`,
`BOT_MAP_TOKENS` and `BOT_HISTORY_TOKENS`. `scripts/token-thresholds` reads Aider's files and is
Aider-only too.

### Aider yolo mode

Aider has no permission system; it has confirmation prompts, and `--yes-always`
answers every one of them "yes" except "Run shell command?", the one prompt
flagged `explicit_yes_required`, which it answers **"no"** silently. So a
`BOT_YOLO=1` session that proposed `git push` or `pytest` looked like it ran it
and never did (2026-12-12). `bot` launches Aider through `aider_yolo.py` (on the
Python of Aider's own uv tool env), which answers that prompt "yes" and refuses
only commands matching `BOT_DENY` as a Python regex (default: `sudo|su|doas|pkexec|run0`).
`BOT_YOLO=2` adds `--no-suggest-shell-commands`. Aider auto-commits every edit
it makes, with its own message.

### Aider edit format and conventions

- **Edit format is `whole`, not `diff`, for the 30b (2026-12-17).** Under
  `diff` (SEARCH/REPLACE blocks) the 30b answered a request for a new file with
  the filename and a plain fenced block, which the diff coder cannot apply, and
  Aider said nothing. `whole` is the format the model produces on its own.
- The model does not know what the launcher does. Asked to "save, commit and
  push", the 30b decided it was "in a chat interface without repository
  access" and wrote files "as if". `bot` pins `config/CONVENTIONS.md` into every
  Aider session: it tells the model it has the repo via Aider, that it cannot
  run commands, and that commits and pushes are automatic.
- Aider's `/undo` only undoes Aider's own commits; after a checkpoint commit use
  `git revert`/`git reset`. A checkpoint between Aider's `git add` and
  `git commit` makes Aider report "Unable to commit"; nothing is lost.
- `--max-chat-history-tokens 131072` (`BOT_HISTORY_TOKENS`): Aider's own ceiling
  is 8192, computed as `min(max(max_input_tokens / 16, 1024), 8192)`, so the big
  window never reached the conversation and every compaction was a full 30b
  inference (weak model == main model).
- Repo map 16,384 tokens (`BOT_MAP_TOKENS`; Aider's default is 1,024, sized for
  8K-context models). `BOT_ADD_ALL=1` runs `/add .` at launch instead.

### Web chat (`BOT_GUI` under Aider)

Aider ships a browser version of itself (a Streamlit page). `BOT_ENGINE=aider
BOT_GUI=1 bot` runs the same session there: same model and settings, same pinned
files, same yolo shim, same feature branch and push loop. Needs the
`aider-chat[browser]` extra (`BOT_INSTALL_AIDER=1 ./install.sh`) and a git repo.
`BOT_GUI_PORT` (default 8591) and `BOT_GUI_BIND` (default: this machine's
Tailscale address) as before. **There is no login**: anyone who can reach the
port can edit that repo as you and, under yolo, run commands as you. Never
forward the port from the internet. Known limits (2026-12-17): a reply shows as
an empty bubble until the first token arrives; shell commands run only under
the `diff` edit format and print in the terminal that started `bot`.

### Output cap

`max_tokens` (settings) and `max_output_tokens` (metadata) are **16,384**, raised from
8,192 on 2026-12-07 after a `bot` reply hit the cap mid-diff:

```
Output tokens: ~7,228 of 8,192 -- possibly exceeded output limit!
```

The input budget dropped by the same 8,192 to 245,760; the invariant
`max_input_tokens + max_output_tokens == num_ctx` still holds.

**Replies now roll over the cap instead of failing.** Aider can resume a truncated
reply, but only if the model's metadata says `supports_assistant_prefill: true`,
which is unset for Ollama models by default. With it set (as it now is for the 30b
and 7b in `config/aider.model.metadata.json`), a reply that hits `max_tokens` is
sent back as the opening of the assistant turn and the model continues from where
it stopped; Aider announces this at startup as "infinite output". Ollama's renderer
leaves a trailing assistant message open, and the continuation reuses the KV prefix,
so each extra round costs ~1 token of prefill. Verified 2026-12-07 with a 40-token
cap: four chained requests of 40 + 40 + 40 + 17 tokens produced one coherent reply.

The cap is therefore a chunk size, not a wall. It still matters for one case: output
that keeps growing on a small task means the model is looping (repeating itself), and
infinite output will let it loop until the context fills. If a reply is visibly
repeating, `Ctrl-C`, `/clear`, and ask for less in one message.

### `~/.aider.conf.yml` can silently override all of this

Keys in Aider's home config are CLI-level and **beat the model-settings file**.
`bot` overrides some explicitly, but any other key there still applies to every
`bot` session. A stale `weak-model: qwen2.5-coder:1.5b` from an old 32K setup sat
there for months, loading the 1.5b on every commit message and evicting the 30b,
exactly the failure the weak == main choice exists to prevent. `scripts/token-thresholds`
now reports such keys. On nathan-legion the home model files are symlinks into
`config/`, so bare `aider` and `bot` agree; do the same on each laptop:

```bash
ln -sf ~/.fergusonllmbot/config/aider.model.settings.yml  ~/.aider.model.settings.yml
ln -sf ~/.fergusonllmbot/config/aider.model.metadata.json ~/.aider.model.metadata.json
```

### Diagnosing token limits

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

### Alternative harness: Claude Code against Ollama (tested 2026-12-07)

Kept for the record; superseded by OpenCode on 2026-12-21. Claude Code's client
is closed and phones home for updates and telemetry even with a local base URL,
so it does not fit a self-hosted setup.

Ollama 0.30 serves the Anthropic Messages API, so Claude Code itself runs against
the local model, no Aider in the loop:

```bash
ANTHROPIC_BASE_URL=http://nathan-legion:11434 ANTHROPIC_AUTH_TOKEN=ollama \
  claude --model qwen3-coder:30b-262k
```

Smoke test, one-file bug fix with the edit tool, GPU active, warm model:

| | |
|---|---|
| result | correct fix, correct one-line summary |
| wall time | 2 min 48 s |
| round trips | 7, all 200 |
| prefill (cached prefix) | 50–135 tok/s on the delta |
| generation | ~5 tok/s (this config, 4.47 GiB VRAM + 21.6 GiB RAM) |

So the tool-calling loop works on `qwen3-coder:30b`; the "local models can't
tool-call" premise that justified Aider's diff format no longer holds for this
model. Trade-offs not yet measured: multi-file edits, long sessions, and how
Claude Code's ~10K-token system prompt behaves at the generation speeds above.
Claude Code also does not recognize the model id and assumes a 1M window; set it
per <https://code.claude.com/docs/en/model-config> before relying on compaction.
Use the `-262k` tag: the bare tag loads at Ollama's 4096 default, which was
observed when Claude Code sent no context size.

## Models available on nathan-legion

| Model | Notes | ~tok/s |
|---|---|---|
| `qwen3-coder:30b-262k` | agentic / tool-use (default), 262K context baked into the tag | ~24 short ctx / ~7 at 64K |
| `qwen3-coder:30b` | same weights, Ollama default num_ctx (2048). Do not use directly. | — |
| `qwen2.5-coder:7b-16k` | `qwen2.5-coder:7b` with 16K context baked in; fully on GPU, snappy, weak at tool use | ~40 |
| `qwen2.5-coder:7b` | same weights, Ollama default num_ctx. Use `-16k`. | ~40 |
| `qwen2.5-coder:1.5b` | **incoherent on this server** (2026-12-07), likely the q4_0 KV cache; no longer used as a weak model | ~145 |
| `nomic-embed-text` | embeddings | — |

> Local models are not Claude. Expect slower, less polished results than Claude Code,
> and expect tool-call mistakes to grow with context. `qwen3-coder:30b` is the only
> one of these worth running agentically.

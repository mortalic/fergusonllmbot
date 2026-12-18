# fergusonllmbot

A Claude-Code-style terminal coding agent that runs on any of my laptops and talks
to the **Ollama** instance on `nathan-legion` over **Tailscale**.

It's a thin wrapper around [Aider](https://aider.chat) (chosen for its reliability
with local models — it constrains the model to diff-based edits) pointed at the
`qwen3-coder:30b-262k` agentic coding model (a tag of `qwen3-coder:30b` with the
262K context baked in, see below).

## How it works

```
  laptop (bot -> aider)  ──HTTP over Tailscale──►  nathan-legion : 11434 (Ollama)
                                                     qwen3-coder:30b-262k  (agentic)
                                                     qwen2.5-coder:7b / 1.5b
```

- `bot` — launcher: sets the Ollama endpoint + model, then runs `aider` in your cwd.
- `config/aider.model.settings.yml` — per-model settings (notably `num_ctx`).
- `config/ollama/*.Modelfile` — the `-262k` and `-16k` model tags; make the server authoritative for context.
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
bot                                   # start the agent (default: qwen3-coder:30b-262k, yolo on)
bot src/app.py src/util.py            # start with files in the chat
bot --model ollama_chat/qwen2.5-coder:7b   # faster model for simple stuff (not -m: in Aider that is --message)
BOT_YOLO=0 bot                        # interactive: Aider asks before file adds/creates and commands
BOT_YOLO=2 bot                        # unattended edits, but never run shell commands
BOT_PUSH_EVERY=5 bot                  # commit strays + push the branch every 5 min (default 10)
BOT_BRANCH=fix-login bot              # work on this branch (created off the default branch if new)
BOT_BRANCH=0 BOT_PUSH_EVERY=0 bot     # old behaviour: no branching, no pushing
BOT_ADD_ALL=1 bot                     # `/add .` at launch: every tracked file in the chat
BOT_GUI=1 bot                         # web chat in the browser instead of the terminal (see below)
```

In a git repo with an `origin` remote, `bot` fetches, starts a feature branch
`bot/YYYYMMDD-HHMM` off the default branch, and commits and pushes on a cadence.
See [Feature branch and push cadence](#feature-branch-and-push-cadence).

Inside the session: `/add <file>`, `/drop`, `/model <name>`, `/run <cmd>`, `/undo`, `/help`.

Any other flag is passed straight through to Aider, so `bot --yes-always` also works.

### Yolo mode (`BOT_YOLO`)

The equivalent of `copilot --yolo` or Claude Code's `bypassPermissions`, and
**the default since 2026-12-17** (`BOT_YOLO=1`). `bot` exists for unattended
runs, and in interactive mode a missed "Create new file?" prompt looks exactly
like the model silently doing nothing. Set `BOT_YOLO=0` for the prompts.
Aider has no permission system to bypass; it has confirmation prompts, and
`--yes-always` answers every one of them "yes": adding files the model asks
for, creating new files, and **running the shell commands the model suggests**.

| `BOT_YOLO` | Aider flags                                 | Runs model's shell commands |
|------------|---------------------------------------------|-----------------------------|
| `0`        | none (interactive)                          | asks first                  |
| unset / `1` | `--yes-always`, via `aider_yolo.py` (default) | yes, unless it matches `BOT_DENY` |
| `2`        | `--yes-always --no-suggest-shell-commands`  | never offered               |

**Why `aider_yolo.py` exists (2026-12-12).** `--yes-always` on its own does *not*
run shell commands. "Run shell command?" is the one Aider prompt flagged
`explicit_yes_required`, and `io.confirm_ask` answers it **"no"** under
`--yes-always`, printing nothing. So a `BOT_YOLO=1` session that proposed
`git push` or `pytest` looked like it ran it and never did. `bot` now launches
Aider through `aider_yolo.py` (on the Python of Aider's own uv tool env, nothing
to install), which answers that prompt "yes" and refuses only commands matching
`BOT_DENY`. The default denies anything that needs root or a password:
`sudo`, `su`, `doas`, `pkexec`, `run0`. A refused block is printed with
`BOT_DENY` in the message; run it yourself. Override with a Python regex, e.g.
`BOT_DENY='sudo|rm -rf|git push --force'`, or `BOT_DENY=''` to refuse nothing.
Command output is added to the chat (Aider's own yes-always behaviour), so the
model sees test results and push errors and can iterate.

The safety net is git: Aider auto-commits every edit it makes, so an
unattended run is a chain of small commits you can inspect with `git log` and
undo with `git revert` or `/undo`. There is no sandbox. Use `2` on a repo with
a test suite you do not want run blindly; use `1` when you want the model to
run tests and iterate on its own.

**Pushing to GitHub.** `bot` pushes the branch itself on a cadence (next
section), and the model's own `git push` under `BOT_YOLO=1` works too. Either way
the push runs as you, in your shell, so it needs the credentials your shell has.
On each laptop: `gh auth login` then `gh auth setup-git` (installs `gh` as
git's credential helper for HTTPS remotes). In an interactive session you can
also push yourself without leaving Aider: `/git push`, or `/run git push`.

### Feature branch and push cadence

Aider auto-commits every edit it makes but never pushes and never branches, so
an unattended run used to pile commits onto whatever branch was checked out,
and they existed only on that laptop until someone remembered to push. When the
working directory is a git repo with an `origin` remote, `bot` now does three
things around the Aider session:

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
   (default 10) and once more when Aider exits, a background loop commits
   anything Aider left uncommitted (files written by the model's shell
   commands under `BOT_YOLO`, your own edits) as a `bot: checkpoint` commit,
   then runs `git push -u origin <branch>` if the branch has commits origin
   lacks. At startup it also stages new files (`git add -A`, your `/git add .`)
   so Aider counts them as tracked from the first turn: in the repo map, in
   `/add .`, and in its own dirty commits. The loop writes to `.git/bot-push.log` in the repo rather than the
   terminal, so it cannot garble Aider's prompt; the last line and the branch
   name are printed when `bot` exits, along with a `gh pr create` hint.
   Nothing opens a pull request for you.

| Variable          | Default   | Meaning |
|-------------------|-----------|---------|
| `BOT_BRANCH`      | unset     | unset: auto `bot/YYYYMMDD-HHMM` when on the default branch, else stay. `name`: switch to/create that branch. `0`: never touch branches. |
| `BOT_PUSH_EVERY`  | `10`      | Minutes between checkpoint commit + push. `0` disables the loop and the exit-time push (branching still happens unless `BOT_BRANCH=0`). |

Details worth knowing:

- Pushes run with `GIT_TERMINAL_PROMPT=0` and `ssh -o BatchMode=yes`, so a
  missing credential helper (HTTPS) or a passphrase-locked key with no
  `ssh-agent` (SSH) fails the push, logged and retried next tick, instead of
  hanging the loop on a hidden prompt.
- **Edit format is `whole`, not `diff`, for the 30b (2026-12-17).** Under
  `diff` (SEARCH/REPLACE blocks) the 30b answered a request for a new file with
  the filename and a plain fenced block, which the diff coder cannot apply, and
  Aider said nothing. The file never appeared, locally or on origin, and the
  session looked like "it refuses to write files". It did this with a clean
  prompt too. `whole` is the format the model produces on its own, and it
  applied a new file and an edit to an existing file first time. Set in
  `config/aider.model.settings.yml`; `--edit-format diff` on the command line
  still overrides it if you want to experiment.
- The model does not know any of this exists on its own. Asked to "save,
  commit and push", the 30b decided it was "in a chat interface without
  repository access" and wrote files "as if", in prose Aider cannot apply, so
  nothing landed (2026-12-17). `bot` therefore pins `config/CONVENTIONS.md`
  from this repo into every session: it tells the model it has the repo via
  Aider, that only SEARCH/REPLACE blocks create files, and that commits and
  pushes are automatic. A project's own `CONVENTIONS.md` is pinned as well.
  Still: ask it for edits, not for commits.
- Checkpoint commits use `--no-verify`, as Aider's own commits do by default,
  and `git add -A` stages new files too. Keep secrets in `.gitignore`.
- Aider's `/undo` only undoes Aider's own commits. After a checkpoint commit,
  use `git revert`/`git reset` directly.
- A checkpoint can land between Aider's `git add` and `git commit` for the same
  files. Aider then reports "Unable to commit"; the edit is already in the
  checkpoint commit, nothing is lost.
- Not in a git repo, or no `origin` remote: none of this runs and `bot`
  `exec`s Aider as before.

## Web chat (`BOT_GUI`)

Aider ships a browser version of itself (a Streamlit page). `BOT_GUI=1 bot` runs
the same session there instead of the terminal: same model and settings, same
pinned files, same yolo shim, same feature branch and push loop. It edits the
repo in the directory where you started it, and Aider's GUI requires a git repo.

```bash
cd ~/code/some-project
BOT_GUI=1 bot                              # then open http://<this-host>:8591 from the tailnet
BOT_GUI=1 BOT_GUI_PORT=9000 bot            # another port (one session per port)
BOT_GUI=1 BOT_GUI_BIND=0.0.0.0 bot         # also reachable from the home LAN, not just the tailnet
```

Ctrl-C in the terminal stops it. `install.sh` installs the `aider-chat[browser]`
extra it needs; on a laptop installed before 2026-12-17, rerun `install.sh`.

**There is no login.** Anyone who can reach the port can edit that repo as you,
and with the default `BOT_YOLO=1` run commands as you. That is why it binds to
this machine's Tailscale address by default: only tailnet devices can connect.
`BOT_GUI_BIND=0.0.0.0` opens it to every network the machine is on. Never
forward the port from the internet.

Known limits of Aider's GUI (verified 2026-12-17): it is labelled experimental;
a reply shows as an empty bubble until the first token arrives, and with the 30b
that can be minutes if another session holds the model slot; shell commands the
model proposes run only under the `diff` edit format and print their output in
the terminal that started `bot`, not on the page.

## Configuration

- **Endpoint** (default `http://nathan-legion:11434`):
  ```bash
  OLLAMA_API_BASE=http://100.115.55.31:11434 bot   # use the tailnet IP if no MagicDNS
  ```
- **Default model**: `export BOT_MODEL=ollama_chat/qwen2.5-coder:7b`
- **Repo map budget** (default 16,384 tokens, override with `BOT_MAP_TOKENS`):
  Aider never shows the model the whole working tree. It shows a *repo map*, a
  tree-sitter summary of every tracked file ranked by relevance, and the model
  asks for the files it wants in full (auto-approved under `BOT_YOLO`). Aider's
  own default map is 1,024 tokens, sized for 8K-context models; against our
  245K input budget that is under half a percent of the window, so the model
  saw only a sliver of a mid-size repo and did not know what to ask for. 16K is
  a near-complete map of a small-to-medium repo and is what makes `bot` behave
  most like Claude Code "seeing the folder". Each map refresh (a file changed)
  re-prefills everything after it in the prompt, so very large values cost
  time per turn. `BOT_MAP_TOKENS=0` disables the map; `/add .` in a session
  puts every tracked file in the chat instead (fits up to ~1 MB of source).
- **Everything in the chat** (`BOT_ADD_ALL=1`, or `export` it to make it the
  default): runs `/add .` at launch through Aider's `--load`, so the model has
  every tracked file in full from the first turn and never has to ask. Right
  for small repos; on a large one it eats the context budget and every turn
  re-prefills it. Files staged at startup are included.
- **Context size**: `qwen3-coder:30b` runs at **262,144 tokens — the model's full
  architectural maximum**. Two files must move together (see below):
  `num_ctx` in `config/aider.model.settings.yml` and `max_input_tokens` in
  `config/aider.model.metadata.json`, where
  `max_input_tokens + max_output_tokens == num_ctx`.

## The `-262k` model tag

`qwen3-coder:30b-262k` is `qwen3-coder:30b` with `PARAMETER num_ctx 262144` baked
in via `config/ollama/qwen3-coder-30b-262k.Modelfile`. Same blobs, no extra disk.
Two reasons:

1. **The server is authoritative.** A client that sends no `num_ctx` (ferguson-assistant,
   Claude Code through Ollama's Anthropic-compatible API, plain `curl`) gets the full
   window instead of Ollama's 2048 default. Aider still sends `num_ctx`; the values agree.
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
> completes it. Aider streams, which keeps the socket busy during generation, but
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
scripts/update-all                      # dnf, flatpak, firmware, aider, ollama, models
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
- **Ollama is not an RPM.** It was installed with the official installer into
  `/usr/local/bin`, so nothing else updates it. The script compares the running
  version with the latest GitHub release and reruns the installer only when
  they differ. The installer restarts `ollama.service`; our drop-ins survive and
  the preload reloads the 30b, so expect a 1-2 minute cold load.

Output is also appended to `~/.local/state/fergusonllmbot/update-all.log`.

## Memory and compaction

Aider has **no memory feature and no scheduler**, and Ollama is a stateless
inference server. What follows is built from the parts that do exist.

**Compaction is built in — but was mis-tuned.** Aider summarizes chat history
once it exceeds `max_chat_history_tokens`, which it computes as
`min(max(max_input_tokens / 16, 1024), 8192)`. That `8192` is a hard ceiling, so
even with a 245,760-token budget it compacted at 8K and the big window never
reached the conversation. Worse, the summarizer is
`ChatSummary([weak_model, main_model])` and we set weak == main, so every
compaction was a full 30b inference. `bot` now passes
`--max-chat-history-tokens 131072` (override with `BOT_HISTORY_TOKENS`), which is
both smarter (real history instead of a lossy summary) and faster (fewer stalls).

**Memory is a file plus a convention.** `bot` auto-pins `CONVENTIONS.md` and
`MEMORY.md` via `--read` when the project has them — read-only, so a coding
session cannot quietly rewrite its own memory. The single writer is:

```bash
scripts/memory-sync [REPO]        # fold new commits into that repo's MEMORY.md
MEMORY_DRY_RUN=1 scripts/memory-sync   # print the prompt, call nothing
```

It no-ops when nothing has landed since its last run (marker in
`.git/fergusonllmbot-memory-marker`), skips the repo map, and runs in a temp-dir
sandbox so the change lands in the working tree for you to review.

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

## Output cap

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

## `~/.aider.conf.yml` can silently override all of this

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

## Alternative harness: Claude Code against Ollama (tested 2026-12-07)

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
| `qwen2.5-coder:7b` | fully on GPU, snappy | ~40 |
| `qwen2.5-coder:1.5b` | **incoherent on this server** (2026-12-07), likely the q4_0 KV cache; no longer used as a weak model | ~145 |
| `nomic-embed-text` | embeddings | — |

> Local models are not Claude. Expect slower, less polished results than Claude Code —
> `qwen3-coder:30b` is the best of the bunch for multi-step edits.

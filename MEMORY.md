# Project memory

Durable facts about this project that are NOT obvious from the code or git
history: decisions and why they were made, constraints, gotchas that cost real
time, and conventions discovered the hard way.

Maintained by `fergusonllmbot/scripts/memory-sync`; loaded into every `bot`
session (OpenCode `instructions`, or `--read` under the Aider engine). Keep
entries short and factual.

## Decisions

- nathan-legion is dedicated to `bot` (2026-12-07): ferguson-assistant will run
  elsewhere. Hence keep-alive forever, one model slot, a boot-time preload, and
  no desktop. Anything that wants a second model resident is out of scope here.
- The small/weak model is the main model on purpose: at 262K context the 30b
  holds 4.47 GiB of the 6 GiB GPU, so loading qwen2.5-coder:1.5b for a title or
  commit message evicts it and discards the KV cache (a cold reprefill of up to
  15 minutes). OpenCode's `small_model` and Aider's `weak-model` are both set
  to the main model for this reason.
- Context is baked into the `qwen3-coder:30b-262k` tag so the server is
  authoritative and every client shares one resident load. Two tags of the same
  weights count as two models to Ollama's scheduler and evict each other.
- The 7b model uses itself as weak model, because qwen2.5-coder:1.5b produced
  word salad on both GPU and CPU while the 7b was fine; likely the server-wide
  q4_0 KV cache is too lossy for a model with 2 KV heads.
- The engine is OpenCode, not Aider, since 2026-12-21. Aider has no tool loop:
  it can apply edits and offer shell commands, but it cannot run a command,
  read the result and decide what to do next, which is the whole point of an
  unattended agent. Claude Code against Ollama's Anthropic-compatible API worked
  but the client is closed and phones home, which the self-hosted experiment
  rules out. OpenCode is MIT, a single binary, and has a real permission
  system. `BOT_ENGINE=aider` keeps the old path as a fallback.
- memory-sync runs the model in a throwaway temp-dir copy, with shell and the
  `execute` (code-mode) tool denied and edits allowed only to `MEMORY.md`,
  because under Aider `--yes` the 30b once emitted an edit to
  `scripts/memory-sync` itself and it was applied. Under OpenCode, with shell
  alone denied, the 30b reached for `execute` to run child_process; deny both.

## Gotchas

- A model resident with 0 GiB VRAM means Ollama started before the NVIDIA module
  was ready (akmods rebuilds it on the first boot after a kernel upgrade) and is
  running CPU-only, ~100x slower, with no error. Restart ollama. A systemd
  drop-in now orders it after akmods.
- OpenCode auto-discovers every Ollama tag and, given a model name that does
  not match one, silently falls back to the FIRST tag in the list, which here
  is qwen2.5-coder:1.5b and produces word salad. The provider `whitelist`
  option does not stop the discovery. `bot` therefore normalises the model
  name (a doubled `ollama/ollama/...` prefix caused this once) and checks it
  against `/api/tags` before launching.
- The 30b under OpenCode sometimes declares it "cannot execute commands" and
  "can only provide documentation" when nothing was denied, typically when the
  task names hardware (BLE, WiFi) and it conflates implementing with operating
  the device. `config/opencode/AGENTS.md` now states its capabilities plainly
  and forbids those replies; a fresh session is needed, the old one anchors on
  the refusal. Concrete first steps in the prompt also help.
- To tell which engine a laptop is really running, read `journalctl -u ollama`
  on nathan-legion: OpenCode calls `/v1/chat/completions`, Aider
  (`ollama_chat/`) calls `/api/chat`; the laptop shows as its Tailscale IP.
- GIT_TERMINAL_PROMPT=0 only covers HTTPS. On a laptop that pushes over SSH, a
  passphrase-locked key with no agent stalls the background push on a hidden
  prompt, so the push loop also sets `ssh -o BatchMode=yes` and the failure is
  logged in `.git/bot-push.log` instead.

## Conventions

- Unattended runs used to pile commits onto the checked-out branch and leave
  them on one laptop. In a repo with an origin remote, bot now fetches, starts
  bot/YYYYMMDD-HHMM off the default branch (an existing non-default branch is
  kept; BOT_BRANCH names one, BOT_BRANCH=0 opts out), fast-forwards the local
  default branch, and runs a background loop that every BOT_PUSH_EVERY minutes
  (default 10) and at exit commits strays as "bot: checkpoint" and pushes the
  branch. The loop logs to .git/bot-push.log so it never garbles the agent's
  terminal. The model is told that bot pushes, so it must not push or switch
  branches itself; it may commit finished work.
- Default is yolo (BOT_YOLO=1): bot exists for unattended runs, and a missed
  "allow this?" prompt looks exactly like the model silently doing nothing.
  Under OpenCode yolo 1 is `--auto` plus a deny list (sudo/su/doas/pkexec/
  run0, force-push; BOT_DENY overrides with |-separated shell globs); yolo 2
  also denies every shell command and the `execute` tool; yolo 0 restores the
  prompts. MEMORY.md is edit-denied in every mode.
- BOT_GUI=1 serves OpenCode's web UI (`opencode serve`) instead of the
  terminal, with the same model, overlay and push loop. It binds to this
  machine's Tailscale address on port 8591 by default; BOT_GUI_BIND=0.0.0.0
  opens it to the LAN and BOT_GUI_PORT changes the port. The page is
  password-protected (BOT_GUI_PASSWORD or a generated one, printed at start)
  and bot also prints a 5-minute one-time sign-in link. On the server the
  permission overlay puts an allow-all rule first so the browser is never
  blocked on a prompt it cannot show, then the deny rules.
- Run flatpak update per installation (sudo --system, then --user). Plain
  `flatpak update` asks polkit for a password twice and fails the step on
  a typo; sudo is already cached from the dnf step.

## Aider engine (`BOT_ENGINE=aider`) only

Everything below describes the pre-2026-12-21 Aider path and applies only
when it is selected.

- Aider has prompts, not a permission system. `--yes-always` answers "Run
  shell command?" with a silent "no" (it is the one prompt flagged
  explicit_yes_required), so a yolo session that proposed `git push` or a test
  run looked like it ran it and never did (found 2026-12-12). BOT_YOLO=1 runs
  Aider through aider_yolo.py, which answers yes unless the block matches
  BOT_DENY (a Python regex here); BOT_YOLO=2 adds --no-suggest-shell-commands.
- The 30b uses `edit_format: whole`. Under "diff" it answered requests for a
  new file with the filename and a plain fenced block, which the diff coder
  cannot apply; Aider printed nothing and no file appeared, which read as "it
  refuses to write files". With whole, the same prompt applied and committed.
- Asked for git operations, the 30b decided it was "in a chat interface
  without repository access" and wrote files "as if", in prose Aider cannot
  apply. Under whole nothing it writes is executed, so the pinned conventions
  tell it plainly: only SEARCH/REPLACE blocks create files, it cannot run
  commands, and commits and pushes are automatic.
- Aider sends its edit-format tutorial (get_factorial / mathweb/flask/app.py)
  as fake chat turns; the 30b mistook them for the real conversation and asked
  for a file that does not exist. Settings use examples_as_sys_msg: true. If
  the model ever mentions mathweb/flask/app.py, it is confused, not reading
  your repo.
- Aider scans every chat file for a line starting with three backticks and,
  finding one, switches the model to an alternate fence (four backticks, then
  <source>). The 30b ignores that and keeps writing triple backticks, so every
  edit is dropped without a message. A fenced example in this pinned file
  broke edits in every session (found 2026-12-17 in vaultmark). Do not put
  fenced code in files Aider pins.
- Aider's default --map-tokens is 1024, sized for 8K models; at a 245K input
  budget the 30b saw a sliver of a mid-size repo and did not know which files
  to ask for. `bot` passes 16384 (BOT_MAP_TOKENS; 0 disables). The map is how
  Aider "sees the folder"; the model only gets full files it asks for.
- Aider caps `max_chat_history_tokens` at 8192 regardless of budget; `bot`
  passes 131072 explicitly or the big window never reaches the conversation.
- Aider does not resume a truncated reply. "Output tokens: ~7,228 of 8,192 --
  possibly exceeded output limit!" with ~9K of input means the reply, not the
  window, hit the cap, and edits in the tail were lost.
- Aider replaces a model's settings wholesale from `--model-settings-file`; it
  does not merge. Omitting `max_tokens` once dropped Ollama to num_predict=128.
- `~/.aider.conf.yml` keys that `bot` does not override still apply. A stale
  `weak-model:` there silently beat the settings file for months (found
  2026-12-07). The home model files are symlinks into this repo's `config/`.
- Ollama's renderer leaves a trailing assistant message open, so continuation
  works when supports_assistant_prefill: true is set in the metadata file.
- Aider reads a multi-line paste as ONE input. Pasting several slash commands
  runs only the first, with the rest as its arguments. Enter them one at a time.
- Staging (`git add -A`, `/git add .`) makes new files count as tracked for
  Aider from the first turn: repo map, `/add .`, dirty commits. BOT_ADD_ALL=1
  writes a one-line /commands file and passes it with --load so every tracked
  file is in the chat; a caller's own --load wins.
- `-m` is Aider's --message, not --model, so `bot -m <model>` under Aider sends
  the model name as a one-shot prompt; use --model there. (Under OpenCode bot
  treats -m/--model as the model.)

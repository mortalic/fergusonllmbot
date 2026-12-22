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
- The 7b model now uses itself as weak model, because qwen2.5-coder:1.5b produced word salad
  on both GPU and CPU while the 7b was fine; likely the server-wide q4_0 KV cache is too lossy
  for a model with 2 KV heads.
- memory-sync runs in a temp-dir sandbox with `--no-git`, because under `--yes`
  the 30b emitted an edit to `scripts/memory-sync` itself and Aider applied it.
- `bot` passes `--map-tokens 16384` (BOT_MAP_TOKENS) because Aider's 1,024-token
  default repo map, sized for 8K models, left the 30b blind to most of any
  mid-size repo at 245K input. The map is how Aider "sees the folder"; the model
  only gets full files it asks for, auto-approved under BOT_YOLO.

## Gotchas

- Aider sends its edit-format tutorial (get_factorial / mathweb/flask/app.py) as
  fake chat turns; the 30b mistook them for the real conversation and asked for
  a file that does not exist. Settings now use examples_as_sys_msg: true. If the
  model ever mentions mathweb/flask/app.py, it is confused, not reading your repo.
- Aider reads a multi-line paste as ONE input. Pasting several slash commands
  runs only the first, with the rest as its arguments. Enter them one at a time.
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
  passes 131072 explicitly or the big window never reaches the conversation.
- Ollama's renderer leaves a trailing assistant message open, so continuation works
  when supports_assistant_prefill: true is set in the metadata file.
- The 30b, asked for git operations, decided it was "in a chat interface
  without repository access" and started re-emitting files. Under the whole
  edit format nothing it writes is executed (only the diff coder extracts
  shell commands), so tell it so plainly: it cannot run commands, and when
  asked to it should list them for the user, including the /git form.
- Aider scans every chat file for a line starting with three backticks and, finding one,
  switches the model to an alternate fence (four backticks, then <source>).
  The 30b ignores that and keeps writing triple backticks, so every edit is
  dropped without a message. A fenced example in this pinned file broke
  edits in every session (found 2026-12-17 in vaultmark).
- BOT_YOLO=1 now actually runs shell commands (except sudo) because Aider's --yes-always
  does not run suggested shell commands: "Run shell command?" is the one
  prompt flagged explicit_yes_required and io.confirm_ask answers it "no" under
  --yes-always without printing anything. A yolo session that proposed
  `git push` or a test run looked like it ran it and never did.
- GIT_TERMINAL_PROMPT=0 only covers HTTPS. On a laptop that pushes over SSH,
  a passphrase-locked key with no agent would stall the background push on a
  hidden prompt. Add -o BatchMode=yes so it fails and is logged instead.
  Document that the model saying it has "no repository access" is expected:
  Aider commits and bot pushes, the model never had git.

## Conventions

- A bot session on the laptop stopped with Aider's token-limit warning: "Output tokens: ~7,228 of 8,192 -- possibly exceeded output limit!" with
  only ~9K of input used. The reply, not the window, hit the cap; Aider does
  not resume a truncated reply, so edits in the tail were lost.
- Aider's default --map-tokens is 1024, sized for 8K-context models. At a
  245,760-token input budget that is under half a percent of the window,
  so the model saw only a sliver of a mid-size repo and did not know which
  files to ask for. 16384 is a near-complete map of a small-to-medium repo
  and is the closest Aider gets to Claude Code's view of the working tree.
  An explicit --map-tokens on the command line still wins; BOT_MAP_TOKENS=0
  disables the map.
- BOT_YOLO=1 runs Aider through aider_yolo.py, not bare --yes-always: Aider's
  "Run shell command?" prompt is explicit_yes_required and --yes-always answers
  it "no" silently (found 2026-12-12 when a yolo session never ran `git push`).
  The shim answers yes unless the block matches BOT_DENY (default sudo/su/
  doas/pkexec/run0). BOT_YOLO=2 adds --no-suggest-shell-commands so no shell
  command is ever offered. Aider has prompts, not a permission system.
- bot exists for unattended runs, and in interactive mode a missed "Create
  new file?" prompt looks exactly like the model silently doing nothing.
- Asked to "save, commit and push", the 30b decided it was "in a chat
  interface without actual repository access" and wrote the files "as if",
  in prose Aider cannot apply, so nothing landed. The pinned file tells the
  model it has the repo via Aider, that only SEARCH/REPLACE blocks create
  files, and that commits and pushes are automatic. A project's own
  CONVENTIONS.md and MEMORY.md are still pinned as before.
- Aider auto-commits each edit but never pushes or branches, so unattended
  runs piled commits onto the checked-out branch and left them on one laptop.
  In a repo with an origin remote, bot now fetches, starts bot/YYYYMMDD-HHMM
  off the default branch (an existing non-default branch is kept; BOT_BRANCH
  names one, BOT_BRANCH=0 opts out), fast-forwards the local default branch,
  and runs a background loop that every BOT_PUSH_EVERY minutes (default 10)
  and at exit commits strays as "bot: checkpoint" and pushes the branch.
  The loop logs to .git/bot-push.log so it never garbles Aider's prompt;
  pushes use GIT_TERMINAL_PROMPT=0 so they fail instead of hanging.
- BOT_GUI=1 launches Aider's browser mode (Streamlit) instead of the terminal,
  with the same model, settings, pinned files, yolo shim and push loop. It
  binds to this machine's Tailscale address on port 8591 by default because
  the page has no login; BOT_GUI_BIND=0.0.0.0 opens it to the LAN and
  BOT_GUI_PORT changes the port. install.sh now installs aider-chat[browser],
  which the GUI needs. Verified 2026-12-17: edits apply and commit from the page, and under BOT_YOLO=1 the shim runs model-proposed shell commands.
- Repeatedly under "diff" the 30b answers a request for a new file with the filename and a plain fenced block,
  with or without a clean prompt and with the conventions file pinned. The diff coder cannot
  apply that, Aider prints nothing, and no file appears, which read as "it
  refuses to write files". With edit_format: whole the same prompt produced
  "Applied edit to ARCHITECTURE.md" and a commit, and an edit to an existing
  file also applied. Conventions and README updated to match.
- Staging (`git add -A`, the user's `/git add .`) makes new files count as
  tracked for Aider from the first turn: repo map, `/add .`, dirty commits.
  They were going to be committed at the first checkpoint tick anyway.
  BOT_ADD_ALL=1 writes a one-line /commands file and passes it with --load so
  every tracked file is in the chat; a caller's own --load wins.
- Run flatpak update per installation (sudo --system, then --user). Plain
  `flatpak update` asks polkit for a password twice and fails the step on
  a typo; sudo is already cached from the dnf step.
- `-m` is Aider's --message, not --model, so `bot -m <model>` sent the
  model name as a one-shot prompt. Docs and the default-model scan now use
  --model (and --model=...).

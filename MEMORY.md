# Project memory

Durable facts about this project that are NOT obvious from the code or git
history: decisions and why they were made, constraints, gotchas that cost real
time, and conventions discovered the hard way.

Maintained by `fergusonllmbot/scripts/memory-sync`; pinned read-only into every
`bot` session. Keep entries short and factual.

## Decisions
- Implemented history budget and nightly timer for memory compaction to manage token usage efficiently
- Added sandboxing to memory-sync to prevent model from touching the repo directly

## Gotchas
- Silent output truncation was a problem due to unset max_tokens; this was fixed by explicitly setting max_tokens per model.
- The qwen3-coder:30b model was raised to its architectural maximum context of 262144 tokens.

## Conventions
- History budget and nightly timer implemented for memory compaction
- .aider* files are now ignored as they're generated during unattended memory-sync runs

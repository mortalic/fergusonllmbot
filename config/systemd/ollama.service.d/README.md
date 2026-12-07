# Reference copies of nathan-legion's Ollama drop-ins

These live in `/etc/systemd/system/ollama.service.d/` on nathan-legion and are
**not** applied by anything in this repo. They are kept here so the server-side
state that `bot` depends on is version-controlled and reviewable.

- `10-after-akmods.conf` — start Ollama after the NVIDIA kernel module exists
  and answers. Without it, the first boot after a kernel upgrade starts Ollama
  mid-rebuild and it runs CPU-only until restarted (2026-12-07).
- `override.conf` is the KV-quantization and host config described in the main
  README ("Server-side prerequisites"); not copied here because it is already
  reproduced there.

Apply on the server: copy the file into place, `systemctl daemon-reload`, then
`systemctl restart ollama` at a quiet moment.

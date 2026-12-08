# Reference copies of nathan-legion's Ollama drop-ins

These live in `/etc/systemd/system/ollama.service.d/` on nathan-legion and are
**not** applied by anything in this repo. They are kept here so the server-side
state that `bot` depends on is version-controlled and reviewable.

- `10-after-akmods.conf` — start Ollama after the NVIDIA kernel module exists
  and answers. Without it, the first boot after a kernel upgrade starts Ollama
  mid-rebuild and it runs CPU-only until restarted (2026-12-07).
- `override.conf` — KV quantization, host binding, keep-alive forever and a single
  model slot (dedicated box, 2026-12-07), plus `Wants=ollama-preload.service`.
- `../ollama-preload.service` + `../ollama-preload` (script, installed to
  `/usr/local/sbin/`) — loads the 30b with `keep_alive: -1` after every Ollama
  (re)start. A script rather than an inline ExecStart because systemd's `$`
  expansion and quoting mangled the inline version; and an empty prompt, because
  `num_predict: 0` without a prompt is rejected with HTTP 400.

Apply on the server: copy the file into place, `systemctl daemon-reload`, then
`systemctl restart ollama` at a quiet moment.

#!/usr/bin/env python
"""
Aider launcher for BOT_YOLO=1: actually run the shell commands the model proposes.

Aider's --yes-always does NOT do that. Its "Run shell command?" prompt is the one
prompt flagged explicit_yes_required, and io.confirm_ask answers "n" to such prompts
when --yes-always is set (aider/io.py). So under plain --yes-always every suggested
command (tests, `git push`, ...) is silently skipped, with nothing printed.

This shim patches InputOutput.confirm_ask so that, with --yes-always on, that one
prompt is answered "yes" unless the command block matches BOT_DENY (default: anything
that escalates privileges: sudo, su, doas, pkexec). Everything else is unchanged;
`bot` runs this file with the Python interpreter of Aider's own uv tool environment.

Env:
  BOT_DENY   Python regex; a proposed command block matching it is refused and
             reported. Set BOT_DENY='' to refuse nothing.
"""
import os
import re
import sys

from aider import io as aider_io
from aider.main import main

DEFAULT_DENY = r"(^|[\s;&|(`$])(sudo|su|doas|pkexec|run0)(\s|$)"
_deny_src = os.environ.get("BOT_DENY", DEFAULT_DENY)
DENY = re.compile(_deny_src, re.MULTILINE) if _deny_src else None

_orig_confirm_ask = aider_io.InputOutput.confirm_ask


def confirm_ask(
    self,
    question,
    default="y",
    subject=None,
    explicit_yes_required=False,
    group=None,
    allow_never=False,
):
    if self.yes is True and explicit_yes_required:
        block = subject or ""
        if DENY is not None and DENY.search(block):
            self.tool_warning(f"BOT_YOLO: refusing to run (matches BOT_DENY):\n{block}")
            self.append_chat_history(f"{question} n (BOT_DENY)", linebreak=True, blockquote=True)
            return False
        self.tool_output(f"BOT_YOLO: {question} yes\n{block}", bold=True)
        self.append_chat_history(f"{question} y (BOT_YOLO)", linebreak=True, blockquote=True)
        return True
    return _orig_confirm_ask(
        self,
        question,
        default=default,
        subject=subject,
        explicit_yes_required=explicit_yes_required,
        group=group,
        allow_never=allow_never,
    )


aider_io.InputOutput.confirm_ask = confirm_ask

if __name__ == "__main__":
    sys.exit(main())

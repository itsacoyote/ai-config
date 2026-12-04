---
name: herdr
description: Use when changing or inspecting the Herdr desktop app (`herdr-app`, files in `~/.config/herdr-app/`) — its theme, layout, keys, mods, or settings — or acting on its running window. Not for `herdr`, the older terminal multiplexer.
---

# herdr

Herdr is a desktop app (`herdr-app`) that is configured through files in its own folder. Herdr writes its own guide for the installed version, so read that guide before you change anything. Do not work from memory.

1. Resolve the Herdr folder: `$HERDR_APP_HOME` if it is set and not empty, otherwise `~/.config/herdr-app`.
2. Before any edit, read all of `AGENTS.md` in that folder (in parts if it is too large for one read). Then read `AGENTS.local.md` in the same folder if it exists. Herdr generates `AGENTS.md` for the installed version, so it is more reliable than memory. `AGENTS.local.md` records the person's setup choices, which win over Herdr's defaults.
3. If `AGENTS.md` is missing, tell the person Herdr is not installed or has not started yet, and stop. Do not guess file formats. A missing `AGENTS.local.md` is normal; continue.
4. To act on the running window (spaces, tabs, `herdr-app do`, `status`, `shot`), read `herdr-app --skill` first.
5. Terminal and agent work (start, read, send to, wait on) belongs to `hc`. Read `hc --skill`.
6. Before you call the change done, follow the "Changing things safely" checks in `AGENTS.md`.

## When NOT to use

- Terminal or agent work that does not change the app: use `hc`.
- `herdr`, the older terminal multiplexer. It is a different program with a similar name.
- Work inside a Herdr terminal that does not change the app.

---
render_with_liquid: false
title: "Error ids"
description: "The errors dot raises centrally, each with an id that scripts can rely on."
---

<!-- Generated from schemas/cli/errors.json by tools/docs/gen_error_reference.py. Do not edit. -->

# Error ids

`dot` ends the first line of these errors with an id in square brackets, on
standard error, with or without `--json`:

```text
dot: unknown option '--jsno' for 'dot tool list'; run 'dot help tool list' [dot.cli.E0004]
```

The words of a message may change; its id, what the id means and its exit code
do not. An id that goes out of use is listed as retired and never given to
another error. In a script:

```bash
if ! err="$(dot system update 2>&1 >/dev/null)"; then
  case "$err" in
    *"[dot.cli.E0006]"*) echo "another dot is running" ;;
    *) printf '%s\n' "$err" ;;
  esac
fi
```

These are the errors raised in one place for every command: names, options,
usage, locks, missing programs and verified downloads. Errors that belong to
one command have no id; for those, use the exit code.

| Id | Name | Exit code | Meaning | What to do |
|---|---|---|---|---|
| `dot.cli.E0001` | unknown-command | 127 | The words name no command. | Run the `dot help` the message names. |
| `dot.cli.E0002` | removed-name | 127 | The words are an old name of a command, which no longer runs. | Use the name in the message. |
| `dot.cli.E0003` | planned-command | 127 | The command is declared but this version does not have it yet. | None yet; `dot help <domain>` lists what there is. |
| `dot.cli.E0004` | unknown-option | 64 | The command has no such option. Nothing ran. | Run the `dot help` the message names. |
| `dot.cli.E0005` | usage | 64 | An argument is missing, wrong or out of range. | Follow the usage line under the message. |
| `dot.cli.E0006` | lock-held | 75 | Another `dot` command that changes the same domain is running. | Run it again later, or set `DOT_LOCK_WAIT=<seconds>` to wait. |
| `dot.cli.E0007` | wrong-platform | 2 | The command does not work on this system. | Run it on one the message names. |
| `dot.cli.E0008` | no-source | 1 | The dotfiles source is in none of the places `dot` looks in. | Set `CHEZMOI_SOURCE_DIR`, or clone it to `~/.dotfiles`. |
| `dot.cli.E0009` | missing-tool | the command's own | A program this command needs is not on `PATH`. | Install the program the message names. |
| `dot.security.E0001` | download-refused | the command's own | A downloaded file is not the one that was published: its checksum, signature, size or kind is wrong. It was deleted. | Try again; if it stays, do not install the file by hand, and report it. |
| `dot.security.E0002` | no-checksum | the command's own | There is no checksum to hold the download to. The file was not kept. | Update the dotfiles, which pin the checksums. |
| `dot.security.E0003` | not-https | the command's own | The address to download from is not HTTPS. Nothing was downloaded. | Use an `https://` address. |
| `dot.security.E0004` | update-refused | the command's own | The newest dotfiles are not signed as they must be. Nothing was changed. | See [who signs updates](../security/UPDATE_VERIFICATION.md). |

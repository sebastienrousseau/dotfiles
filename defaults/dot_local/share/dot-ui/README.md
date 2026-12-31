# dot-ui

Draws the steps, tables and lists of the `dot` command. The shell scripts
(`lib/dot/ui.sh` and its parts) do the work and say what happens; `dot-ui`
draws it in the colours of the active theme. Without `dot-ui` they print plain
text, so nothing depends on it.

It is written in Rust with
[petitcarnets](https://crates.io/crates/petitcarnets), its only dependency,
which has none itself. [ADR-026](../../../../docs/adr/ADR-026-terminal-programs-in-rust.md)
says why. It runs on macOS and Linux; on Windows `dot` prints plain text.

| Command | Input | Output |
| :--- | :--- | :--- |
| `dot-ui run` | one JSON event a line on stdin (`header`, `step`, `progress`, `wait`, `done`) | a live list of steps with a spinner, a bar and a last line |
| `dot-ui pick [--header H] [--prompt P]` | one choice a line on stdin | a list to search and choose from, on `/dev/tty`; the choice goes to stdout |
| `dot-ui table` | rows of cells separated by `\x1f` on stdin, the headers first | a table on stdout |
| `dot-ui --version` | | `dot-ui <version>` |

| Exit status | Meaning |
| :--- | :--- |
| 0 | drawn, or chosen |
| 1 | nothing was chosen, or the output could not be written |
| 2 | no such command, or no terminal to choose on: the script asks another way |
| 130 | Ctrl-C while `run` was drawing |
| 141 | the reader of the output is gone |

## Environment

- `DOT_UI_ACCENT`, `DOT_UI_SUCCESS`, `DOT_UI_WARNING`, `DOT_UI_ERROR`,
  `DOT_UI_INFO`, `DOT_UI_BORDER`, `DOT_UI_BG`: colours as
  `#rgb` or `#rrggbb`. Anything else counts as not set. `lib/dot/ui.sh` takes
  them from the active theme (`~/.config/dotfiles/palette.env`).
- A theme for dark terminals is not used on a light one, nor the reverse: the
  fixed colours are, which read at 7:1 or better on both (WCAG 2.2 AAA). A
  theme's colour that does not reach 7:1 on its own `DOT_UI_BG` is moved toward
  white or black until it does. Text and labels keep the terminal's own colour.
- `DOT_UI_SNAPSHOT=1` draws one still frame. Without a terminal that is what
  `run` does anyway.
- `NO_COLOR`, `CLICOLOR_FORCE`, `COLORTERM` and `TERM` say how many colours
  there are.

[FEATURES.md](FEATURES.md) has every feature and the tests that hold it.

## Development

Rust 1.85 or later, which Debian Stable has. Everything runs from this folder.

```bash
cargo build --release --locked            # what an apply compiles
cargo test                                # all tests; tests/terminal.rs needs `script` (util-linux) and perl
cargo bench                               # the time of each feature; status 1 when one is over its limit
cargo clippy --all-targets -- -D warnings
cargo fmt --check
cargo llvm-cov --all-targets --show-missing-lines  # names no line of src/
```

Try it without the shell:

```bash
printf '%s\n' \
  '{"t":"header","title":"dot theme","subtitle":"pulse"}' \
  '{"t":"step","id":"g","label":"Ghostty","state":"ok","detail":"reloaded"}' \
  '{"t":"done","elapsed_ms":42,"summary":"reloaded ghostty"}' |
  DOT_UI_SNAPSHOT=1 cargo run --quiet -- run

printf 'Alias\x1fExpands\nll\x1fls -alFh\n' | cargo run --quiet -- table
printf 'altai-dark\nberlin-dark\n' | cargo run --quiet -- pick --header 'Pick a theme'
```

| Tests | What they do |
| :--- | :--- |
| `src/*.rs` | each part alone, and the live views on a terminal in memory |
| `tests/terminal.rs` | the built program on a real terminal, keys and Ctrl-C included |
| `tests/any_input.rs` | thousands of random inputs from a fixed seed: no panic, no control character on the terminal, and tables that stay rectangles |
| `tests/features.rs` | every test that FEATURES.md names exists |

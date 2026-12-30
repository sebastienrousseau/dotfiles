# Lua Aliases

Aliases for the Lua interpreters. Part of the **Universal Dotfiles** configuration.

![Dotfiles banner][banner]

## Description

These aliases are defined in `lua.aliases.sh`. Loaded by the lazy alias layer `~/.config/shell/91-ux-aliases-lazy.sh`. It loads after the eager layer (zsh defers it until after startup), so its definitions replace any eager alias of the same name.

## Aliases

| Name | Definition | Notes |
| --- | --- | --- |
| `lua-repl` | `lua` | Lua REPL. Only when `lua` is on PATH. |
| `luajit-repl` | `luajit` | LuaJIT REPL. Only when `luajit` is on PATH. |
| `lua51` | `lua5.1` | Lua 5.1 REPL. Only when `lua5.1` is on PATH. |

[banner]: https://cloudcdn.pro/dotfiles/v2/images/titles/title-dotfiles.svg

---

Made with ❤️ by [Sebastien Rousseau](https://github.com/sebastienrousseau)

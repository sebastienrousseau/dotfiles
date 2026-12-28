# 🅳🅾🆃🅵🅸🅻🅴🆂 — Nushell _cached_eval equivalent
# <https://dotfiles.io>
#
# Minimum-viable port of the zsh/fish `_cached_eval` primitive. Caches
# the output of tool-init commands (e.g. `starship init nu`, `mise
# activate nu`) so subsequent shells source the cached file instead of
# spawning a subprocess. Cache invalidates on binary mtime change.
#
# Closes the Nushell-parity AC of #880. Tier-3 by design: not as
# feature-rich as the zsh implementation (no malware-pattern screening,
# no per-tool timing telemetry, no atomic write under concurrent
# shells) — those layers are not yet worth Nushell's parse-time
# constraints. See ADR-011.

# Path resolution helpers — Nushell's parse-time evaluator means we
# can't compute these at import time as cleanly as fish/zsh do.
export def --env _cached_eval_cache_dir [] {
    let xdg = ($env | get -o XDG_CACHE_HOME)
    if $xdg != null and ($xdg | str length) > 0 {
        $"($xdg)/nushell"
    } else {
        $"($env.HOME)/.cache/nushell"
    }
}

# _cached_eval_stable_dir — for a binary in mise's installs/<tool>/<version>,
# the directory that keeps holding the tool when mise upgrades it and prunes
# <version>: installs/<tool>/latest where that is this version, else mise's
# shims. An empty string for any other binary.
export def _cached_eval_stable_dir [bin: string] {
    let m = ($bin | parse --regex '^(?<root>.*)/installs/(?<tool>[^/]+)/(?<ver>[^/]+)(?<sub>(?:/[^/]+)*)/(?<name>[^/]+)$' | get -o 0)
    if $m == null { return "" }
    let latest = $"($m.root)/installs/($m.tool)/latest"
    if ($latest | path exists) and ($latest | path expand) == ($"($m.root)/installs/($m.tool)/($m.ver)" | path expand) {
        $"($latest)($m.sub)"
    } else if ($"($m.root)/shims/($m.name)" | path exists) {
        $"($m.root)/shims"
    } else {
        ""
    }
}

# _cached_eval_starship — run starship with a directory that outlasts its
# version first on PATH. starship writes the first copy of itself on PATH into
# the prompt, which broke once mise pruned that version.
def _cached_eval_starship [path: string, ...args: string] {
    let picked = if ($path | str ends-with "/shims/starship") {
        let r = (^mise which starship | complete)
        if $r.exit_code == 0 { $r.stdout | str trim } else { $path }
    } else {
        $path
    }
    let bin = ($picked | path expand)
    let dir = (_cached_eval_stable_dir $bin)
    if ($dir | is-empty) {
        ^$path ...$args | complete
    } else {
        with-env { PATH: ($env.PATH | prepend $dir) } { ^$bin ...$args | complete }
    }
}

# _cached_eval — cache the output of `<tool> <args...>` to disk and
# print the cached path. The caller is responsible for `source`-ing
# the result (Nushell `source` is parse-time, so this can't be
# wrapped further without losing the parse-time semantics).
#
# Returns: the path to the cached file (string), or empty string when
# the tool is unavailable / the eval failed.
export def _cached_eval [tool: string, ...args: string] {
    let cache_dir = (_cached_eval_cache_dir)
    mkdir $cache_dir
    let label = ($tool + "-" + ($args | str join "-") | str replace --all "/" "_" | str replace --all " " "-")
    let cache_file = $"($cache_dir)/($label).nu"

    # Check the binary's mtime, and this file's (the code that writes the
    # cache), against the cache's for invalidation.
    let tool_path = (which $tool | get -o 0.path)
    if $tool_path == null {
        return ""
    }

    let fresh = if ($cache_file | path exists) {
        let tool_mtime = (ls $tool_path | get -o 0.modified)
        let cache_mtime = (ls $cache_file | get -o 0.modified)
        let self_mtime = (try { ls ~/.config/nushell/cached_eval.nu | get 0.modified } catch { null })
        if $tool_mtime != null and $cache_mtime != null {
            $cache_mtime > $tool_mtime and ($self_mtime == null or $cache_mtime > $self_mtime)
        } else {
            false
        }
    } else {
        false
    }

    if not $fresh {
        let output = (try {
            if $tool == "starship" { _cached_eval_starship $tool_path ...$args } else { run-external $tool ...$args | complete }
        } catch { { stdout: "", exit_code: 1 } })
        if $output.exit_code == 0 and ($output.stdout | str length) > 0 {
            $output.stdout | save -f $cache_file
        } else {
            return ""
        }
    }

    $cache_file
}

# Convenience wrapper for the common case: caller wants the source
# path, falls back to silent no-op if the tool is absent.
export def _cached_eval_path_or_skip [tool: string, ...args: string] {
    let p = (_cached_eval $tool ...$args)
    if ($p | str length) == 0 {
        ""
    } else if ($p | path exists) {
        $p
    } else {
        ""
    }
}

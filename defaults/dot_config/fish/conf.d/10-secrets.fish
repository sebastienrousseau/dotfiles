# 10-secrets.fish — optional secret bucket auto-loader (fish parity with
# ~/.config/shell/10-secrets.sh). No-op unless DOT_SECRET_AUTO_LOAD=1.
# Uses `dot secret export --shell fish` so the emitted `set -gx` lines are
# fish-native (the POSIX `export` form the sh layer emits is not valid fish).

# The names up to 0.2.583, read until 0.2.585.
for pair in "DOTFILES_SECRETS_AUTO_LOAD DOT_SECRET_AUTO_LOAD" "DOTFILES_SECRETS_BUCKET_NAMES DOT_SECRET_BUCKET_NAMES"
    set -l names (string split " " -- $pair)
    set -q $names[1]; and not set -q $names[2]; and set -g $names[2] $$names[1]
end

if test "$DOT_SECRET_AUTO_LOAD" = 1
    if type -q dot; and set -q DOT_SECRET_BUCKET_NAMES
        for bucket in (string split ',' -- "$DOT_SECRET_BUCKET_NAMES")
            set -l bucket (string trim -- "$bucket")
            test -n "$bucket"; and dot secret export "$bucket" --shell fish 2>/dev/null | source
        end
    end
end

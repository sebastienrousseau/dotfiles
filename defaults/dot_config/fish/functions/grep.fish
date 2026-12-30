function _dot_rg_knows --description 'Whether ripgrep prints for these words what grep prints'
    # A pattern of plain words, since the two write patterns differently, options
    # that mean the same to both, and files that are there, or folders after -r.
    set -l deep 0
    while set -q argv[1]; and string match -q -- '-*' $argv[1]
        string match -qr -- '^-[rinwlvH]+$' $argv[1]; or return 1
        string match -q -- '*r*' $argv[1]; and set deep 1
        set -e argv[1]
    end
    set -q argv[1]; and string match -qr -- '^[A-Za-z0-9_ -]+$' $argv[1]; or return 1
    set -e argv[1]
    set -q argv[1]; or test $deep = 1; or return 1
    for arg in $argv
        string match -q -- '-*' $arg; and return 1
        if test $deep = 1
            test -d $arg; or return 1
        else
            test -f $arg; or return 1
        end
    end
end

function grep --description 'Search files: by ripgrep where that is the same but faster'
    # On a terminal, for plain words. It reads hidden and ignored files too, as grep does.
    if not isatty stdout; or not command -q rg; or not _dot_rg_knows $argv
        command grep --color=auto $argv
        return
    end
    set -l words --no-config --no-heading --no-line-number -uuu
    for arg in $argv
        # ripgrep reads folders without -r, which means "replace" to it.
        if string match -q -- '-*r*' $arg
            set arg (string replace -a r '' -- $arg)
            test "$arg" = -; and continue
        end
        set -a words $arg
    end
    command rg $words
end

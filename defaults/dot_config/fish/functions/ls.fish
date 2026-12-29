function ls --description 'List contents of directory'
    # eza draws it on a terminal, for the options that mean the same to both;
    # in a pipe, or with any other option (-t, -r, -S ...), ls is ls.
    if isatty stdout; and command -q eza; and not string match -qr -- '^(--.+|-.*[^laA1dRFh-].*)$' $argv
        eza --sort Name --icons --group-directories-first $argv
    else if string match -q 'Linux' (uname)
        command ls --color=auto $argv
    else
        command ls $argv
    end
end

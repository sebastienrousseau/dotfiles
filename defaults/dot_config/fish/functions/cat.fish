function cat --description 'Print files, with colours on a terminal'
    # In a pipe, or with any option, cat is cat.
    if not isatty stdout; or string match -qr -- '^-.' $argv
        command cat $argv
    else if command -q bat
        bat --paging=never $argv
    else if command -q batcat
        batcat --paging=never $argv
    else
        command cat $argv
    end
end

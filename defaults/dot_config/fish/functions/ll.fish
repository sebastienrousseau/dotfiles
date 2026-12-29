function ll --wraps=ls --description 'List contents of directory in long format'
    if string match -qr -- '^-[^-]*[tScX]' $argv
        ls -lA $argv # sorts, which eza spells another way
    else if command -v eza >/dev/null 2>&1
        eza -alF --sort Name --icons --group-directories-first $argv
    else
        ls -lA $argv
    end
end

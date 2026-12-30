function _pueue_up --description "Start pueue's daemon when it does not run; a shell start never does"
    pueue status >/dev/null 2>&1; and return
    pueued -d >/dev/null 2>&1
    for i in (seq 20)
        pueue status >/dev/null 2>&1; and return
        sleep 0.1
    end
    echo "pueue: its daemon did not start; run pueued to see why" >&2
    return 1
end

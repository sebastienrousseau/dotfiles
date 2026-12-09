# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# The README demo: make demo renders .github/demo.gif from this file.
# It runs the real dot from this checkout in a scratch home under
# build/demo, with this checkout as its source, so it reads nothing from
# and writes nothing to the real home, and contacts no network service.

Output .github/demo.gif
Require bash

Set Shell "bash"
Set FontSize 15
Set Width 1280
Set Height 440
Set Padding 20
Set TypingSpeed 35ms
Set Theme "Catppuccin Mocha"

Hide
Type "rm -rf build/demo && mkdir -p build/demo/home && ln -s $PWD build/demo/home/.dotfiles && export HOME=$PWD/build/demo/home PATH=$PWD/bin:/usr/bin:/bin PS1='$ ' && clear"
Enter
Show

Type "dot help | sed -n 1,14p"
Enter
Sleep 3s

Hide
Type "clear"
Enter
Show

Type "dot theme show && dot theme list | sed -n 1,8p"
Enter
Sleep 4s

Hide
Type "clear"
Enter
Show

Type "dot agent mode"
Enter
Sleep 4s

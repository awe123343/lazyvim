# 💤 LazyVim

A starter template for [LazyVim](https://github.com/LazyVim/LazyVim).
Refer to the [documentation](https://lazyvim.github.io/installation) to get started.

## Scala and Metals

Metals runs on JDK 25. Install it with `mise install java@zulu-25` on macOS
or Ubuntu. Keep `JAVA_HOME` set to the JDK your project uses.

The config uses `JAVA_HOME` if it points to JDK 25, then checks the mise
`zulu-25` symlink, then `/usr/lib/jvm` on Ubuntu or `/usr/libexec/java_home`
on macOS.
To override discovery, set `METALS_JAVA_HOME` to the JDK 25 directory
containing `bin/java` before starting Neovim.

## Terminal clipboard

Yanks, deletes and changes copy to the terminal clipboard via OSC 52.
Inside tmux, Neovim uses `tmux load-buffer -w` to update the tmux buffer
and forward the text to the terminal. The terminal must allow OSC 52 writes.

`p` and `P` use the last clipboard entry from this Neovim instance, even
when running locally. Use the terminal paste shortcut (such as ⌘V on macOS)
for text copied in another application.

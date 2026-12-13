# 💤 LazyVim

A starter template for [LazyVim](https://github.com/LazyVim/LazyVim).
Refer to the [documentation](https://lazyvim.github.io/installation) to get started.

## Scala and Metals

Metals runs on JDK 25. On Ubuntu 24.04, install it with
`sudo apt install openjdk-25-jdk-headless`. Keep `JAVA_HOME` set to the JDK
your project uses.

The config uses `JAVA_HOME` if it points to JDK 25, then checks
`/usr/lib/jvm` on Ubuntu or `/usr/libexec/java_home` on macOS.
To override discovery, set `METALS_JAVA_HOME` to the JDK 25 directory
containing `bin/java` before starting Neovim.

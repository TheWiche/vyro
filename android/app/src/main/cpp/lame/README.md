# LAME 3.100

MP3 encoder from <https://lame.sourceforge.io>, under the GNU LGPL (see
`COPYING` and `LICENSE`). VYRO builds it as its own shared library,
`libmp3lame.so`, so it can be replaced.

Source: `lame_3.100.orig.tar.gz` from the Ubuntu archive, sha256
`ddfe36cab873794038ae2c1210557ad34857a4b6bdc515785d1da9e175b1da1e`.

Only `libmp3lame/*.c`, `libmp3lame/*.h`, `libmp3lame/vector/lame_intrin.h` and
`include/lame.h` are kept, with no
changes. The build settings live in `../config.h`.

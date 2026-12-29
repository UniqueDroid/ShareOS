# legacy/

ShareOS began as a fork of [Alt-F](http://sourceforge.net/projects/alt-f) by
João Cardoso. The current firmware is built from Buildroot with the packages
of this repository; nothing is built from the Alt-F tree any more.

Two files of it are kept here because the code and the documents refer to
them:

- `alt-f/mkfw.sh` – the signatures and size limits the D-Link boot loaders
  expect of a firmware file (`board/dlink/*/post-image.sh`, `docs/DEVICES.md`)
- `alt-f/NEWS` – the release notes of Alt-F (comparison table in the README)

The whole tree – Alt-F trunk r3935 with the first renaming to ShareOS, 4853
files – is in the branch
[`alt-f-reference`](https://github.com/UniqueDroid/ShareOS/tree/alt-f-reference).
Look there when a model is added: kernel patches and device trees, board
scripts, the old packages. It was in this directory until 0.4.0-beta.6.

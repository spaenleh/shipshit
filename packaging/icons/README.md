# Icons

`original/shipshit_logo.png` is the artwork as it was supplied (2048x2048, with faint stray semi-transparent pixels around the square). It is kept untouched.

`shipshit.png` is the cleaned source: only the rounded square is kept (everything outside it fully transparent), trimmed and re-padded to 824 px inside a 1024 px canvas, the margin macOS icons have. Everything else is generated from it with ImageMagick and `iconutil`:

```sh
for s in 16 32 48 64 128 256 512; do magick shipshit.png -resize ${s}x${s} hicolor/${s}x${s}/apps/shipshit.png; done
# shipshit.icns: iconutil -c icns on an iconset of 16, 32, 128, 256 and 512 px, each with its @2x
# ../../backend/priv/static/favicon.ico: magick shipshit.png -define icon:auto-resize=48,32,16
# ../../backend/priv/static/images/logo.png: 96 px, shown in the page header
# ../../crates/shipshit-shell/icons/icon.png: the 512 px one
```

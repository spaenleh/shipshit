# Icons

`original/shipshit_v2_logo.png` is the artwork as it was supplied (2048x2048 RGBA: a dark rounded square with a dog, the transparent area around it holding at most 2/255 alpha). It is kept untouched.

`shipshit.png` is the cleaned source: the square's alpha is rebuilt as a clean mask (threshold at 50%, opened to drop specks, inset 3 px so no halo from the artwork's edge survives, blurred 0.8 px for an anti-aliased edge) and multiplied into the original alpha, so everything outside the rounded square is fully transparent. The square is then trimmed and re-padded to 824 px inside a 1024 px canvas, the margin macOS icons have. Everything else is generated from it with ImageMagick and `iconutil`:

```sh
for s in 16 32 48 64 128 256 512; do magick shipshit.png -resize ${s}x${s} hicolor/${s}x${s}/apps/shipshit.png; done
# shipshit.icns: iconutil -c icns on an iconset of 16, 32, 128, 256 and 512 px, each with its @2x
# ../../backend/priv/static/favicon.ico: magick shipshit.png -define icon:auto-resize=48,32,16
# ../../backend/priv/static/images/logo.png: 96 px, shown in the page header
# ../../crates/shipshit-shell/icons/icon.png: the 512 px one
```

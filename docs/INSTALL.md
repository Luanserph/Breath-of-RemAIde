# Installing

[Português](INSTALAR.md)

Only Windows is used day to day for now. The game is built on your PC, from your own disc.

## What you need

- Your copy of **Breath of Fire IV for PS1, US release** (SLUS-01324), as a `.bin` of 2352 bytes a sector. `check-disc.bat` tells you whether it will do.
- [Git](https://git-scm.com).
- [Odin dev-2026-10](https://github.com/odin-lang/Odin/releases/tag/dev-2026-10), the Windows zip, extracted to a folder named `odin` inside this one.
- [Visual Studio Build Tools](https://visualstudio.microsoft.com/visual-cpp-build-tools/) with "Desktop development with C++".
- About 10 GB of free RAM for the build.
- A graphics card with Vulkan 1.3. Without one the game runs, but without the HD-2D finish.

## Steps

1. Download this repository and extract it outside Program Files.
2. Drag the game's `.bin` onto `install.bat`. It makes a copy; your file is not changed.
3. Open `play.bat`.

To update, put the new version over the old one and open `play.bat`. Saves, photos and settings stay.

## Playing in English

The text comes from your disc: an untouched US disc plays in English. What this project adds, the F10 debug menu and its notices, is in Portuguese on a computer in Portuguese and in English on any other. To set it yourself: F10 > Game > Language, or `language = en` under `[text]` in `port\bof4.ini`.

## Keys

| Key | What it does |
|---|---|
| F6 | starts a battle, while walking on the field |
| F7 | shows the graphics card in use and frames a second |
| F8 | fast forward |
| F9 | photo mode |
| F10 | debug menu |
| F11 | full screen |

## Back to the original

Everything can be switched off in the camp menu, under **Setting > Extras**, or in `port\bof4.ini`:

```ini
[window]
detail = 1            ; the PS1's resolution (1), twice (2) or four times (4)
widescreen = false    ; 4:3
hd2d = false          ; light, particles, water and lens
hd_sprites = false    ; the original sprites
hd_maps = false
hd_art = false
hit_effects = false

[camera]
third_person = false  ; the original camera
```

## Careful

After using the debug menu, do not save over your game: the story can end up inconsistent.

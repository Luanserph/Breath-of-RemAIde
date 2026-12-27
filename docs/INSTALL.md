# Installing

[Português](INSTALAR.md)

The launcher does it all: it checks your disc, downloads what is missing, builds the game and opens it.

<p align="center"><img src="img/launcher.jpg" alt="The Breath of Embers launcher, with the setup open" width="80%"></p>

## What you need

- 64-bit Windows 10 or 11.
- Your copy of **Breath of Fire IV for PS1, US release** (SLUS-01324), as a `.bin`. An `.iso` will not do, because it loses the sound and the movie.
- 12 GB of free disk space and, preferably, 16 GB of memory.
- A graphics card with Vulkan 1.3. Without one the game runs, but without the HD-2D finish.

## Installing

1. Download this repository with **Code > Download ZIP** and extract the whole folder, outside Program Files.
2. Open **Breath of Embers.exe**. If Windows shows "Windows protected your PC", click **More info** and **Run anyway**: the launcher has no paid signature. Its code is in [`launcher/`](../launcher).
3. Click **Choose the disc** and point to your `.bin`. The file is only read, never changed.
4. Click **Set up the game**.

The first time it downloads Odin (143 MB) and Microsoft's free compiler (about 2 GB). Windows asks for your permission for the second. Then it builds the game, which takes 5 to 20 minutes. From then on, open it and click **Play**.

The game is built on your PC because its program comes from your disc. That is why it cannot be here ready-made.

## Options

**Options** changes full screen, resolution, effects and the look of the menus before the game opens. The **Original** button, at the bottom, opens it with the PS1's picture. The saves are the same in both.

## Updating

Download the new version, extract it over the old one and open the launcher. The button becomes **Update**. Saves, photos and settings stay.

## If something goes wrong

The launcher says under **Setup** what happened and what to do. If that is not enough, click **Open log** and send `instalacao.txt` in an issue. The most common cause is too little memory: close your browser and try again.

## Without the launcher

With [Odin dev-2026-10](https://github.com/odin-lang/Odin/releases/tag/dev-2026-10) and Visual Studio Build Tools (C++) installed, follow [`fonte/README.md`](../fonte/README.md) from the `fonte` folder.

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

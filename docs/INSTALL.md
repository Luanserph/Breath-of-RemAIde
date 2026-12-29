# Installing

[Português](INSTALAR.md)

You do not need to know how to program. You point to your disc, click a button and wait. The launcher downloads what is missing, builds the game on your PC and opens it.

<p align="center"><img src="img/installing.jpg" alt="The four steps in the launcher: choose the disc, set up the game, wait while it builds and play" width="100%"></p>

## Before you start

Check that you have:

- [ ] **64-bit Windows 10 or 11.**
- [ ] **Breath of Fire IV for PS1, US release** (the disc's code is SLUS-01324), as a `.bin` file.
- [ ] **14 GB free** on your drive. Preferably, 16 GB of memory.
- [ ] **An internet connection**, the first time only. It is about 2 GB.
- [ ] **A graphics card with Vulkan 1.3.** Without one the game runs, but without the HD-2D look. If yours is from 2016 or later, update its driver and it should do.

The GOG and Steam versions do not work, because they are a different program. An `.iso` does not work either, because it loses the sound and the movie.

**You have the disc but no `.bin`?** Put the CD in your drive and use a program such as [ImgBurn](https://www.imgburn.com), with its option to create an image from a disc. It writes a `.bin` and a `.cue`. Keep them together.

## Step by step

**1. Download.** Get the `Windows-x64.zip` file from [Releases](https://github.com/Luanserph/Breath-of-RemAIde/releases/latest). If there is none there, use the green **Code > Download ZIP** button on the project's page.

**2. Extract.** Right-click the `.zip` and choose **Extract All**. Use an ordinary folder, such as `C:\Games\BreathOfEmbers`. Do not open it from inside the `.zip`, and do not put it in Program Files.

**3. Open `Breath of Embers.exe`.** Windows may show a blue screen saying "Windows protected your PC". Click **More info** and then **Run anyway**. It shows up because the launcher has no paid signature. Its code is in [`launcher/`](../launcher), if you want to check it.

**4. Click Choose the disc** and select your `.bin`. The launcher checks right away that it is the right version, and tells you if it is not. Your file is only read, never changed.

**5. Click Set up the game** and wait. The first time, this happens, in this order:

| Step | What it is | How much |
|---|---|---|
| Odin | the language the remake is written in | 143 MB |
| Microsoft's compiler | free, installed only once. **Windows asks for your permission: click Yes** | about 2 GB |
| Build the game | done on your PC, from your disc | 5 to 20 minutes |
| HD art | the scenery, portraits and movie from your disc, redrawn on your graphics card. Downloads 45 MB | 15 minutes to 1 hour |

Your PC may be slow while it builds. You can stop and pick up later from where it was. The HD art is the last step: to play before it is done, click **Stop** and then **Play**. **Resume the HD art** carries on with it.

**6. Click Play.** Next time, just open the launcher and click Play.

> **Why is it not ready-made?** The game's program comes from your disc, and it is Capcom's. So neither the built game nor its art can be shared, only the tool that makes both.

## Your first time in the game

- **Controller:** plug it in before you open the game. PlayStation, Xbox and Switch Pro pads work as they are. For the keyboard, you can see and change the buttons under **Setting**, in the camp menu.
- **Options:** in the camp menu, under **Setting > Extras**. All of them are optional.
- **Camera and view:** Extras also has a wider view for the field and for battle, if everything feels too close.
- **The PS1 look:** the **Original** button, at the bottom of the launcher, opens the game with the old picture. The saves are the same.

## If something goes wrong

The launcher says under **Setup** what happened and what to do. The most common cases:

| What you see | What to do |
|---|---|
| "This image will not do" | The file is an `.iso` or is incomplete. Rip the disc again as a `.bin` |
| "This disc is SLES..." or another code | It is another region's release. It has to be the US one |
| "Its program was modified" | The image has a patch that changes the game. Translations that only change the text work |
| It ran out of memory while building | Close your browser and other programs and click again |
| The HD art did not come out | The game works without it. Update your graphics driver and click **Make the HD art** |
| The game opens without the new look | Update your graphics driver. F7 shows which card is in use |
| Your antivirus blocked it | Allow the game's folder and click again |

Still stuck? Click **Open log** and send the `instalacao.txt` file in an [issue](https://github.com/Luanserph/Breath-of-RemAIde/issues). Say where it stopped.

## Updating

Download the new version, extract it over the old folder and open the launcher. The button becomes **Update**. Saves, photos and settings stay as they are.

## Uninstalling

Delete the folder. To keep your saves, first copy `bof4_slot1.mcd` and `bof4_slot2.mcd`, which are in `bof4-recomp\port`. Microsoft's compiler is removed from Windows' **Installed apps**, under the name Visual Studio Build Tools.

## Through RecompLauncher

The project comes with a `recomplauncher.json`. If you use [RecompLauncher](https://recomplauncher.com), it asks for the disc and opens our launcher the first time, to build the game. After that, Play goes straight in. This route has not been tested inside it yet. If you use it, tell us how it went.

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

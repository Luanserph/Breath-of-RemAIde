# What the port changes

Everything the native port adds to or changes from the original USA
PlayStation release. Settings live in `port/bof4.ini` (full list with
defaults in `port/src/qol/config.odin`); nearly all of them can also be
changed in game from the camp menu's Setting > Extras page. Features marked
*(not a game feature)* add something the original never had; the rest speed
up, fix or open up what it already does.

## High resolution art made on the player's PC

- `tools/hd` (its own program, built by the launcher) reads the maps'
  textures, the portraits, the dialogue faces, the camp's backdrop, the world
  map's ornaments and the opening movie off the player's disc, takes them
  through Real-ESRGAN on the graphics card, corrects them so that shrunk
  again they give the original, and writes the packs the game reads:
  `hd/mapas.N`, `hd/retratos.hd` and `hd/filme.N`. The recipes it follows
  (`hd/receitas`) hold only where each block and palette lies, no picture.
- It works in small batches kept in `hd/.fazendo`, so it can be stopped and
  goes on from there; a slow card gets the light network alone, and a page
  that comes back wrong from the driver is left as the game's own.

## The port itself

- The game's executable and its 24 overlays are statically recompiled from
  MIPS to Odin (`port/src/rec`), with a fallback interpreter for code the
  recompiler did not cover. No emulator core and no BIOS image: the PS1's
  CPU, GTE, GPU, SPU (with its reverb), CD-ROM, MDEC movies, XA audio, pads
  and memory cards are reimplemented (ps-recomp's `psx` package).
- Game routines are hooked or rewritten natively where that is faster or
  needed for a feature; game timing and save data stay compatible.
- Memory cards are files: `bof4_slot1.mcd` and `bof4_slot2.mcd`.

## Display and graphics

- Window: fullscreen toggle (Alt+Enter / F11), fit or integer scaling,
  nearest or linear filter, pause when unfocused (and Pause/P/guide button).
- Hi-res drawing: the scene at 1, 2 or 4 times the PS1 resolution, drawn on
  the GPU (Vulkan 1.3, default) or the CPU, in true colour with no dither.
- Widescreen *(not a game feature)*: 16:9 with more of the scene at the sides, in
  the field and in battle, at detail 2 and 4 (`ps-recomp/psx/render/wide.odin`);
  the 640-wide menus and the movies stay 4:3 in the middle.
- HD art *(not a game feature)*: the menus' windows, text, labels, icons and
  portraits redrawn in high resolution (`hd/ui.hd`, `ps-recomp/psx/render/hd.odin`),
  at detail 2 and 4; text is set at the new font's own advances.
- Smooth motion: an in-between picture for every repeated frame, so the
  30 fps game shows at 60/120/240 Hz (field and battle redraw the scene with
  blended matrices; other screens blend their prims, text only when the
  whole line moved as one).
- Optional smoothing of effects and textures at detail 2/4 (texels stay
  square with soft edges).
- HD-2D style extras on the third-person field *(not game features)*:
  bloom around additive effects, depth of field, per-map colour grade,
  vignette, distance fog.
- Cast shadows on the third-person field *(not a game feature)*: people cast
  their own shape on the ground instead of the round blob (`[window]
  cast_shadows`, `shadow_angle`, `shadow_length`, `shadow_dark`,
  `shadow_soft`), softer the further from the feet. Photo mode sets the light
  of each map (shadows and colour, `qol/light.odin`), kept in `luz.tsv`.
- Photo mode *(not a game feature)*: F9 on the field freezes the game and
  frees the camera; Enter saves a PNG in `photos/` (`qol/photo.odin`).
- Sky backdrop: outdoor maps fill the void past the map edge (seen from the
  low camera) with a sky/haze gradient per map.
- Depth buffer under the third-person camera, so floors no longer cut
  through people drawn in the game's painter order.
- See-through: only the pixels hiding the leader fade, by real depth.
- Longer, eased screen fades.
- Screen shake can be turned off.

- **HD-2D finish** (`hd2d`, on) *(not a game feature)*: on Vulkan the scene's
  picture, once drawn and before the menus and text go over it, gets ambient
  occlusion, clouds' shadows, light shafts, particles that suit the map, a
  lens that follows the party, bloom and a film-like tone (`ps-recomp`
  finish.odin, shaders/finish.comp; the look per scene in
  `src/qol/ambience.odin`). `particles`, `light_shafts` and
  `ambient_occlusion` turn its parts off; `time_of_day` lights outdoor maps
  for an hour, or through a day of 24 minutes.
- **Air and weather** *(not a game feature)*: each field map is one of sixteen
  kinds of place (a table by map, `src/qol/ambience_map.odin`), each with its
  own particles, shapes and motion (leaves, petals, butterflies, running sand,
  embers and ash, snow, drops, rising lights) and a haze drifting over the
  ground. `weather` picks the map's own, clear, rain, snow or changing; rain
  rings on the ground and dims the light. A walk with many lines drawn is
  taken for the game's own rain.
- **Water** (`water`, on) *(not a game feature)*: water polygons mirror the
  scene (screen-space, in shaders/finish.comp's `water`), with waves, light on
  the bed and glitter. Those whose texels the game rewrites are found in VRAM
  (`ps-recomp` water.odin), the still ones by flatness, colour, level and
  whether the party can walk there (`src/qol/water_quads.odin`).
- **Scanlines** (`scanlines`, 0) *(not a game feature)*: a television's lines
  over the picture (shaders/frame.comp).

- **HD sprites** (`hd_sprites`, on) *(not a game feature)*: on Vulkan the
  pieces of a person or monster are put together as they stand on the screen
  and redrawn in one of three styles (`sprite_style`): `pixel`, the drawing's
  own square pixels; `fine`, pixels half their size set by the pattern of the
  pixels round them (after xBRZ), each in one of the drawing's own colours; or
  `smooth`, the same scaling left as curves. `fine` and `smooth` have a
  thin line drawn in (`sprite_ink`); worked out once a cel (`ps-recomp`
  sprite_hd.odin, `M_HD` in shaders/hi_draw.glsl). The black patch a fighter's
  drawing has for a shadow is laid on the ground as a soft shade.
- **Sprite depth** (`sprite_depth`, 0.8) *(not a game feature)*: a drawing is
  taken for a relief, round at its outline and at its inner dark lines, and lit
  from above and one side, in whole steps a pixel at a time (`cel_relief` in
  `ps-recomp` sprite_hd.odin). 0 leaves it as drawn. The side is the one the
  map's sun comes from (`sprite_light`).
- **Casting ring** *(not a game feature)*: the ring of coloured bars round who
  casts a spell is drawn as shafts of light in the same colours (`cel_light`).
- **Gorge** *(not a game feature)*: map 0414 stands in white mist that shows
  through its ground from behind the leader; it takes the dust's colour, dark
  below the horizon (`crack_stage` in shaders/finish.comp, `CRACKED` in
  `src/qol/ambience.odin`).
- **Views behind a map** *(not a game feature)*: a painted view that starts at
  the screen's left side goes on past it in the wide view, turned over at the
  edge (`wide_scenery` in `ps-recomp` wide.odin), and a map cleared to a bright
  pure colour, which its own camera never shows, is cleared to a dim one.
- **HD opening movie** (`hd_movie`, on) *(not a game feature)*: the frames
  redrawn at 1280x960 (`hd/filme.1` and on), found by the picture the console
  shows, with Portuguese lines of their own (`ps-recomp` host/movie_hd.odin).
- **HD maps** (`hd_maps`, on) *(not a game feature)*: on Vulkan the world's
  and the battlefields' texture pages at four times their size (`hd/mapas.1`
  and on), found by the texels VRAM holds, tile by tile; a tile the game
  changes as it goes (water, torches) stays the game's, and a palette it fades
  fades them (`ps-recomp` tex_hd.odin, `map_colour` in shaders/hi_draw.glsl).
  With it the stairs of the scene's outlines are smoothed (`stair_smooth` in
  shaders/finish.comp), and those of a cast shadow.
  The pack also has the scenes of the dragons' attacks and other spells,
  whose 16-colour pages take up to seven palettes each.
- **Dragon scenes** *(not a game feature)*: while a skill plays a scene of its
  own (`cinematic_scene` in `src/qol/cinematics.odin`) the battle's dust and
  haze stay out of it, and the trail the game makes of the picture before
  fades towards the console's sides in the wide view (`trail_of` in
  `ps-recomp` echo.odin).
- **HD world map** *(not a game feature)*: `hd/mundi.hd`, a third art pack with
  its frame, legend, plates and place names, and fishing's menu; the
  traveller is scaled as the field's people are.
- **HD battle figures** *(not a game feature)*: `hd/luta.hd`, the numbers and
  words that spring out of a hit, the icons of the menus, the bag and the
  spells, the enemy's bar and what else the first pack left out. They burst out large and settle, a little
  larger the more they are worth, red when the party is hit
  (`src/qol/popup.odin`, `hd_pop_add` in `ps-recomp` hd.odin).
- **Hit effects** (`hit_effects`, on) *(not a game feature)*: sparks, a flash
  and a short shake where a blow lands, rising lights for a heal
  (`src/qol/impact.odin`).
- **HD title** *(not a game feature)*: `hd/titulo.hd`, a second art pack with
  a backdrop for the screen's plain rectangle, going on at the window's sides
  (`hd/titulo.jpg`).

- **Status screen** *(not a game feature)*: with the wide view, the camp
  menu's Status windows part to the sides and the character's own picture,
  a file of the player's in `personagens/`, stands between them
  (`src/qol/status_screen.odin`, `ps-recomp` hd_art.odin). Files in
  `personagens/retratos/` take the place of the menus' portraits.

## Field

- **Third-person camera** *(not a game feature)*: the game's own height
  and angle, following behind the leader while walking, free turning on
  every map, L1/R1 (mouse wheel) zoom. Spring arm and exact sub-pixel view for jitter-free motion. The
  arm comes in before roofs and awnings over the leader, walls beside the
  lens, and walls a turn is about to swing behind the leader.
- Camera: faster L1/R1 turns (default 3x), hold to keep spinning, right
  stick and right-mouse drag turning on free-angle maps (optionally all
  maps), Reverse in the game's options also reverses them.
- Movement: the left stick walks at its exact angle (run past a set tilt),
  walking starts on the first frame, and the leader moves freely at any
  angle instead of cell to cell.
- **Native field engine**: collision/ground heights, floors and map drawing
  rewritten natively, same results as the game's code. Edited maps can be
  loaded from `BOF4_MAPS=<dir>` (`bof4tools map-block` unpacks/packs map
  blocks), including added Z levels. F4 on the field opens an in-game map
  editor (cells, heights, textures, exits) that saves `<map>.edit` patches.
- **Seamless sections**: neighbouring sections of a map are drawn around the
  loaded one, so rooms and corridors join without a cut.
- **Instant doors**: a town door to a room seen before (or loaded in the
  background by a forked copy of the game) opens at once, with no load;
  doorways show the room behind instead of a dark opening.
- Random encounter rate 0-16x (0 = none).
- Minimap *(not a game feature)*: round map of the walkable ground in the
  top-left corner, turned with the camera, N for north; Select toggles it.
  It replaces the game's compass.
- **Quest tracker** *(not a game feature)*: the field's Menu button pops up
  the current objective; also a Journal row in the camp menu.
- Start opens the camp menu (the PAUSE screen is gone).
- **Combo dog** *(not a game feature)*: a travelling dog in towns along the
  story teaches the magic combos a level at a time: Sarai (the town's own
  dog), then Synesta, Wyndia and Shyde, where he is added with a portrait
  of his own. In four world map "?" scenes he teaches the four character
  specials (Phoenix, Mudslide, Ice Sword, Reflect) and their recipes. The
  Journal says where he was last seen and which scene to try.
- Dialogue portraits no longer vanish in third-person (a stale sprite depth
  at a reused packet address hid them), nor blink out for a frame while
  their text prints.
- **Dengeki store** (off by default): the store cut from the US release
  reopened in a forest south-west of Mt. Glom, in English when the files from
  `bof4tools dengeki-patch` are present.

## Text and menus

- Messages: instant pages, or hold confirm to reveal and turn pages.
- Opening movie subtitles (`[text] subtitles`, on by default): its Japanese
  voice lines, left untranslated in the US release, show in English at the
  bottom of the picture.
- Gear descriptions (`[text] descriptions`, on by default; Extras "Gear
  text"): 22 weapons, armor and accessories whose hidden effects the US text
  leaves out say what they do (Render's growth, the Rigs' resists, Topaz
  Tear's Holy absorb, Dragon Blade's x1.5 vs. dragons and so on), written
  from the battle code. See docs/battle.md "Item descriptions".
- Save anywhere from the camp menu; autosave on entering each field map to
  the slot 2 card (save 15 by default), so card 1 saves are never
  overwritten.
- Setting screen: a fifth command, Extras, with every port option; the
  Buttons screen redrawn as a controls screen.
- Masters panel *(not a game feature)*: F2 or the camp menu's Masters command
  lists every master with portrait, pupil, counter, each reward and what it
  needs (green when ready) and the level-up bonus; a notice when a reward is
  ready.
- Button prompts in text, help lines and world map legends follow the device
  in use (pad or keyboard/mouse).
- Full keyboard, mouse and controller rebinding (`[keys]`, `[pad]`, and the
  game's action buttons in `[controller]`), rebindable in game.
- Mouse menus (`[mouse] menus`): moving the pointer over a row of any menu
  drawn with the game's highlight bar (CURSOR_DRAW 0x80151f54, style 0 =
  the list taking input) taps Up/Down until the bar is under it; a click
  during the move confirms on arrival. Battle command menus draw their own
  cursors and are not covered.

## Battle

- Speed 1-8x real time; quick turns (no pause between actions), quick idle
  (no dead time while a damage number settles), quick victory (short counts,
  pages go on by themselves).
- Damage and healing numbers over combatants *(not a game feature)*.
- Skip a skill's cinematic (dragon transformations) after it has played once.
- **Enemy-skill learning**: seeing a learnable skill always teaches it, no
  Guard needed; overflow goes to the skills reassigned at camp. The first
  command input lists each enemy's learnable skills (green once learned).
- Guard pays: a member who guards a round regains a fifth of max AP.
- **Identify** (skill 239, cut from the US release) restored: Scias learns it
  at level 3 and it shows an enemy's HP, resistances and spoils.
- **Combos** *(not game features)*: a Combos page in the F2 panel (names
  hidden until performed), a Combos line in the Special > Magic list (or
  Select) that sets both members' spells at once, and combo mastery
  (5 levels by uses, +5 chain chance each, the fifth sure; a combo never
  performed always chains).
- Tuning: EXP and zenny rates, damage dealt and taken (0.25-16x), status
  effect chance on enemies (0-4x, immune stays immune).
- **Enemy AI** in 7 tiers above the original (aware, smart, clever,
  tactical, cunning, ruthless, mastermind); enemies never cast a skill
  they lack the AP for, and with "By strength" each enemy's tier follows
  its max HP against the party's (bosses think hardest). With "Moods" each
  kind of enemy has a personality (coward, pack, brute...) and turns
  desperate, enraged, cautious or cocky as the fight goes.
- Timed attacks and parries (off by default) *(not game features)*: a press
  as a plain attack lands gives x1.5/x1.2 damage, or no/half damage taken.
- **Rebalanced mode** (off by default): enemies with 1.5x HP (2x from 10000), attack
  spells stronger but dearer, debuffs and heals cost more, staves, robes and
  rings give Wisdom, more HP per level, less EXP from GoldGang/Gold Fly and
  less zenny late, hits on enemies capped at 9999 (no Kaiser one-shots), and
  a chained combo costs the second member extra AP.
- KO max-HP loss: a member KO'd at the end of a battle loses a tenth of
  max HP (up to 5 times) until an inn (or camp, or off).

## Minigames

- Slow motion for fishing, the Sandflier hunt and Kecak (down to 0.25x),
  with sound kept on the beat.
- Audio latency setting (20-250 ms) for rhythm timing.

## Disc

- Instant loading: the game runs at full speed while the disc reads behind a
  still picture.
- Skip black: full speed while the screen is all black.
- Movies and streamed audio keep their normal pace.

## Pace

- Fast forward (F8 or the right stick's press, `[game] fast_forward`, x2..x4):
  the sound goes along, higher.
- F7 shows the graphics card drawing, pictures a second and the host's load.
- A host that falls behind leaves the in-between pictures out for a while and
  slows the sound with the game instead of letting it break up.
- Shapes drawn see-through with the screen itself (`render/echo.odin`) take it
  from the high resolution picture: no waiting for the card at each polygon, no
  grain, and no stray memory at the wide view's sides.
- On the graphics card only the picture crosses the bus each frame; the depth
  and ghost buffers stay on it. A card of its own is taken before the one in
  the processor.

## Debug and modding aids *(not game features)*

- **Language** (`[text] language`, auto) *(not a game feature)*: the port's own
  menu and notices in Portuguese or English (`src/qol/language.odin`).
- Debug menu (F10, `qol/debug.odin`): jump to any map, start any battle or boss, turn the next attack into any spell or dragon,
  turn features on and off, protect or heal the party; autosave stays off once it
  has changed the game. Autoplay scripts drive it too: `jump M S`, `battle AREA
  BOSS`, `photo YAW PITCH ZOOM LIGHT`, `debug KEY`, `later MS KEY`.

- The debug menu's Party page puts any of the six in the party (Fou-Lu alone)
  and loads the map again with them.
- Skill cinematics are told apart by the skill, not by the first file they load,
  which several share; `skip_seen` is off unless asked for (`[battle] scenes`).
- The card's draws and conversions are sent without waiting for them; they are
  waited for when the host next touches the picture (`vk_settle`, `vk_host`).
  `BOF4_IN_STEP=1` waits for each, to check one way against the other.
- Redrawing sprites takes at most 5 ms of a vblank (`sprite_hd.odin`), and the
  camp's menus and the shops get no in-between pictures (`tween.odin`).
- With vsync at 120 Hz or more a late picture gives up a refresh, so the game
  and its sound keep their speed (`vsync_owed`, `host/window.odin`).
- The port's own menus and lines read in Portuguese beside a Portuguese disc
  (`qol/text_pt.odin`); skills keep the disc's names.
- The windows have three looks (`[window] skin`, `render/hd_skin.odin`), dyed from
  one set of art.
- A texture page known under another palette takes its colours from the game and
  its lines from the art (`map_tinted` in `shaders/hi_draw.glsl`): what glows and
  pulses is in high resolution too.
- Scenery casts shadows (`hidden_sun` in `shaders/finish.comp`): each pixel walks
  the depth picture towards the sun, half size, with the ambient occlusion.
  `ambience.odin` sets how strong by sky, hour and weather.
- Leaves and grass sway: map polygons that are green and cut out
  (`render/leaves.odin`) are marked in the picture and moved by the finish
  (`windy` in `shaders/finish.comp`), in gusts that cross the land.
- The title screen is the port's (`qol/title_screen.odin`), drawn over the
  game's in the window (`host.cover_hook`) with `hd/titulo.*`; its Continue
  loads the save written last (`bof4_ultimo.txt`) through the game's own load
  screen, unseen.
- What burns lights what is round it (`glow_down`, `glow_gather`, `glow_blur`
  in `shaders/finish.comp`): the scene's ember reds are gathered at four sizes
  and laid on the surfaces that face them, the darker the place the more
  (`ambience.odin`).
- Timed hits have their own picture (`qol/timed_art.odin`, `timed_art.png` made
  by `tools/timed_art.py`), drawn in the window over the game's. When each
  blow lands is known from `timed_leads.txt` (`tools/timed_leads.py`) and what
  was learned since. Enemies' magic is not a blow; the heaviest blows show a
  red plate and cannot be parried.
- A fighter's shadow is told from the blacks of its drawing patch by patch
  (`shade_only` in `render/sprite_hd.odin`).
- The options and the camp menu's front page are redrawn in the window
  (`qol/ember*.odin`, with `ember_art.png` made by `tools/ember_art.py`; what
  each option does is in `qol/option_words.odin`). The options lie over the game
  as it runs (F1). `[window] new_menu = false` gives the game's own back, and
  `skin = ember` is the windows' look that goes with them. Items, Magic, Equip, Status and Change are laid
  out anew (`ember_pages.odin`) from what the game draws, read prim by prim
  (`ember_cast.odin`) and left out of its own picture. The field as last seen, blurred, lies behind
  the game's own camp pages (`hd_wall_put`). `[controller] by_place` reads a
  Nintendo pad's face buttons by where they are, not by their letters.
- `registro.txt` (`host/record_log.odin`): each run's pace, slow pictures, where
  their time went, and what the game was doing if it stopped or fell.
- `BOF4_DEBUG_DIR` input recording and F12 snapshots (picture, RAM, VRAM);
  `BOF4_CAPTURE` real-time video capture.
- `BOF4_WARP` to load any save on another map; `BOF4_NPC_SPRITE` to list and
  swap NPC sprites; `BOF4_AUTO` / `BOF4_CHEAT` test autopilot.
- Root `docs/` (battle, field, graphics, text, disc files, overlays, an
  address map built from the port's named constants) and `tools/` for
  modders.
- 0.32: `[window] letters` sizes the HD letters and figures
  (`render.hd_text`); `[camera] mouse_look` turns the camera by the mouse
  alone (`host.mouse_look`); the panel's pages are drawn by the new menu
  (`qol/ember_book.odin`); `skip_black` leaves alone a window drawn over
  whole (`host.cover_whole`); the new menu's icons and portraits come from
  the packs (`render.hd_art_at`).
- 0.37: `[camera] wide_field` and `wide_battle` (1 to 1.4) divide the lens's H,
  and in battle each sprite's scale with it (`third_person.odin` `wide_now`,
  `wide_battle`). Figures shrink half as much as letters with `[window]
  letters` (`hd_figure`), and "Level up!", drawn in two pieces, stays whole.
- 0.36: a blow timed right (`qol/impact.odin` `impact_timed`, with
  `hit_effects` and `hd2d`) sends out a ring that bends the picture; a perfect
  one also closes the lens in on it, darkens what is round it (until 0.39 it also
  slowed time, and the sound with it) (finish.comp `out_stage`, `Finish_Look.punch`). Hits
  timed in a row within one action make it larger.
- 0.35: a column of light (a ring of 24 or more tall additive strips) takes a
  round column's thickness as its brightness, so it reads as a beam
  (`column_light`, with `smooth_effects`). In the wide views a battlefield's
  ground goes on past its black rim: tiles with an unshared black side are lit
  and laid again as fading mirrored copies (`qol/arena.odin`, scene
  `World_Rim`), and the black tiles past them are left out.
- 0.33: `[window] ultrawide` shows 64:27 instead of 16:9 (`render.wide_shape`:
  the squeeze is num / den everywhere, shaders included).
- 0.39: free walking takes the diagonal steps the grid allows between two
  closed cells (`corner_cut` in `qol/free_move.odin`; canyon 0414 at 21,27 and
  18,28). The HD maker sends small pictures in sheets of 320 x 240 and checks
  each piece that comes back (`asks_answer` in `tools/hd/portraits.odin`). The
  run log counts the pictures that came late (`puladas`).
- 0.40: a program the game hands the leader to while standing (a jump, confirmed) is
  left alone (`free_stand`). Under the wider battle lens a sprite is laid at its
  own size and shrunk whole (`sprite_shrink` in `qol/sprite_weld.odin`, corners in
  sixteenths in `render/exact.odin`). The canyon's cave has a cave's air
  (`cave_part`), and an echo whose corners tremble by a pixel, the heat over a
  fire, comes from the hi-res picture (`ECHO_WARP`).
- 0.41: a page of 16-bit texels at VRAM's right end no longer counts as read past
  the columns a draw uses (`Prim_Mode.columns`, `texture_cells`): it went on into
  the frame buffers, so each piece of a light waited for the card (190 submits a
  picture in a dragon form's scene, now 12). The wall of light in that scene goes
  on past the wide view's sides and takes its curve (`beam_part`, `beam_draw` in
  `render/wide.odin`), so forms 211 to 224 keep the wide view. Scenes and movies
  that stay 4:3 light the window's sides (`host.sides_lit`). Past a battlefield's
  cliffs lies the scene's own colour in shadow (`arena_void`). `[window]
  auto_detail` takes the scene from 4x to 2x when drawing takes nearly all of a
  vblank for seconds (`qol/auto_detail.odin`, `host.draw_load`).
- 0.42: with the third-person camera the port's own tile drawing also serves maps
  that use the game's first two per-polygon helpers, waves and tints
  (`quad_move`, `quad_tint` in `qol/map_geometry.odin`; 0400, 0401, 040c, 0410,
  0418, 041b, 041c, 0423, 0433, 044a). The game's own passes, used there before,
  leave out nothing in 3D: a forest took all 1024 packets and the ground, drawn
  last, was left black.
- 0.43: over sand the game's drawn lines are wind, not rain (`sky_now`). The
  finish's splat stage shares a particle's rows among the invocations of its
  group and walks only the shape's own span of each. The opening's desert maps
  (0817, 081e) stay 4:3 with lit sides (`OPENING` in `qol/cinematics.odin`).
  `qol/auto_detail.odin` counts real seconds and has a second step, without
  shafts and ambient occlusion. A crash notes the module it was in, the address
  it touched and the return addresses on the stack.

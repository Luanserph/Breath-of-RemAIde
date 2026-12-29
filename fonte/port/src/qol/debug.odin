// Debug mode (not a PS1 feature): F10 opens a menu over the field or a battle
// to go to any map, start any battle, turn features on and off and keep the
// party safe while testing. It is driven by the keyboard alone (arrows, Page
// Up and Down for the pages, Enter, Escape or F10 to leave) and hides the pad
// from the game while it is up.
//
// A map reached this way may lack what its story set up. So nothing done here
// reaches the player's saves: from the first use, autosave stays off until
// the game closes (debug_used), and "Voltar" goes back to where the party
// stood before the first jump.
//
// A jump asks for the map as a script would (script_request). The arrival
// cell of an arbitrary map is not known beforehand, so the jump first loads
// the map on any cell, then reads its collision grid, and when that cell is
// not one to stand on asks for the map again on the open cell nearest its
// middle.
//
// A battle flags a random encounter on the leader's next step, takes that
// step for the player, and swaps the battle's file as it is loaded
// (file_load), as autoplay's `boss` does.
package qol

import "core:fmt"
import "core:unicode/utf8"
import "core:slice"

import cpu "ps:psx/cpu"
import host "ps:psx/host"
import io "ps:psx/io"
import render "ps:psx/render"
import sdl "vendor:sdl2"

@(private = "file")
FILE_LOAD :: 0x8013b6f4 // a0 = file index
@(private = "file")
BATTLE_AREA :: 0x8011dee9
@(private = "file")
BATTLE_BOSS :: 0x8011deeb
@(private = "file")
AREAB_FILE :: 0x14b // AREAB000.EMI; AREAB130 is the last, BOSS001 follows
@(private = "file")
AREAS_LAST :: 130
@(private = "file")
BOSSES :: 32
@(private = "file")
MODE_BATTLE :: 5
@(private = "file")
OBJ_POS :: 0xc
@(private = "file")
ZENNY_ADD :: 10000
@(private = "file")
ZENNY_MAX :: 9999999
@(private = "file")
CHAR_HP :: 20
// The story flags in the saved game region (docs/story-and-maps.md).
@(private = "file")
STORY_FROM :: 0x8011b5c0
@(private = "file")
STORY_TO :: 0x8011b898

// Story steps a map waits for with the party held: set on a jump there.
@(private = "file")
STORY_STEPS := [?]struct {
	map_id, at: u32,
	bits:       u32,
}{{0x1000, 0x8011b7e0, 1}} // Sarai: the talk on arriving

// In FIELD_FLAGS: a scene holds the leader where he stands. A scene cut short
// by a jump leaves them set, on every map after.
@(private = "file")
SCENE_HOLDS :: 0x48

// Towns say("Ir para a próxima cidade", "Go to the next town") passes over: from an early save they start
// a scene that keeps the party.
@(private = "file")
TOWNS_HELD := [?]int{0x02, 0x03, 0x05, 0x09, 0x0b, 0x10, 0x11, 0x18, 0x21, 0x2f}

// Vblanks a jump waits for control on its map, and a battle to start.
@(private = "file")
JUMP_WAIT :: 60 * 20
@(private = "file")
FIGHT_WAIT :: 60 * 10
// Vblanks the leader paces each way for a battle.
@(private = "file")
PACE :: 20

// The maps by the letter of their file: the id's high byte and how many.
@(private = "file")
Area :: struct {
	name, en: string,
	bits:     u32,
	last:     int,
}
@(private = "file")
AREAS := [4]Area{{"Cidade", "Town", 0x1000, 55}, {"Interior", "Indoors", 0x0200, 60}, {"Caminho", "Path", 0x0400, 175}, {"Evento", "Event", 0x0800, 80}}

@(private = "file")
Page :: enum {
	Batalha,
	Grupo,
	Lugares,
	Visual,
	Jogo,
}

@(private = "file")
Row :: enum {
	Kind,
	Map,
	Section,
	Go,
	Next_Town,
	Back,
	Free,
	Fight_Here,
	Area,
	Area_Names,
	Boss,
	Boss_Names,
	Cast,
	Member,
	Member_Go,
	Member_Back,
	Option,
	Fast,
	Fast_Times,
	Status,
	Safe,
	Strong,
	Heal,
	Zenny,
	Encounters,
	Autosave,
	Language,
}

// The features the Visual page turns on and off.
@(private = "file")
VISUAL := [?][3]string {
	{"widescreen", "Tela larga 16:9", "Widescreen 16:9"},
	{"skin", "Estilo das janelas", "Look of the windows"},
	{"hd_art", "Menus e textos em HD", "HD menus and text"},
	{"hd_maps", "Cenários em HD", "HD maps"},
	{"hd_sprites", "Personagens em HD", "HD characters"},
	{"sprite_style", "Estilo dos personagens", "Character style"},
	{"sprite_ink", "Traço nos personagens", "Character lines"},
	{"sprite_depth", "Volume nos personagens", "Character depth"},
	{"hd_movie", "Filme de abertura em HD", "HD opening movie"},
	{"hd2d", "Visual HD-2D", "HD-2D look"},
	{"particles", "Partículas no ar", "Particles in the air"},
	{"light_shafts", "Raios de luz e nuvens", "Light shafts and clouds"},
	{"ambient_occlusion", "Sombra de contato", "Contact shadows"},
	{"time_of_day", "Hora do dia", "Time of day"},
	{"weather", "Clima", "Weather"},
	{"water", "Reflexo na água", "Water reflections"},
	{"hit_effects", "Impacto dos golpes", "Hit effects"},
	{"cast_shadows", "Sombra com silhueta", "Cast shadows"},
	{"bloom_effects", "Brilho dos efeitos", "Glow of effects"},
	{"depth_of_field", "Desfoque de fundo", "Background blur"},
	{"color_grade", "Cor por mapa", "Colour by map"},
	{"vignette", "Cantos escuros", "Dark corners"},
	{"smooth_textures", "Texturas suaves", "Smooth textures"},
	{"detail", "Resolução", "Resolution"},
	{"third_person", "Câmera em 3a pessoa", "Third-person camera"},
	{"minimap", "Minimapa", "Minimap"},
	{"scanlines", "Linhas de TV (scanlines)", "Scanlines"},
}

@(private = "file")
Jump :: struct {
	map_id, section: u32,
	x, z:            i32, // cells
	facing:          u32,
}

@(private = "file")
Phase :: enum {
	None,
	Asked, // on any cell
	Placed, // again, on an open one
}

@(private = "file")
dbg: struct {
	open:      bool,
	toggle:    bool,
	fight_key: bool,
	// The battle file enemies_of last read, and its text.
	names_of:  u32,
	names:     [64]u8,
	names_n:   int,
	keys:      [dynamic]sdl.Scancode,
	next_key:  proc(k: sdl.KeyboardEvent) -> bool,
	next_pad:  proc(held: u16) -> u16,
	page:      Page,
	row:       int,
	used:      bool,
	// The Lugares page's choice.
	kind, num: int,
	section:   int,
	// The jump under way.
	phase:     Phase,
	jump:      Jump,
	wait:      int,
	home:      Jump,
	home_set:  bool,
	// The story flags as they were then, put back with the party.
	story:     [STORY_TO - STORY_FROM]u8,
	// The battle asked for (-1 none, 0 the map's own), and which kind.
	area:      int,
	boss:      int,
	fight:     bool,
	fight_t:   int,
	swap_area: int, // -1 none
	fight_here: bool, // the map's own
	swap_boss: int, // 0 none
	file_load: cpu.Func_Proc,
	message:   string,
	safe:      bool,
	strong:    bool,
	// What the party's next attack turns into (an index of CASTS, 0 none),
	// and the battle's phase as last seen.
	spell:     int,
	// The party as chosen (record indices, EMPTY_SLOT none), and as it was
	// before the first change.
	group:     [PARTY_SLOT_COUNT]u32,
	group_was: [2][PARTY_SLOT_COUNT]u32,
	group_set: bool,
	phase_was: u32,
}

// The skills debug mode can turn an attack into: the dragons' first, then the
// party's spells.
@(private = "file")
CASTS := [?]u8{0, 60, 61, 62, 63, 64, 65, 66, 74, 75, 67, 68, 69, 70, 71, 72, 73, 77, 78, 79, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 38, 40, 43, 44, 47, 49, 50, 51, 53, 56, 57}

// Actions a combatant takes (its record's kind and skill, battle.md).
@(private = "file")
ACT_ATTACK :: 1
@(private = "file")
ACT_MAGIC :: 4

// Whether the next attack turns into a skill chosen here.
@(private)
debug_casting :: proc() -> bool {
	return dbg.spell != 0
}

// As the party's commands are in, the first attack among them turns into the
// skill chosen.
@(private = "file")
cast_tick :: proc() {
	if cpu.lhu(GAME_MODE) != MODE_BATTLE {
		dbg.phase_was = 0
		return
	}
	now := cpu.lbu(CHOOSING_PHASE)
	defer dbg.phase_was = now
	if dbg.spell == 0 || dbg.phase_was != 1 || now == 1 {
		return
	}
	for i in u32(0) ..< 6 {
		p := party_combatant(i)
		if cpu.lbu(p + 313) == ACT_ATTACK {
			cpu.sb(p + 313, ACT_MAGIC)
			cpu.sh(p + 314, u32(CASTS[dbg.spell]))
			dbg.used = true
			return
		}
	}
}
@(private = "file")
CHOOSING_PHASE :: 0x8011ded4

// The game's second list of the party, in the order of the camp's screens.
@(private = "file")
PARTY_ORDER :: 0x8011b6b4
@(private = "file")
CHAR_FOU_LU :: 6
@(private = "file")
MEMBER_NAMES := [CHAR_COUNT]string{"Ryu", "Nina", "Cray", "Scias", "Ursula", "Ershin", "Fou-Lu"}

@(private = "file")
group_read :: proc() -> (list: [2][PARTY_SLOT_COUNT]u32) {
	for i in u32(0) ..< PARTY_SLOT_COUNT {
		list[0][i] = cpu.lbu(PARTY_SLOTS + i)
		list[1][i] = cpu.lbu(PARTY_ORDER + i)
	}
	return
}

// Put the party together anew and load the map again, for who walks it.
@(private = "file")
group_write :: proc(list: [2][PARTY_SLOT_COUNT]u32) {
	if !has_control() {
		dbg.message = say("Só dá para trocar andando pelo campo", "Only while walking on the field")
		return
	}
	if !dbg.group_set {
		dbg.group_was, dbg.group_set = group_read(), true
	}
	for i in u32(0) ..< PARTY_SLOT_COUNT {
		cpu.sb(PARTY_SLOTS + i, list[0][i])
		cpu.sb(PARTY_ORDER + i, list[1][i])
		if who := list[0][i]; who < CHAR_COUNT {
			// Nobody joins fallen.
			rec := char_record(who)
			cpu.sh(rec + CHAR_HP, cpu.lhu(rec + RECORD_HP_MAX))
		}
	}
	dbg.used = true
	jump_to(here(), .Placed)
}

// The party is `who` alone (autoplay).
@(private)
debug_alone :: proc(who: u32) {
	list: [2][PARTY_SLOT_COUNT]u32
	for &l in list {
		l = EMPTY_SLOT
		l[0] = who
	}
	group_write(list)
}

@(private)
debug_init :: proc() -> bool {
	dbg.next_key, dbg.next_pad = host.key_hook, host.pad_hook
	host.key_hook, host.pad_hook = debug_key, debug_pad
	dbg.swap_area, dbg.boss, dbg.area = -1, 1, 1
	ok: bool
	dbg.file_load, ok = cpu.hook(FILE_LOAD, file_load)
	if !ok {
		fmt.eprintf("debug: file loader %08x not found\n", FILE_LOAD)
	}
	return ok
}

// Whether debug mode changed the game since it started: autosave then leaves
// the player's cards alone.
@(private)
debug_used :: proc() -> bool {
	return dbg.used
}

// Whether a battle was asked for: the next step of the leader starts it.
@(private)
debug_fight_due :: proc() -> bool {
	return dbg.fight
}

// Whether hits on the party do nothing.
@(private)
debug_unhurt :: proc() -> bool {
	return dbg.safe
}

@(private = "file")
file_load :: proc() {
	file := cpu.state.r[4]
	if file >= AREAB_FILE && file <= AREAB_FILE + AREAS_LAST {
		if dbg.swap_boss != 0 {
			cpu.sb(BATTLE_AREA, u32(dbg.swap_boss))
			cpu.sb(BATTLE_BOSS, u32(dbg.swap_boss))
			cpu.state.r[4] = u32(AREAB_FILE + AREAS_LAST + dbg.swap_boss)
		} else if dbg.swap_area >= 0 {
			cpu.sb(BATTLE_AREA, u32(dbg.swap_area))
			cpu.state.r[4] = u32(AREAB_FILE + dbg.swap_area)
		} else if dbg.fight_here && file == AREAB_FILE {
			// A map with no enemies of its own leaves group 0, a test one.
			cpu.sb(BATTLE_AREA, 1)
			cpu.state.r[4] = AREAB_FILE + 1
		}
		dbg.fight_here = false
		dbg.swap_boss, dbg.swap_area = 0, -1
	}
	dbg.file_load()
}

@(private = "file")
debug_key :: proc(k: sdl.KeyboardEvent) -> bool {
	sc := k.keysym.scancode
	if sc == .F6 {
		if k.type == .KEYDOWN && k.repeat == 0 {
			dbg.fight_key = true
		}
		return true
	}
	if sc == .F10 {
		if k.type == .KEYDOWN && k.repeat == 0 {
			dbg.toggle = true
		}
		return true
	}
	if dbg.open {
		#partial switch sc {
		case .UP, .DOWN, .LEFT, .RIGHT, .PAGEUP, .PAGEDOWN, .RETURN, .SPACE, .ESCAPE:
			append(&dbg.keys, sc)
			return true
		}
	}
	return dbg.next_key != nil && dbg.next_key(k)
}

// The same keys from an autoplay script (`debug up`).
@(private)
debug_press :: proc(name: string) -> bool {
	switch name {
	case "open":
		dbg.toggle = true
	case "up":
		append(&dbg.keys, sdl.Scancode.UP)
	case "down":
		append(&dbg.keys, sdl.Scancode.DOWN)
	case "left":
		append(&dbg.keys, sdl.Scancode.LEFT)
	case "right":
		append(&dbg.keys, sdl.Scancode.RIGHT)
	case "page":
		append(&dbg.keys, sdl.Scancode.PAGEDOWN)
	case "ok":
		append(&dbg.keys, sdl.Scancode.RETURN)
	case:
		return false
	}
	return true
}

@(private = "file")
debug_pad :: proc(held: u16) -> u16 {
	held := dbg.open ? 0 : held
	return dbg.next_pad != nil ? dbg.next_pad(held) : held
}

// The rows of page p.
@(private = "file")
rows_of :: proc(p: Page) -> []Row {
	@(static) lugares := [?]Row{.Next_Town, .Kind, .Map, .Section, .Go, .Back, .Free}
	@(static) batalha := [?]Row{.Fight_Here, .Area, .Area_Names, .Boss, .Boss_Names, .Cast}
	@(static) visual: [len(VISUAL)]Row
	@(static) jogo := [?]Row{.Fast, .Fast_Times, .Status, .Safe, .Strong, .Heal, .Zenny, .Encounters, .Autosave, .Language}
	@(static) grupo := [?]Row{.Member, .Member, .Member, .Member, .Member, .Member, .Member_Go, .Member_Back}
	switch p {
	case .Grupo:
		return grupo[:]
	case .Lugares:
		return lugares[:]
	case .Batalha:
		return batalha[:]
	case .Visual:
		for &r in visual {r = .Option}
		return visual[:]
	case .Jogo:
		return jogo[:]
	}
	return nil
}

@(private = "file")
option_find :: proc(key: string) -> ^Option {
	for &o in options {
		if o.key == key {
			return &o
		}
	}
	return nil
}

@(private = "file")
map_chosen :: proc() -> u32 {
	return AREAS[dbg.kind].bits | u32(dbg.num)
}

@(private = "file")
yes :: proc(on: bool) -> string {
	return on ? say("Sim", "Yes") : say("Não", "No")
}

@(private = "file")
row_text :: proc(r: Row, i: int) -> (label, value: string) {
	switch r {
	case .Kind:
		return say("Tipo de mapa", "Kind of map"), say(AREAS[dbg.kind].name, AREAS[dbg.kind].en)
	case .Map:
		return say("Número", "Number"), fmt.tprintf(say("%d de %d", "%d of %d"), dbg.num, AREAS[dbg.kind].last)
	case .Section:
		return say("Parte do mapa", "Part of the map"), fmt.tprintf("%d", dbg.section)
	case .Go:
		return fmt.tprintf(say("Ir para o mapa %04X", "Go to map %04X"), map_chosen()), ""
	case .Next_Town:
		return say("Ir para a próxima cidade", "Go to the next town"), ""
	case .Back:
		return say("Voltar para onde eu estava", "Back to where I was"), dbg.home_set ? fmt.tprintf("%04X", dbg.home.map_id) : "-"
	case .Free:
		return say("Soltar o personagem preso", "Free a stuck character"), ""
	case .Fight_Here:
		return say("Lutar agora (F6)", "Fight now (F6)"), ""
	case .Area:
		return say("Lutar com o grupo", "Fight group"), fmt.tprintf(say("%d de %d", "%d of %d"), dbg.area, AREAS_LAST)
	case .Area_Names:
		return "", enemies_of(u32(AREAB_FILE + dbg.area))
	case .Boss:
		return say("Lutar com o chefe", "Fight boss"), fmt.tprintf(say("%d de %d", "%d of %d"), dbg.boss, BOSSES)
	case .Boss_Names:
		return "", enemies_of(u32(AREAB_FILE + AREAS_LAST + dbg.boss))
	case .Member:
		who := dbg.group[i]
		return fmt.tprintf(i < 3 ? say("Frente %d", "Front %d") : say("Atrás %d", "Back %d"), i % 3 + 1), who < CHAR_COUNT ? fmt.tprintf(say("%s  nível %d", "%s  level %d"), MEMBER_NAMES[who], cpu.lhu(char_record(who) + 10)) : "-"
	case .Member_Go:
		return say("Usar este grupo", "Use this party"), ""
	case .Member_Back:
		return say("Voltar ao grupo de antes", "Back to the party before"), ""
	case .Cast:
		buf: [64]u8
		skill := CASTS[dbg.spell]
		return say("O próximo Atacar vira", "The next Attack becomes"), skill == 0 ? say("Atacar", "Attack") : fmt.tprintf("%d %s", skill, skill_name(skill, buf[:]))
	case .Option:
		o := option_find(VISUAL[i][0])
		text := option_text(o^)
		if v, is := o.value.(^Time_Of_Day); is {
			return say(VISUAL[i][1], VISUAL[i][2]), say(TIME_OF_DAY_PT[v^], TIME_OF_DAY_TEXT[v^])
		}
		if v, is := o.value.(^render.Hd_Skin); is {
			return say(VISUAL[i][1], VISUAL[i][2]), say(HUD_PT[v^], HUD_TEXT[v^])
		}
		if v, is := o.value.(^render.Sprite_Style); is {
			return say(VISUAL[i][1], VISUAL[i][2]), say(SPRITE_STYLE_PT[v^], SPRITE_STYLE_TEXT[v^])
		}
		if v, is := o.value.(^Weather); is {
			return say(VISUAL[i][1], VISUAL[i][2]), say(WEATHER_PT[v^], WEATHER_TEXT[v^])
		}
		if text == "Off" && o.percent {
			return say(VISUAL[i][1], VISUAL[i][2]), say("Não", "No")
		}
		return say(VISUAL[i][1], VISUAL[i][2]), text == "On" ? say("Sim", "Yes") : text == "Off" ? say("Não", "No") : text
	case .Fast:
		return say("Avanço rápido (F8)", "Fast forward (F8)"), yes(fast.on)
	case .Fast_Times:
		return say("Velocidade do avanço", "Fast forward speed"), fmt.tprintf("x%.0f", config.fast_forward)
	case .Status:
		return say("Mostrar placa e FPS (F7)", "Show card and FPS (F7)"), yes(fast.status)
	case .Safe:
		return say("Grupo não leva dano", "Party takes no damage"), yes(dbg.safe)
	case .Strong:
		return say("Grupo muito forte", "Party very strong"), yes(dbg.strong)
	case .Heal:
		return say("Curar o grupo", "Heal the party"), ""
	case .Zenny:
		return say("Ganhar 10000 zenny", "Get 10000 zenny"), fmt.tprintf("%d", cpu.lw(ZENNY))
	case .Encounters:
		return say("Batalhas aleatórias", "Random battles"), config.encounter_rate == 0 ? say("Não", "No") : fmt.tprintf("x%.2f", config.encounter_rate)
	case .Language:
		return say("Idioma (Language)", "Language (Idioma)"), say("Português", "English") if config.text_language != .Auto else "Auto"
	case .Autosave:
		return say("Autosave nesta sessão", "Autosave this session"), yes(config.autosave && !dbg.used)
	}
	return
}

// Left or Right on a row: change its value.
@(private = "file")
row_step :: proc(r: Row, i, dir: int) {
	wrap :: proc(v, lo, hi: int) -> int {
		return v < lo ? hi : v > hi ? lo : v
	}
	#partial switch r {
	case .Kind:
		dbg.kind = wrap(dbg.kind + dir, 0, len(AREAS) - 1)
		dbg.num = min(dbg.num, AREAS[dbg.kind].last)
		dbg.section = 0
	case .Map:
		dbg.num = wrap(dbg.num + dir, 0, AREAS[dbg.kind].last)
		dbg.section = 0
	case .Section:
		dbg.section = clamp(dbg.section + dir, 0, 15)
	case .Area:
		dbg.area = wrap(dbg.area + dir, 0, AREAS_LAST)
	case .Boss:
		dbg.boss = wrap(dbg.boss + dir, 1, BOSSES)
	case .Member:
		// The next one who is not in it yet.
		for _ in 0 ..= CHAR_COUNT {
			who := wrap(dbg.group[i] < CHAR_COUNT ? int(dbg.group[i]) : CHAR_COUNT, 0, CHAR_COUNT)
			who = wrap(who + dir, 0, CHAR_COUNT)
			dbg.group[i] = who == CHAR_COUNT ? EMPTY_SLOT : u32(who)
			free := true
			for other, k in dbg.group {
				free &&= k == i || other != dbg.group[i] || other == EMPTY_SLOT
			}
			if free {
				break
			}
		}
	case .Cast:
		dbg.spell = wrap(dbg.spell + dir, 0, len(CASTS) - 1)
	case .Option:
		option_step(option_find(VISUAL[i][0])^, dir)
	case .Language:
		option_step(option_find("language")^, dir)
		language_reset()
	case .Fast:
		fast_toggle()
	case .Fast_Times:
		config.fast_forward = f64(wrap(int(config.fast_forward) + dir, 2, MAX_FAST_FORWARD))
	case .Status:
		fast.status = !fast.status
	case .Safe:
		dbg.safe = !dbg.safe
		dbg.used = true
	case .Strong:
		dbg.strong = !dbg.strong
		dbg.used = true
	case .Encounters:
		config.encounter_rate = config.encounter_rate == 0 ? 1 : 0
	}
}

@(private = "file")
here :: proc() -> Jump {
	pos := leader_obj() + OBJ_POS
	return {cpu.lhu(MAP_ID), cpu.lbu(MAP_SECTION), (i32(cpu.lw(pos)) + 0x8000) >> 16, (i32(cpu.lw(pos + 8)) + 0x8000) >> 16, 0}
}

// Stages of a single scene: with no scene running, their scripts read past
// their own data and the game stops, on the console's code as well.
@(private = "file")
SCENE_ONLY := []u32{0x048c, 0x0817, 0x084e}

@(private = "file")
jump_to :: proc(j: Jump, phase: Phase) {
	if !has_control() {
		dbg.message = say("Só dá para ir andando pelo campo", "Only while walking on the field")
		return
	}
	if slice.contains(SCENE_ONLY, j.map_id) {
		dbg.message = say("Esse lugar só abre pela história", "Only the story opens this place")
		return
	}
	if !dbg.home_set {
		dbg.home, dbg.home_set = here(), true
		copy(dbg.story[:], cpu.mem_slice(STORY_FROM, STORY_TO - STORY_FROM))
		host.osd_toast(say("Debug: nao salve por cima do seu jogo nesta sessao", "Debug: do not save over your game this session"))
	}
	if j == dbg.home {
		copy(cpu.mem_slice(STORY_FROM, STORY_TO - STORY_FROM), dbg.story[:])
	} else {
		for s in STORY_STEPS {
			if s.map_id == j.map_id {
				cpu.sb(s.at, cpu.lbu(s.at) | s.bits)
			}
		}
	}
	dbg.used = true
	dbg.jump, dbg.phase, dbg.wait = j, phase, 0
	dbg.open = false
	fmt.eprintfln("debug: jump to %04x.%d cell %d,%d", j.map_id, j.section, j.x, j.z)
	leader_free()
	script_request(j.map_id, j.section, j.x * 256, j.z * 256, j.facing)
}

@(private = "file")
leader_free :: proc() {
	cpu.sh(FIELD_FLAGS, cpu.lhu(FIELD_FLAGS) &~ SCENE_HOLDS)
}

// Go to map m, wherever one can stand there.
@(private)
debug_jump :: proc(m, section: u32) {
	jump_to({map_id = m, section = section, x = 1, z = 1}, .Asked)
}

@(private)
debug_jumping :: proc() -> bool {
	return dbg.phase != .None
}

// Start a battle: the map's own (area -1, boss 0), area's, or boss's.
@(private)
debug_battle :: proc(area, boss: int) {
	if !has_control() {
		dbg.message = say("Só dá para lutar andando pelo campo", "Fights start only while walking on the field")
		return
	}
	dbg.used = true
	dbg.fight, dbg.fight_t = true, 0
	dbg.swap_area, dbg.swap_boss = area, boss
	dbg.fight_here = area < 0 && boss == 0
	dbg.open = false
}

@(private = "file")
row_do :: proc(r: Row, i: int) {
	#partial switch r {
	case .Go:
		debug_jump(map_chosen(), u32(dbg.section))
	case .Next_Town:
		m := cpu.lhu(MAP_ID)
		dbg.kind, dbg.section = 0, 0
		dbg.num = m & 0x1000 != 0 ? int(m & 0xff) + 1 : 0
		for slice.contains(TOWNS_HELD[:], dbg.num) {
			dbg.num += 1
		}
		if dbg.num > AREAS[0].last {
			dbg.num = 0
		}
		debug_jump(map_chosen(), 0)
	case .Back:
		if dbg.home_set {
			jump_to(dbg.home, .Placed)
		}
	case .Free:
		dbg.used = true
		leader_free()
		dbg.open = false
	case .Fight_Here:
		debug_battle(-1, 0)
	case .Area:
		debug_battle(dbg.area, 0)
	case .Boss:
		debug_battle(-1, dbg.boss)
	case .Member_Go:
		// No gaps between them.
		list: [2][PARTY_SLOT_COUNT]u32
		n := 0
		for &l in list {
			l = EMPTY_SLOT
		}
		for who in dbg.group {
			if who < CHAR_COUNT {
				list[0][n], list[1][n] = who, who
				n += 1
			}
		}
		if n == 0 {
			dbg.message = say("Escolha alguém primeiro", "Choose someone first")
			return
		}
		if n > 1 && slice.contains(dbg.group[:], CHAR_FOU_LU) {
			// The disc has his battle art for him alone (PLAYER/PL6FF.EMI):
			// a battle with another beside him never starts.
			dbg.message = say("Fou-Lu só anda sozinho", "Fou-Lu only walks alone")
			return
		}
		// The field's art comes in threes, always Ryu's with two more
		// (PLAYER/PL012.EMI and on): of three or more he is one, and walks
		// among the first three whatever his place in battle.
		if n > 2 {
			at, there := slice.linear_search(list[0][:n], 0)
			if !there {
				dbg.message = say("De três em diante, o Ryu vai junto", "Three or more need Ryu among them")
				return
			}
			if at > 2 {
				list[0][at], list[0][2] = list[0][2], 0
			}
		}
		group_write(list)
	case .Member_Back:
		if dbg.group_set {
			dbg.group = dbg.group_was[1][0] < CHAR_COUNT ? dbg.group_was[1] : dbg.group_was[0]
			group_write(dbg.group_was)
		}
	case .Heal:
		party_heal()
		dbg.used = true
	case .Zenny:
		cpu.sw(ZENNY, min(cpu.lw(ZENNY) + ZENNY_ADD, ZENNY_MAX))
		dbg.used = true
	case:
		row_step(r, i, 1)
	}
}

@(private = "file")
party_heal :: proc() {
	for i in u32(0) ..< PARTY_SLOT_COUNT {
		if index := cpu.lbu(PARTY_SLOTS + i); index < CHAR_COUNT {
			rec := char_record(index)
			cpu.sh(rec + CHAR_HP, cpu.lhu(rec + RECORD_HP_MAX))
		}
	}
}

// Once per vblank.
@(private)
debug_vblank :: proc() {
	if io.preload_child {
		return
	}
	if dbg.fight_key {
		dbg.fight_key = false
		if has_control() {
			debug_battle(-1, 0)
			host.osd_toast(say("Debug: comecando uma batalha", "Debug: starting a battle"))
		} else if cpu.lhu(GAME_MODE) != MODE_BATTLE {
			host.osd_toast(say("F6: so quando voce controla o personagem no campo", "F6: only while you control the character on the field"))
		}
	}
	if dbg.toggle {
		dbg.toggle = false
		if dbg.open {
			dbg.open = false
		} else if has_control() || cpu.lhu(GAME_MODE) == MODE_BATTLE {
			dbg.open = true
			dbg.message = ""
			// As they stand in battle.
			now := group_read()
			dbg.group = now[1][0] < CHAR_COUNT ? now[1] : now[0]
			if !dbg.home_set {
				m := cpu.lhu(MAP_ID)
				for a, i in AREAS {
					if m & a.bits != 0 {
						dbg.kind, dbg.num = i, min(int(m & 0xff), a.last)
					}
				}
			}
		} else {
			host.osd_toast(say("Debug: abra no campo ou na batalha", "Debug: open it on the field or in battle"))
		}
	}
	for sc in dbg.keys {
		if dbg.open {
			menu_key(sc)
		}
	}
	clear(&dbg.keys)
	cheat_party(dbg.safe, dbg.strong)
	jump_tick()
	fight_tick()
	cast_tick()
}

@(private = "file")
menu_key :: proc(sc: sdl.Scancode) {
	rows := rows_of(dbg.page)
	#partial switch sc {
	case .UP:
		dbg.row = row_next(rows, -1)
	case .DOWN:
		dbg.row = row_next(rows, 1)
	case .PAGEUP, .PAGEDOWN:
		n := len(Page)
		dbg.page = Page((int(dbg.page) + (sc == .PAGEUP ? n - 1 : 1)) % n)
		dbg.row = 0
	case .LEFT:
		row_step(rows[dbg.row], dbg.row, -1)
	case .RIGHT:
		row_step(rows[dbg.row], dbg.row, 1)
	case .RETURN, .SPACE:
		dbg.message = ""
		row_do(rows[dbg.row], dbg.row)
	case .ESCAPE:
		dbg.open = false
	}
}

// The row after dbg.row that is not just text.
@(private = "file")
row_next :: proc(rows: []Row, dir: int) -> int {
	i := dbg.row
	for {
		i = (i + dir + len(rows)) % len(rows)
		if rows[i] != .Area_Names && rows[i] != .Boss_Names {
			return i
		}
	}
}

// The enemies of a battle file, by name.
@(private = "file")
enemies_of :: proc(file: u32) -> string {
	RECORDS :: 0x801f5800
	FIRST, SIZE, COUNT, NAME :: 0xa0, 0x108, 8, 8
	if dbg.names_of != file {
		dbg.names_of, dbg.names_n = file, 0
		data: [FIRST + COUNT * SIZE]u8
		if !emi_read_at(file, RECORDS, data[:]) {
			return "?"
		}
		seen: [COUNT]string
		for i in 0 ..< COUNT {
			name := data[FIRST + i * SIZE:][:NAME]
			n := 0
			for n < NAME && name[n] != 0 {
				n += 1
			}
			seen[i] = string(name[:n])
			sep := dbg.names_n > 0 ? 2 : 0
			if n == 0 || seen[i] == "Dummy" || slice.contains(seen[:i], seen[i]) || dbg.names_n + sep + n > len(dbg.names) || dbg.names_n > 34 {
				continue
			}
			if sep > 0 {
				copy(dbg.names[dbg.names_n:], ", ")
			}
			copy(dbg.names[dbg.names_n + sep:], name[:n])
			dbg.names_n += sep + n
		}
	}
	return string(dbg.names[:dbg.names_n])
}

// Whether the party can stand on cell x, z and walk off it.
@(private = "file")
stands :: proc(g: Grid, x, z: i32) -> bool {
	free :: proc(g: Grid, x, z: i32) -> bool {
		return x > 0 && z > 0 && x < g.w - 1 && z < g.h - 1 && attr_at(g, x, z) == 0
	}
	if !free(g, x, z) {
		return false
	}
	n := 0
	for d in ([4][2]i32{{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) {
		n += free(g, x + d.x, z + d.y) ? 1 : 0
	}
	return n >= 3
}

// The cell to stand on by the person nearest the middle of the map's ground (the
// grid also calls roofs and treetops ground, but nobody lives there), or
// nearest that middle on a map with nobody.
@(private = "file")
standing_cell :: proc() -> (at: [2]i32, ok: bool) {
	g := grid_of(0) or_return
	sum: [2]i32
	n: i32
	for z in 0 ..< g.h {
		for x in 0 ..< g.w {
			if stands(g, x, z) {
				sum += {x, z}
				n += 1
			}
		}
	}
	if n == 0 {
		return
	}
	mid := sum / n
	far :: proc(a, b: [2]i32) -> i32 {
		return (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)
	}
	near, least := mid, i32(0)
	best := max(i32)
	// The piece of ground most people are on: not the sea by the quay.
	pieces_find()
	most, piece := 0, u16(0)
	for i in u32(0) ..< NPC_COUNT {
		if !npc_here(i) {
			continue
		}
		mine := piece_of(npc_tile(i).x, npc_tile(i).y)
		votes := 0
		for k in u32(0) ..< NPC_COUNT {
			votes += mine != 0 && npc_here(k) && piece_of(npc_tile(k).x, npc_tile(k).y) == mine ? 1 : 0
		}
		if votes > most {
			most, piece = votes, mine
		}
	}
	for i in u32(0) ..< NPC_COUNT {
		if !npc_here(i) {
			continue
		}
		tile := npc_tile(i)
		if d := far(tile, mid); d < best && attr_open_near(g, tile) {
			// Two cells off at least, not to talk to them on arriving.
			best, near, least = d, tile, 5
		}
	}
	best = max(i32)
	for z in 0 ..< g.h {
		for x in 0 ..< g.w {
			d := far({x, z}, near)
			if d < best && d >= least && stands(g, x, z) && (piece == 0 || piece_of(x, z) == piece) {
				best, at = d, {x, z}
			}
		}
	}
	return at, true
}

// Whether one can stand somewhere within three cells of `at`.
@(private = "file")
attr_open_near :: proc(g: Grid, at: [2]i32) -> bool {
	for z in at.y - 3 ..= at.y + 3 {
		for x in at.x - 3 ..= at.x + 3 {
			if stands(g, x, z) {
				return true
			}
		}
	}
	return false
}

@(private = "file")
jump_tick :: proc() {
	if dbg.phase == .None {
		return
	}
	dbg.wait += 1
	if dbg.wait > JUMP_WAIT {
		host.osd_toast(say("Debug: esse mapa nao devolveu o controle (cena?)", "Debug: this map gave no control back (a scene?)"))
		dbg.phase = .None
		return
	}
	if dbg.wait < 30 || cpu.lhu(MAP_ID) != dbg.jump.map_id {
		return
	}
	if dbg.phase == .Asked {
		// The grid is there once the field runs, with control or not: a
		// leader off the grid may never get it.
		if cpu.lw(SLOT_ENGINE) != FLD_MAIN_ID || cpu.lhu(GAME_MODE) != 2 || dbg.wait < 90 {
			return
		}
		at, ok := standing_cell()
		if !ok {
			host.osd_toast(say("Debug: nao achei chao livre nesse mapa", "Debug: no open ground found on this map"))
			dbg.phase = .None
			return
		}
		dbg.jump.x, dbg.jump.z = at.x, at.y
		dbg.phase, dbg.wait = .Placed, 0
		fmt.eprintfln("debug: placed on %04x.%d cell %d,%d", dbg.jump.map_id, dbg.jump.section, at.x, at.y)
		script_request(dbg.jump.map_id, dbg.jump.section, at.x * 256, at.y * 256, 0)
		return
	}
	if has_control() {
		dbg.phase = .None
		fmt.eprintfln("debug: arrived on %04x.%d", cpu.lhu(MAP_ID), cpu.lbu(MAP_SECTION))
	}
}

@(private = "file")
fight_tick :: proc() {
	if !dbg.fight {
		return
	}
	dbg.fight_t += 1
	host.auto_stick = {}
	if cpu.lhu(GAME_MODE) == MODE_BATTLE {
		dbg.fight = false
		return
	}
	if dbg.fight_t > FIGHT_WAIT {
		host.osd_toast(say("Debug: a batalha nao comecou neste lugar", "Debug: the battle did not start here"))
		dbg.fight = false
		dbg.swap_area, dbg.swap_boss = -1, 0
		return
	}
	if has_control() {
		if cpu.lbu(GAME_REQUEST) == 0 {
			// Standing still too: the leader may have nowhere to step.
			cpu.sh(FIELD_EVENTS, cpu.lhu(FIELD_EVENTS) | 0x200)
		}
		steer(f64((dbg.fight_t / PACE) % 4 * 90))
	}
}

// Text in the letters of the game's font: the Brazilian translation keeps
// its accents where the English one has marks.
@(private)
pt :: proc(text: string, allocator := context.temp_allocator) -> string {
	out := make([dynamic]u8, 0, len(text), allocator)
	for at := 0; at < len(text); {
		r, size := utf8.decode_rune(text[at:])
		at += size
		if r == utf8.RUNE_ERROR { // a text code
			append(&out, text[at - 1])
			continue
		}
		switch r {
		case 'ã':
			append(&out, 0x5b)
		case 'â':
			append(&out, 0x5c)
		case 'á':
			append(&out, 0x5d)
		case 'à':
			append(&out, 0x5e)
		case 'ê':
			append(&out, 0x5f)
		case 'é':
			append(&out, 0x60)
		case 'ç':
			append(&out, 0x7b)
		case 'ó':
			append(&out, 0x7c)
		case 'í':
			append(&out, 0x7d)
		case 'ú':
			append(&out, 0x7e)
		case 'ô':
			append(&out, 0x3c)
		case 'õ':
			append(&out, 0x3e)
		case 'Á', 'À', 'Â', 'Ã':
			append(&out, 'A')
		case 'É', 'Ê':
			append(&out, 'E')
		case 'Í':
			append(&out, 'I')
		case 'Ó', 'Ô', 'Õ':
			append(&out, 'O')
		case 'Ú':
			append(&out, 'U')
		case 'Ç':
			append(&out, 'C')
		case:
			append(&out, u8(r))
		}
	}
	return string(out[:])
}

@(private)
debug_draws :: proc() -> bool {
	return dbg.open
}

@(private)
debug_draw :: proc() {
	x, y, w := PANEL.x, PANEL.y, PANEL.z
	menu_window(x, y, w, PANEL.w)
	x += 12
	y += 10
	right := PANEL.x + w - 12
	names := [Page]string{.Batalha = say("Batalha", "Battle"), .Grupo = say("Grupo", "Party"), .Lugares = say("Lugares", "Places"), .Visual = "Visual", .Jogo = say("Jogo", "Game")}
	at := x
	for name, p in names {
		at = menu_text(at, y, pt(name), p == dbg.page ? MENU_RED : MENU_GREY) + 12
	}
	y += MENU_LINE_H + 4
	foot := PANEL.y + PANEL.w - 2 * MENU_LINE_H - 10
	// As many rows as there is room for over the hints, the chosen one
	// among them.
	rows := rows_of(dbg.page)
	room := (foot - MENU_LINE_H - 4 - y) / MENU_LINE_H
	first := clamp(dbg.row - room / 2, 0, max(len(rows) - room, 0))
	if len(rows) > room {
		menu_text_right(right, PANEL.y + 10, fmt.tprintf("%d/%d", dbg.row + 1, len(rows)), MENU_GREY)
	}
	for r, i in rows {
		if i < first || i >= first + room {
			continue
		}
		label, value := row_text(r, i)
		if r == .Area_Names || r == .Boss_Names {
			value = menu_text_fit(value, int(right - x))
		}
		on := i == dbg.row
		menu_text(x, y, pt(label), on ? MENU_RED : MENU_WHITE)
		menu_text_right(right, y, pt(value), on ? MENU_RED : r == .Area_Names || r == .Boss_Names ? MENU_GREY : MENU_WHITE)
		y += MENU_LINE_H
	}
	h := here()
	menu_text(x, foot, dbg.message != "" ? pt(dbg.message) : fmt.tprintf(say("Mapa %04X.%d  casa %d,%d", "Map %04X.%d  cell %d,%d"), h.map_id, h.section, h.x, h.z), MENU_WHITE)
	menu_text(x, foot - MENU_LINE_H, pt(dbg.page == .Batalha ? say("Esq/Dir troca o número, Enter começa", "Left/Right changes, Enter starts") : say("Esq/Dir troca o valor, Enter usa", "Left/Right changes, Enter uses it")), MENU_GREY)
	menu_text(x, foot + MENU_LINE_H, pt(say("PgUp/PgDn troca de página   F10 sai", "PgUp/PgDn changes page   F10 leaves")), MENU_GREY)
}

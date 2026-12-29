// What kind of place each field map is, for the air it has (ambience.odin),
// told from the art of its files: WORLD/AREAM, S, D and E, by number.
package qol

import cpu "ps:psx/cpu"

@(private)
Env :: enum u8 {
	None, // nothing in the air: the world map, a sky
	Room,
	Dirt, // bare ground and stone under the sky
	Green_Town,
	Sand_Town,
	Woods,
	Autumn,
	Night_Woods,
	Meadow,
	Sand,
	Water, // a shore, a falls
	Cave,
	Fire,
	Tomb,
	Spirit,
	Snow,
	Swamp,
}

@(private)
Weather :: enum u8 {
	Map,
	Clear,
	Rain,
	Snow,
	Changing,
}
@(private)
WEATHER_KEYS := [Weather]string{.Map = "map", .Clear = "clear", .Rain = "rain", .Snow = "snow", .Changing = "changing"}
@(private)
WEATHER_TEXT := [Weather]string{.Map = "Map's", .Clear = "Clear", .Rain = "Rain", .Snow = "Snow", .Changing = "Changing"}
@(private)
WEATHER_PT := [Weather]string{.Map = "Do mapa", .Clear = "Limpo", .Rain = "Chuva", .Snow = "Neve", .Changing = "Muda sozinho"}

// Whether weather reaches a place, and whether it rains there by itself.
@(private)
Env_Sky :: enum u8 {
	None,
	Open,
	Dry,
}
@(private)
ENV_SKY := [Env]Env_Sky {
	.None        = .None,
	.Room        = .None,
	.Cave        = .None,
	.Tomb        = .None,
	.Spirit      = .None,
	.Dirt        = .Open,
	.Green_Town  = .Open,
	.Woods       = .Open,
	.Autumn      = .Open,
	.Night_Woods = .Open,
	.Meadow      = .Open,
	.Water       = .Open,
	.Swamp       = .Open,
	.Sand        = .Dry,
	.Sand_Town   = .Dry,
	.Fire        = .Dry,
	.Snow        = .Dry,
}

@(private)
Env_Air :: struct {
	kind:  Kind,
	share: f32,
}
@(private)
Env_Look :: struct {
	air:       [4]Env_Air,
	haze_col:  [3]f32,
	haze:      f32,
	haze_wind: [2]f32,
	haze_size: f32,
	haze_long: f32,
}
@(private)
ENVS := [Env]Env_Look {
	.None = {},
	.Room = {air = {0 = {.Mote, 1}}},
	.Dirt = {air = {0 = {.Dust, 0.9}, 1 = {.Autumn, 0.10}}},
	.Green_Town = {air = {0 = {.Pollen, 0.45}, 1 = {.Leaf, 0.45}, 2 = {.Petal, 0.35}, 3 = {.Butterfly, 0.6}}},
	.Sand_Town = {air = {0 = {.Dust, 0.8}, 1 = {.Sand, 0.30}}, haze_col = {0.62, 0.50, 0.32}, haze = 0.16, haze_wind = {150, 50}, haze_size = 260, haze_long = 4},
	.Woods = {air = {0 = {.Leaf, 1}, 1 = {.Pollen, 0.45}, 2 = {.Butterfly, 0.35}}},
	.Autumn = {air = {0 = {.Autumn, 1}, 1 = {.Pollen, 0.25}}},
	.Night_Woods = {air = {0 = {.Firefly, 1}, 1 = {.Leaf, 0.35}}, haze_col = {0.20, 0.30, 0.34}, haze = 0.34, haze_wind = {16, 7}, haze_size = 330, haze_long = 2.4},
	.Meadow = {air = {0 = {.Pollen, 0.8}, 1 = {.Petal, 0.8}, 2 = {.Butterfly, 1}}},
	.Sand = {air = {0 = {.Sand, 0.6}, 1 = {.Dust, 0.5}}, haze_col = {0.66, 0.52, 0.32}, haze = 0.34, haze_wind = {300, 100}, haze_size = 240, haze_long = 5},
	.Water = {air = {0 = {.Spray, 1}, 1 = {.Pollen, 0.15}}, haze_col = {0.52, 0.62, 0.66}, haze = 0.16, haze_wind = {40, 16}, haze_size = 380, haze_long = 2},
	.Cave = {air = {0 = {.Mote, 0.5}, 1 = {.Drip, 1}}, haze_col = {0.10, 0.12, 0.15}, haze = 0.22, haze_wind = {10, 5}, haze_size = 360, haze_long = 2},
	.Fire = {air = {0 = {.Ember, 1}, 1 = {.Ash, 1}}, haze_col = {0.34, 0.13, 0.06}, haze = 0.30, haze_wind = {34, 14}, haze_size = 300, haze_long = 1.6},
	.Tomb = {air = {0 = {.Glim, 1}, 1 = {.Mote, 0.35}}, haze_col = {0.08, 0.22, 0.21}, haze = 0.28, haze_wind = {12, 6}, haze_size = 340, haze_long = 2},
	.Spirit = {air = {0 = {.Square, 1}, 1 = {.Glim, 0.35}}},
	.Snow = {air = {0 = {.Snow, 0.8}}, haze_col = {0.74, 0.79, 0.86}, haze = 0.24, haze_wind = {120, 44}, haze_size = 280, haze_long = 3},
	.Swamp = {air = {0 = {.Firefly, 0.5}, 1 = {.Pollen, 0.35}, 2 = {.Leaf, 0.3}}, haze_col = {0.30, 0.38, 0.30}, haze = 0.36, haze_wind = {14, 6}, haze_size = 340, haze_long = 2.6},
}

@(private = "file")
TOWNS := [?]Env {
	// 000
	.Sand_Town, .Green_Town, .Sand_Town, .Dirt, .Dirt, .Woods, .Green_Town, .Dirt, .Dirt, .Green_Town,
	// 010
	.Green_Town, .Dirt, .Dirt, .Dirt, .Woods, .Dirt, .Dirt, .Water, .Dirt, .Meadow,
	// 020
	.Green_Town, .Water, .Dirt, .Green_Town, .Meadow, .Room, .Night_Woods, .Water, .Dirt, .Woods,
	// 030
	.Green_Town, .Green_Town, .Dirt, .Dirt, .Dirt, .Dirt, .Dirt, .Green_Town, .Snow, .Water,
	// 040
	.Night_Woods, .Sand_Town, .Sand_Town, .Meadow, .Dirt, .Dirt, .Night_Woods, .Sand_Town, .Autumn, .Water,
	// 050
	.Dirt, .Dirt, .Green_Town, .Water, .Autumn, .Water,
}
@(private = "file")
ROOMS := [?]Env {
	// 000
	.Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room,
	// 010
	.Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room,
	// 020
	.Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room,
	// 030
	.Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room,
	// 040
	.Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room,
	// 050
	.Room, .Room, .Room, .Room, .Room, .Room, .Water, .Woods, .Woods, .Woods,
	// 060
	.Woods,
}
@(private = "file")
PATHS := [?]Env {
	// 000
	.Dirt, .Water, .Cave, .Dirt, .Sand, .Room, .Woods, .Cave, .Cave, .Cave,
	// 010
	.Woods, .Dirt, .Dirt, .Sand, .Tomb, .Room, .Room, .Cave, .Autumn, .Woods,
	// 020
	.Sand_Town, .Woods, .Cave, .Meadow, .Woods, .Meadow, .Night_Woods, .Fire, .Sand, .Sand,
	// 030
	.Woods, .Autumn, .Dirt, .Sand, .Fire, .Fire, .Fire, .Tomb, .Tomb, .Spirit,
	// 040
	.Spirit, .Tomb, .Dirt, .Tomb, .Meadow, .Swamp, .Swamp, .Room, .Room, .Swamp,
	// 050
	.Dirt, .Room, .Woods, .Dirt, .Dirt, .Cave, .Room, .Night_Woods, .Fire, .Night_Woods,
	// 060
	.Autumn, .Woods, .Woods, .Woods, .Meadow, .Swamp, .Snow, .Cave, .Woods, .Room,
	// 070
	.Room, .Room, .Water, .Water, .Dirt, .Dirt, .Dirt, .Dirt, .Woods, .Woods,
	// 080
	.Woods, .Woods, .Room, .Room, .Cave, .Snow, .Water, .Cave, .Snow, .Water,
	// 090
	.Cave, .Cave, .Cave, .Woods, .Night_Woods, .Room, .Room, .Room, .Room, .Room,
	// 100
	.Room, .Woods, .Autumn, .Sand, .Cave, .Sand, .Swamp, .Sand, .Woods, .Cave,
	// 110
	.Sand, .Woods, .Cave, .Room, .Sand, .Meadow, .Meadow, .Tomb, .Sand, .Room,
	// 120
	.Room, .Snow, .Meadow, .Cave, .Cave, .Woods, .Cave, .Cave, .Room, .Room,
	// 130
	.Room, .Woods, .Water, .Water, .Snow, .Room, .Dirt, .Woods, .Room, .Room,
	// 140
	.Snow, .Room, .Room, .Dirt, .Sand, .Water, .Water, .Meadow, .Woods, .Water,
	// 150
	.Cave, .Sand, .Autumn, .Room, .Room, .Water, .Dirt, .Room, .Room, .Room,
	// 160
	.Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room, .Room,
	// 170
	.Tomb, .Tomb, .Room, .Room, .Room, .Room,
}
@(private = "file")
EVENTS := [?]Env {
	// 000
	.Water, .Water, .Room, .Water, .Water, .None, .Night_Woods, .Woods, .Woods, .Woods,
	// 010
	.Woods, .Sand, .Sand, .Night_Woods, .Night_Woods, .Sand_Town, .Sand_Town, .Sand_Town, .Sand_Town, .Woods,
	// 020
	.Sand, .Woods, .Woods, .Sand_Town, .Green_Town, .Green_Town, .Green_Town, .Green_Town, .Green_Town, .Dirt,
	// 030
	.Sand_Town, .Dirt, .Dirt, .Water, .Sand_Town, .Meadow, .Sand, .Green_Town, .Woods, .Dirt,
	// 040
	.Dirt, .Water, .Woods, .Sand, .Woods, .None, .Sand_Town, .Sand, .Meadow, .Water,
	// 050
	.Sand_Town, .Sand, .Sand, .Sand, .Woods, .Woods, .Autumn, .Autumn, .Woods, .Woods,
	// 060
	.Woods, .Sand, .Woods, .Woods, .Woods, .Sand, .Sand, .Woods, .Room, .Room,
	// 070
	.Swamp, .Woods, .Sand, .Woods, .Water, .Water, .Water, .Autumn, .Sand, .Green_Town,
	// 080
	.Woods,
}

// The kind of place the map loaded is; one not known by what it looks like.
@(private)
env_now :: proc(room: bool, green, open: f32) -> Env {
	id := u32(cpu.lhu(MAP_ID))
	if cave_part() {
		return .Cave
	}
	table: []Env
	switch id & 0x1e00 {
	case 0x1000:
		table = TOWNS[:]
	case 0x0200:
		table = ROOMS[:]
	case 0x0400:
		table = PATHS[:]
	case 0x0800:
		table = EVENTS[:]
	}
	if n := int(id & 0x1ff); n < len(table) {
		return table[n]
	}
	return room || open < 0.5 ? .Room : green > 0.5 ? .Woods : .Dirt
}

// A part of an outdoor map that is under ground: the cave on the canyon's
// road, where the party sleeps, is the canyon's own sections 3 and 4.
@(private)
cave_part :: proc() -> bool {
	return cpu.lhu(MAP_ID) == 0x0414 && cpu.lbu(MAP_SECTION) >= 3
}

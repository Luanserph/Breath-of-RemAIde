// Where a picture's time goes, for the host's record of the run
// (host/record_log.odin).
package psx_render

import vk "vendor:vulkan"
import "core:time"

import core "ps:core"

Spent :: enum u8 {
	Placa, // waiting for the graphics card
	Copia, // carrying the picture's rows between the card's memory and ours
	Tela, // handing the picture to the window
	Bonecos, // redrawing sprites (sprite_hd.odin)
	Paginas, // knowing the maps' textures (tex_hd.odin)
}

Doing :: enum u8 {
	Jogo,
	Placa,
	Textura,
	Tela,
}

@(private = "file")
spent: [Spent]time.Duration
@(private = "file")
sent: int
// The boxes drawn, in pictures' worth.
@(private = "file")
laid: f64
// What the main thread is at, for the watcher.
doing: Doing

spent_add :: proc(k: Spent, since: time.Tick) {
	spent[k] += time.tick_since(since)
}

// The time spent since last asked, and the times the card was sent work.
spent_take :: proc() -> (d: [Spent]time.Duration, n: int, layers: f64) {
	d, n, layers = spent, sent, laid
	spent, sent, laid = {}, 0, 0
	return
}

@(private)
laid_add :: proc(pixels: i64, k: u32) {
	laid += f64(pixels) / f64(max(wide.w * wide.h, 320 * 240) << (2 * k))
}

// Wait for what was last sent with the fence.
@(private)
vk_wait :: proc(fence: vk.Fence, what := Doing.Placa) {
	t0 := time.tick_now()
	doing = what
	fence := fence
	core.vk_check(vk.WaitForFences(core.vkc.device, 1, &fence, true, max(u64)), "vkWaitForFences")
	doing = .Jogo
	sent += 1
	spent_add(.Placa, t0)
}

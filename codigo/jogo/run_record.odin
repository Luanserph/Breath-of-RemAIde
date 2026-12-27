// The record of the run (host/record_log.odin): registro.txt beside the game.
// Left out for scripted runs, unless BOF4_REGISTRO asks for it.
package qol

import "core:fmt"
import "core:os"
import "core:strings"

import cpu "ps:psx/cpu"
import host "ps:psx/host"

@(private)
run_record_init :: proc() {
	if os.get_env("BOF4_AUTO", context.temp_allocator) != "" && os.get_env("BOF4_REGISTRO", context.temp_allocator) == "" {
		return
	}
	version, _ := os.read_entire_file("../.remake-versao", context.temp_allocator)
	host.where_hook = run_where
	w := config.window
	host.record_log_open("registro.txt", "registro-antes.txt", fmt.tprintf("Breath of Embers %s  detalhe %v  60 fps %v  tela larga %v  cheia %v", strings.trim_space(string(version)), w.detail, config.window_smooth_motion, w.widescreen, w.fullscreen))
}

@(private = "file")
run_where :: proc() -> string {
	return fmt.tprintf("mapa %04X.%d modo %d cena %x", cpu.lhu(MAP_ID), cpu.lhu(MAP_SECTION), cpu.lhu(GAME_MODE), cinematics.playing)
}

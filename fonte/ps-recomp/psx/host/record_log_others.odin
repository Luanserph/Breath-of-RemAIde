#+build !windows
package psx_host

import "core:os"

@(private)
log_catch :: proc(f: ^os.File) {}

@(private)
log_sample :: proc() -> uintptr {
	return 0
}

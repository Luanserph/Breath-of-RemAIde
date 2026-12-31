package psx_host

import "base:runtime"
import "core:fmt"
import "core:os"
import win "core:sys/windows"

@(private = "file")
fallen: ^os.File
@(private = "file")
run: struct {
	main:      win.HANDLE,
	base, end: uintptr,
}

// Write down where the program fell (the address within the program, which
// the build's map gives a name), and what it was doing. Called on the main
// thread, which log_sample looks at from then on.
@(private)
log_catch :: proc(f: ^os.File) {
	fallen = f
	run.base = uintptr(win.GetModuleHandleW(nil))
	// SizeOfImage, in the optional header the DOS header leads to.
	pe := run.base + uintptr((^u32)(run.base + 0x3c)^)
	run.end = run.base + uintptr((^u32)(pe + 24 + 56)^)
	run.main = win.OpenThread(win.THREAD_ALL_ACCESS, false, win.GetCurrentThreadId())
	win.SetUnhandledExceptionFilter(log_fall)
}

@(private = "file")
folder_free: [512]u8

@(private = "file")
log_fall :: proc "system" (e: ^win.EXCEPTION_POINTERS) -> win.LONG {
	context = runtime.default_context()
	r := e.ExceptionRecord
	at := uintptr(r.ExceptionAddress)
	fmt.fprintf(fallen, "CAIU %08x em +%x", u32(r.ExceptionCode), at - run.base)
	if at < run.base || at >= run.end {
		// In someone else's code: whose, and what of ours called it.
		where_: win.MEMORY_BASIC_INFORMATION
		name: [260]u16
		if win.VirtualQuery(rawptr(at), &where_, size_of(where_)) != 0 && where_.AllocationBase != nil {
			n := win.GetModuleFileNameW(win.HMODULE(where_.AllocationBase), &name[0], len(name))
			from := 0
			for c, i in name[:n] {
				if c == '\\' {from = i + 1}
			}
			fmt.fprintf(fallen, " %s+%x", win.utf16_to_utf8_buf(folder_free[:], name[from:n]), at - uintptr(where_.AllocationBase))
		}
	}
	if r.NumberParameters >= 2 {
		fmt.fprintf(fallen, "  %s %x", uintptr(r.ExceptionInformation[0]) == 0 ? "lendo" : "escrevendo", uintptr(r.ExceptionInformation[1]))
	}
	fmt.fprint(fallen, "\nveio de")
	sp := uintptr(e.ContextRecord.Rsp)
	area: win.MEMORY_BASIC_INFORMATION
	if win.VirtualQuery(rawptr(sp), &area, size_of(area)) != 0 {
		top := uintptr(area.BaseAddress) + uintptr(area.RegionSize)
		told := 0
		for a := sp &~ 7; a + 8 <= top && told < 16; a += 8 {
			if v := (^uintptr)(a)^; v > run.base + 0x1000 && v < run.end {
				fmt.fprintf(fallen, " +%x", v - run.base)
				told += 1
			}
		}
	}
	fmt.fprintln(fallen)
	record_log_doing()
	return 0
}

// Where the main thread is now, within the program: in the system's code,
// what called it. 0 when unknown.
@(private)
log_sample :: proc() -> (at: uintptr) {
	if run.main == nil {
		return
	}
	Even :: struct #align(16) {
		c: win.CONTEXT,
	}
	even: Even
	c := &even.c
	c.ContextFlags = 0x100001 // CONTEXT_CONTROL
	// Nothing here may allocate: the thread can hold the heap.
	if win.SuspendThread(run.main) == max(u32) {
		return
	}
	if win.GetThreadContext(run.main, c) {
		at = uintptr(c.Rip)
		if at < run.base || at >= run.end {
			at = 0
			for v in ([^]uintptr)(uintptr(c.Rsp))[:96] {
				if v > run.base + 0x1000 && v < run.end {
					at = v
					break
				}
			}
		}
	}
	win.ResumeThread(run.main)
	return at == 0 ? 0 : at - run.base
}

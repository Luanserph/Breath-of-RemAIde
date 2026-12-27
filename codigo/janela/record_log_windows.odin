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
log_fall :: proc "system" (e: ^win.EXCEPTION_POINTERS) -> win.LONG {
	context = runtime.default_context()
	r := e.ExceptionRecord
	fmt.fprintfln(fallen, "CAIU %08x em +%x", u32(r.ExceptionCode), uintptr(r.ExceptionAddress) - run.base)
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

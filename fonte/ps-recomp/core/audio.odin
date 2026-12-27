// Host audio: the console's mixed sound queued to an SDL device, and an
// optional WAV copy of it.
//
// The console mixes at its own fixed rate, in step with emulated time
// (exactly one frame's worth per frame, or one batch per batch event), and
// hands every batch to audio_push. How far its voices advance must never
// depend on the host: everything here sits after the mix and feeds nothing
// back. On the way to the device:
// - the queue is kept at a target set by the latency setting; up to
//   AUDIO_RATE_MAX faster or slower playback (cubic resampling) absorbs
//   drift between the emulated clock and the sound card's. A steady
//   difference (a display's vsync setting emulated time, a sound card's
//   crystal) is learnt as `drift`, the integral of the queue's error, so
//   the queue holds its target instead of sitting off it far enough for the
//   proportional part to make up the difference;
// - below speed 1 the sound is stretched to fill real time, playing lower
//   and slower in step with the picture;
// - a queue far from its target is brought back at the sound's own pitch:
//   a stretch the length of a few of its waves is played twice when little
//   is left and passed over when too much waits, faded over where the two
//   match best (audio_splice). So a slow frame neither bends the pitch nor
//   leaves the sound trailing behind the picture;
// - one that ran dry is refilled with silence at once, or every frame would
//   click;
// - sound made while loads are run through faster than real time is kept
//   aside and played on in order at its own pace (audio_later); once the
//   machine is back at its pace what is left of it is let go in one fade to
//   the sound of the moment. Letting through whatever fitted the queue left
//   shreds of it, a millisecond long.
package core

import "core:fmt"
import "core:math"
import "core:os"
import sdl "vendor:sdl2"

// Range of the output latency setting, in ms: queued sound plus the device's
// own buffer.
AUDIO_LATENCY_MIN :: 20
AUDIO_LATENCY_MAX :: 250

// The latency both hosts open the device with.
AUDIO_LATENCY_MS :: 50

// Largest playback rate correction that keeps the queue at its target: 0.5%,
// about 9 cents of pitch.
AUDIO_RATE_MAX :: 0.005

// Whether the queue can follow sound mixed `ratio` times as fast as it
// plays (a display clock over the console's): within AUDIO_RATE_MAX, with
// 0.1% left for the proportional correction.
audio_rate_fits :: proc(ratio: f64) -> bool {
	return abs(ratio - 1) <= AUDIO_RATE_MAX - 0.001
}

// Seconds over which a steady queue error moves drift by its own size times
// AUDIO_RATE_MAX: slow beside the proportional part (about 8 s at a 50 ms
// latency), so the two do not ring.
AUDIO_DRIFT_S :: 10.0

// How loud sound sped up (audio.whole) is.
@(private = "file")
WHOLE_GAIN :: 0.5

// Slowest emulated speed audio_push stretches for.
AUDIO_MIN_SPEED :: 0.25

// Interlaced games can alternate light and heavy fields. Average disjoint
// groups so every interval contributes once and paired fields stay together.
AUDIO_SPEED_SAMPLES :: 4

// A host this slow would consume most of the queued latency while waiting for
// a second timing window, so react after the first one.
AUDIO_SPEED_IMMEDIATE :: 0.8

Audio_Speed :: struct {
	value:     f64,
	elapsed:   f64,
	count:     int,
	candidate: f64,
	sustained: bool,
}

audio_speed_update :: proc(state: ^Audio_Speed, expected_seconds, elapsed_seconds: f64) -> f64 {
	if expected_seconds <= 0 || elapsed_seconds <= 0 || elapsed_seconds > expected_seconds * 4 {
		state.elapsed, state.count, state.candidate = 0, 0, 0
		return state.value
	}
	state.elapsed += elapsed_seconds
	state.count += 1
	if state.count < AUDIO_SPEED_SAMPLES {
		return state.value
	}

	target := clamp(expected_seconds * f64(state.count) / state.elapsed, AUDIO_MIN_SPEED, 1)
	state.elapsed, state.count = 0, 0
	if target > 0.98 {
		state.value, state.candidate, state.sustained = 1, 0, false
		return state.value
	}
	if target < AUDIO_SPEED_IMMEDIATE || state.sustained {
		state.value, state.candidate, state.sustained = target, 0, true
		return state.value
	}
	// A moderate one-window delay is usually scheduler jitter. Two consecutive
	// windows establish sustained slowness; their harmonic mean combines their
	// equal expected durations.
	if state.candidate == 0 {
		state.candidate = target
		return state.value
	}
	state.value = 2 / (1 / state.candidate + 1 / target)
	state.candidate, state.sustained = 0, true
	return state.value
}

// Batches are resampled this many input frames at a time.
@(private = "file")
AUDIO_CHUNK :: 256

// One chunk stretched for the slowest speed, plus one frame for the rate
// correction and one for the fractional frame a stretch carries over.
@(private = "file")
AUDIO_STRETCH_MAX :: int(AUDIO_CHUNK / AUDIO_MIN_SPEED) + 2

Audio_Pace :: enum {
	// Real time: keep the queue at its target.
	Paced,
	// Fast-forward: drop batches from the target on, so the queue is not
	// left long when pacing resumes.
	Fast,
	// Unpaced or skipping: queue nothing (it would only be dropped).
	Off,
}

// Counted since the last audio_take_stats, for the game's .Perf report.
Audio_Stats :: struct {
	// Frames mixed: over the emulated time run, they should come to the mix
	// rate, which the host can only correct AUDIO_RATE_MAX off.
	mixed:   int,
	// Times the queue ran dry, and batches dropped for a queue over target.
	dry:     int,
	dropped: int,
	// The lowest the queue was when a batch came, in ms (0 with none).
	low_ms:  f64,
	// The learnt rate difference at the time of the report (audio.rate_ctl.drift).
	drift:   f64,
}

audio: struct {
	rate:         int,
	dev:          sdl.AudioDeviceID,
	// The audio subsystem started; audio_apply opens the device.
	ok:           bool,
	// Frames to keep in the queue, from the latency setting.
	target:       int,
	// Speeds above 1 play faster and higher instead of dropping what does
	// not fit, and quieter.
	whole:        bool,
	stats:        Audio_Stats,
	low:          int,
	// The rate correction's state.
	rate_ctl:     Audio_Rate,
	// Resampling state: output position within the chunk being read (in
	// input frames), and the last three input frames of the previous chunk,
	// oldest first.
	stretch_pos:  f64,
	stretch_prev: [3][2]i16,
	stretch_buf:  [AUDIO_STRETCH_MAX][2]i16,
	silence:      [1024][2]i16,
	// The last frames played on, for a splice to match and repeat, and
	// frames held back until there are enough to pass over some.
	past:         [AUDIO_PAST][2]i16,
	hold:         [AUDIO_HOLD][2]i16,
	held:         int,
	// Some batches were left out: the next one fades in.
	cut:          bool,
	// How much more than usual is kept queued (in targets) since it last ran
	// dry: a host that hands sound over in bursts needs it.
	care:         f64,
	// Sound of a fast-forward still to play, [later_at, later_n), and how far
	// into the fade away from it the sound of the moment is.
	later:        [AUDIO_LATER][2]i16,
	later_at:     int,
	later_n:      int,
	fading:       int,
	work:         [AUDIO_HOLD + AUDIO_PAST][2]i16,
	dump:         ^os.File,
	dump_bytes:   int,
	// What went to the device, raw (AUDIO_OUT).
	out:          ^os.File,
	out_bytes:    int,
}

// Frames a splice fades over, and the least and most it repeats or passes
// over: 4 to 14 ms, waves of 70 Hz up.
@(private = "file")
SPLICE_FADE :: 160
@(private = "file")
SPLICE_MIN :: 180
@(private = "file")
SPLICE_MAX :: 620
@(private = "file")
AUDIO_PAST :: SPLICE_MAX + SPLICE_FADE
@(private = "file")
AUDIO_HOLD :: 4096
// The queue, in targets, under which sound is repeated and over which it is
// passed over.
@(private = "file")
QUEUE_LOW :: 0.45
@(private = "file")
QUEUE_HIGH :: 1.7
// Frames of a fast-forward's sound kept (6 s), and of the fade out of it.
@(private = "file")
AUDIO_LATER :: 6 * 44100
@(private = "file")
LATER_FADE :: 2205
// The most audio.care, what running dry adds to it, and the seconds of sound
// it takes to lose 1.
@(private = "file")
CARE_MOST :: 1.2
@(private = "file")
CARE_DRY :: 0.3
@(private = "file")
CARE_S :: 25.0

// Start audio at the console's mix rate. With `device` false (headless
// runs) no device is opened. `dump` names a WAV file that receives
// everything mixed, valid at every second of sound so a killed run still
// leaves a readable file; one that cannot be created is an error. A missing
// device only leaves the game silent.
audio_init :: proc(rate: int, dump := "", device := true) -> bool {
	audio.rate = rate
	audio.low = max(int)
	if dump != "" {
		f, err := os.create(dump)
		if err != nil {
			fmt.eprintln("audio dump: cannot create", dump, err)
			return false
		}
		audio.dump = f
		audio_wav_header()
	}
	if p := env("AUDIO_OUT"); p != "" {
		// Raw 16-bit stereo, for looking into what the device was given.
		audio.out, _ = os.create(p)
	}
	if !device {
		return true
	}
	if sdl.InitSubSystem({.AUDIO}) != 0 {
		fmt.eprintln("audio disabled: SDL_InitSubSystem:", sdl.GetError())
		return true
	}
	audio.ok = true
	return true
}

// Open the output device for about `latency_ms` from a sound being mixed to
// it reaching the speakers (plus whatever the OS mixer adds). The device
// buffer takes about a quarter of it, as a power of two of 256 frames or
// more; the queue is kept at the rest.
audio_apply :: proc(latency_ms: int) {
	assert(latency_ms >= AUDIO_LATENCY_MIN && latency_ms <= AUDIO_LATENCY_MAX)
	total := audio.rate * latency_ms / 1000
	samples := 256
	for samples * 2 <= total / 4 && samples < 4096 {
		samples *= 2
	}
	audio.target = total - samples
	if !audio.ok {
		return
	}
	if audio.dev != 0 {
		sdl.CloseAudioDevice(audio.dev)
	}
	want := sdl.AudioSpec {
		freq     = i32(audio.rate),
		format   = sdl.AUDIO_S16LSB,
		channels = 2,
		samples  = u16(samples),
	}
	audio.dev = sdl.OpenAudioDevice(nil, false, &want, nil, {})
	if audio.dev == 0 {
		fmt.eprintln("audio disabled: SDL_OpenAudioDevice:", sdl.GetError())
		return
	}
	sdl.PauseAudioDevice(audio.dev, false)
}

// A batch of mixed sound, at emulated speed `speed`.
audio_push :: proc(frames: [][2]i16, speed: f64 = 1, pace: Audio_Pace = .Paced) {
	audio.stats.mixed += len(frames)
	audio_dump(frames)
	if audio.dev == 0 || pace == .Off {
		return
	}
	queued := int(sdl.GetQueuedAudioSize(audio.dev)) / size_of([2]i16)
	audio.low = min(audio.low, queued)
	if pace == .Fast && !audio.whole {
		audio_later(frames, queued)
		return
	} else if !audio_queue_can_accept(pace, queued, audio.target, audio.rate) {
		audio.stats.dropped += 1
		audio.cut = true
		return
	}
	if queued == 0 {
		audio.stats.dry += 1
		if .Perf in trace.active {
			tracef(.Perf, "audio ran dry")
		}
		for n := int(f64(audio.target) * min(0.6 + audio.care, 1.5)); n > 0; n -= len(audio.silence) {
			audio_queue(audio.silence[:min(n, len(audio.silence))])
		}
		// The sound comes up from the silence.
		audio.past = {}
		audio.cut = true
		audio.care = min(audio.care + CARE_DRY, CARE_MOST)
	}
	audio.care = max(audio.care - f64(len(frames)) / (f64(audio.rate) * CARE_S), 0)
	later_fade(frames)
	frames := frames
	if !audio.whole && speed == 1 {
		frames = audio_splice(frames, queued, pace)
	} else if audio.held > 0 {
		// Let go of what a splice held back.
		n := audio.held
		copy(audio.work[:], audio.hold[:n])
		copy(audio.work[n:], frames)
		frames = audio.work[:n + len(frames)]
		audio.held = 0
	}
	step := audio_step(&audio.rate_ctl, queued, audio.target, len(frames), audio.rate, speed)
	if audio.whole {
		step *= max(speed, 1)
	}
	for i := 0; i < len(frames); i += AUDIO_CHUNK {
		audio_queue(audio_resample(frames[i:][:min(AUDIO_CHUNK, len(frames) - i)], step))
	}
}

// Keep a fast-forward's batch, and play on from what is kept as the queue
// has room.
@(private = "file")
audio_later :: proc(batch: [][2]i16, queued: int) {
	a := &audio
	if a.fading > 0 {
		// The last one's sound, still fading: gone.
		a.later_at, a.later_n, a.fading = 0, 0, 0
	}
	if a.held > 0 {
		n := a.held
		a.held = 0
		audio_later(a.hold[:n], max(int))
	}
	n := min(len(batch), AUDIO_LATER - a.later_n)
	copy(a.later[a.later_n:], batch[:n])
	a.later_n += n
	if queued > a.target {
		return
	}
	// A few milliseconds at a time.
	k := min(AUDIO_CHUNK, a.later_n - a.later_at)
	if k > 0 && (k == AUDIO_CHUNK || queued < a.target / 2) {
		out := a.later[a.later_at:][:k]
		a.later_at += k
		m := min(k, AUDIO_PAST)
		copy(a.past[:], a.past[m:])
		copy(a.past[AUDIO_PAST - m:], out[k - m:])
		audio_queue(audio_resample(out, 1))
	}
}

// Fade the first batches after a fast-forward in over what it left to play.
@(private = "file")
later_fade :: proc(batch: [][2]i16) {
	a := &audio
	if a.later_n == 0 {
		return
	}
	left := min(a.later_n - a.later_at, LATER_FADE - a.fading)
	for &f, i in batch {
		if i >= left {
			break
		}
		k := i32((a.fading + i) * 256 / LATER_FADE)
		o := a.later[a.later_at + i]
		f = {i16((i32(o.x) * (256 - k) + i32(f.x) * k) >> 8), i16((i32(o.y) * (256 - k) + i32(f.y) * k) >> 8)}
	}
	n := min(len(batch), left)
	a.later_at += n
	a.fading += n
	if n < len(batch) || a.fading >= LATER_FADE {
		a.later_at, a.later_n, a.fading = 0, 0, 0
	}
}

// The batch as it is to play: itself; with a few waves before it played once
// more when the queue is low; or with some passed over when it is high, for
// which batches are held back (nothing to play yet) until there are enough.
// After batches were left out, faded in from the sound that played last.
@(private = "file")
audio_splice :: proc(batch: [][2]i16, queued: int, pace: Audio_Pace) -> [][2]i16 #no_bounds_check {
	a := &audio
	keep :: proc(out: [][2]i16) -> [][2]i16 {
		a := &audio
		n := min(len(out), AUDIO_PAST)
		copy(a.past[:], a.past[n:])
		copy(a.past[AUDIO_PAST - n:], out[len(out) - n:])
		return out
	}
	assert(a.held + len(batch) <= AUDIO_HOLD)
	copy(a.work[:], a.past[:])
	copy(a.work[AUDIO_PAST:], a.hold[:a.held])
	copy(a.work[AUDIO_PAST + a.held:], batch)
	n := a.held + len(batch)
	in_ := a.work[AUDIO_PAST:][:n]
	level := f64(queued + a.held) / f64(max(a.target, 1)) - a.care
	switch {
	case (a.cut || pace == .Paced && level < QUEUE_LOW) && n < SPLICE_FADE:
		// Too few to fade over: a few batches more.
		copy(a.hold[a.held:], batch)
		a.held = n
		return nil
	case a.cut:
		// The sound before goes on a few of its waves back.
		a.cut = false
		lag := splice_lag(a.work[:], AUDIO_PAST, -1, AUDIO_PAST)
		for i in 0 ..< SPLICE_FADE {
			in_[i] = splice_mix(a.work[AUDIO_PAST + i - lag], in_[i], i)
		}
	case pace == .Paced && level < QUEUE_LOW:
		lag := splice_lag(a.work[:], AUDIO_PAST, -1, AUDIO_PAST)
		// Back by lag, and on from there: lag frames more.
		copy(a.hold[:], a.work[AUDIO_PAST - lag:][:n + lag])
		for i in 0 ..< SPLICE_FADE {
			a.hold[i] = splice_mix(in_[i], a.hold[i], i)
		}
		copy(a.work[:], a.hold[:n + lag])
		a.held = 0
		return keep(a.work[:n + lag])
	case pace == .Paced && level > QUEUE_HIGH:
		if n < SPLICE_MAX + SPLICE_FADE {
			copy(a.hold[a.held:], batch)
			a.held = n
			return nil
		}
		lag := splice_lag(a.work[:], AUDIO_PAST, 1, AUDIO_PAST + n)
		for i in 0 ..< SPLICE_FADE {
			in_[lag + i] = splice_mix(in_[i], in_[lag + i], i)
		}
		a.held = 0
		return keep(in_[lag:])
	}
	a.held = 0
	return keep(in_)
}

// Frame i of a fade from one sound to another.
@(private = "file")
splice_mix :: #force_inline proc(from, to: [2]i16, i: int) -> [2]i16 {
	k := i32(i * 256 / SPLICE_FADE)
	return {i16((i32(from.x) * (256 - k) + i32(to.x) * k) >> 8), i16((i32(from.y) * (256 - k) + i32(to.y) * k) >> 8)}
}

// How many frames back (way -1) or on (1) the sound at `at` repeats itself
// best, by the likeness of what stands round there; nothing past `end` is
// read. The frames just before `at` are matched going back, those from it on
// going forward.
@(private = "file")
splice_lag :: proc(x: [][2]i16, at, way, end: int) -> int #no_bounds_check {
	from := way < 0 ? at - SPLICE_FADE : at
	value :: #force_inline proc(x: [][2]i16, i: int) -> f32 {
		return f32(i32(x[i].x) + i32(x[i].y))
	}
	score :: proc(x: [][2]i16, from, lag: int, stride: int) -> f32 {
		dot, power: f32
		for i := 0; i < SPLICE_FADE; i += stride {
			a, b := value(x, from + i), value(x, from + i + lag)
			dot += a * b
			power += b * b
		}
		return dot / math.sqrt(power + 1e4)
	}
	best, best_score := SPLICE_MIN, min(f32)
	most := way < 0 ? min(SPLICE_MAX, from) : min(SPLICE_MAX, end - SPLICE_FADE - from)
	for lag := SPLICE_MIN; lag <= most; lag += 4 {
		if s := score(x, from, way * lag, 4); s > best_score {
			best, best_score = lag, s
		}
	}
	coarse := best
	best_score = min(f32)
	for lag in max(coarse - 4, SPLICE_MIN) ..= min(coarse + 4, most) {
		if s := score(x, from, way * lag, 1); s > best_score {
			best, best_score = lag, s
		}
	}
	return best
}

// Fast-forward keeps no excess queued sound. Paced playback instead keeps
// transient catch-up audio intact unless the queue is already past the
// largest supported latency, where dropping bounds memory and device delay.
audio_queue_can_accept :: proc(pace: Audio_Pace, queued, target, rate: int) -> bool {
	if pace == .Fast {
		return queued <= target
	}
	return queued <= rate * AUDIO_LATENCY_MAX / 1000
}

// The rate correction's state, carried from batch to batch.
Audio_Rate :: struct {
	// Learnt steady rate difference: the playback speed-up, beyond the
	// proportional correction, that holds the queue at its target.
	drift:  f64,
	// Frames of sound still to push before drift learns again.
	settle: int,
}

// Input frames per output frame for a batch of n frames with `queued`
// frames waiting against `target`. The correction is the proportional part
// plus drift, at most AUDIO_RATE_MAX either way. Drift integrates the
// queue's error per second of sound, so batch size does not matter. It
// holds while the queue says nothing about the clocks: under a quarter of
// its target, for a second of sound after it ran dry (a load, a slow frame,
// a debugger stop; slowness that keeps it running dry keeps drift held) or
// after audio_settle, and off speed 1: past it the step stays 1 and the
// excess is dropped, under it the host's speed is no clock's. It also holds
// while the correction is already past AUDIO_RATE_MAX the way the error
// pushes it (conditional integration): the step is at its bound, so more
// drift would only wind up and overshoot once the error is gone.
audio_step :: proc(r: ^Audio_Rate, queued, target, n, rate: int, speed: f64) -> f64 {
	if queued == 0 {
		r.settle = rate
	}
	error := clamp(f64(queued - target) / f64(max(target, 1)), -1, 1)
	correction := r.drift + AUDIO_RATE_MAX * error
	saturated := correction * error > 0 && abs(correction) > AUDIO_RATE_MAX
	if r.settle <= 0 && speed == 1 && queued >= target / 4 && !saturated {
		r.drift = clamp(r.drift + AUDIO_RATE_MAX * error * f64(n) / (f64(rate) * AUDIO_DRIFT_S), -AUDIO_RATE_MAX, AUDIO_RATE_MAX)
	}
	r.settle = max(r.settle - n, 0)
	return min(speed, 1) * (1 + clamp(correction, -AUDIO_RATE_MAX, AUDIO_RATE_MAX))
}

// Hold drift for a second of sound: emulated time was rebased on real time
// (a pause ended, fast-forward stopped, pacing fell behind), or the host
// took over 1.25 vblanks for one, so the queue's error until it settles is
// not the clocks'. A host that stays slow keeps drift held.
audio_settle :: proc() {
	audio.rate_ctl.settle = audio.rate
}

// Sound waiting in the queue.
audio_queued_ms :: proc() -> f64 {
	if audio.dev == 0 {
		return 0
	}
	return f64(sdl.GetQueuedAudioSize(audio.dev) / size_of([2]i16)) * 1000 / f64(audio.rate)
}

// The counts since the last call, which starts them again.
audio_take_stats :: proc() -> Audio_Stats {
	s := audio.stats
	s.low_ms = audio.low == max(int) ? 0 : f64(audio.low) * 1000 / f64(audio.rate)
	s.drift = audio.rate_ctl.drift
	audio.stats = {}
	audio.low = max(int)
	return s
}

// Finish the dump.
audio_close :: proc() {
	if audio.dump != nil {
		audio_wav_header()
		os.close(audio.dump)
		audio.dump = nil
	}
}

@(private = "file")
audio_queue :: proc(frames: [][2]i16) {
	bytes := len(frames) * size_of([2]i16)
	if audio.out != nil {
		os.write_at(audio.out, ([^]u8)(raw_data(frames))[:bytes], i64(audio.out_bytes))
		audio.out_bytes += bytes
	}
	if sdl.QueueAudio(audio.dev, raw_data(frames), u32(bytes)) != 0 {
		fmt.eprintln("audio disabled: SDL_QueueAudio:", sdl.GetError())
		sdl.CloseAudioDevice(audio.dev)
		audio.dev = 0
	}
}

// Resample up to AUDIO_CHUNK frames to 1/step times their length by cubic
// (Catmull-Rom) interpolation, one frame behind so the frame after each
// interpolated pair is always at hand. Linear interpolation is a lowpass
// wherever the fraction sits near one half, and at a step this close to 1 it
// sits there for seconds: about 3 dB down at 12 kHz, 6 dB at 16 kHz. The
// previous chunk's last three frames join the two.
@(private = "file")
audio_resample :: proc(frames: [][2]i16, step: f64) -> [][2]i16 {
	assert(len(frames) <= AUDIO_CHUNK && step >= AUDIO_MIN_SPEED * (1 - AUDIO_RATE_MAX))
	// Frame k of the chunk, or of the previous one for k in -3 ..< 0.
	at :: proc(frames: [][2]i16, k: int) -> [2]i16 {
		return k < 0 ? audio.stretch_prev[3 + k] : frames[k]
	}
	n := 0
	for audio.stretch_pos < f64(len(frames)) && n < AUDIO_STRETCH_MAX {
		i := int(audio.stretch_pos)
		t := audio.stretch_pos - f64(i)
		f0, f1, f2, f3 := at(frames, i - 3), at(frames, i - 2), at(frames, i - 1), frames[i]
		for c in 0 ..< 2 {
			p0, p1, p2, p3 := f64(f0[c]), f64(f1[c]), f64(f2[c]), f64(f3[c])
			y := p1 + 0.5 * t * (p2 - p0 + t * (2 * p0 - 5 * p1 + 4 * p2 - p3 + t * (3 * (p1 - p2) + p3 - p0)))
			audio.stretch_buf[n][c] = i16(clamp(audio.whole ? y * WHOLE_GAIN : y, -32768, 32767))
		}
		n += 1
		audio.stretch_pos += step
	}
	audio.stretch_pos -= f64(len(frames))
	for k in 0 ..< 3 {
		audio.stretch_prev[k] = at(frames, len(frames) - 3 + k)
	}
	return audio.stretch_buf[:n]
}

@(private = "file")
audio_dump :: proc(frames: [][2]i16) {
	if audio.dump == nil {
		return
	}
	bytes := len(frames) * size_of([2]i16)
	if _, err := os.write_at(audio.dump, ([^]u8)(raw_data(frames))[:bytes], i64(44 + audio.dump_bytes)); err != nil {
		fmt.eprintln("audio dump: write failed:", err)
		os.close(audio.dump)
		audio.dump = nil
		return
	}
	second := audio.rate * size_of([2]i16)
	before := audio.dump_bytes / second
	audio.dump_bytes += bytes
	if audio.dump_bytes / second != before {
		audio_wav_header()
	}
}

// The 44-byte header for the sound written so far: 16-bit PCM stereo.
@(private = "file")
audio_wav_header :: proc() {
	data := u32(audio.dump_bytes)
	hdr := [11]u32 {
		0x46464952, // "RIFF"
		36 + data,
		0x45564157, // "WAVE"
		0x20746d66, // "fmt "
		16,
		1 | 2 << 16, // PCM, stereo
		u32(audio.rate),
		u32(audio.rate) * 4,
		4 | 16 << 16, // block align, bits per sample
		0x61746164, // "data"
		data,
	}
	if _, err := os.write_at(audio.dump, ([^]u8)(&hdr)[:44], 0); err != nil {
		fmt.eprintln("audio dump: header write failed:", err)
	}
}

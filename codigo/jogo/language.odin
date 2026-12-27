// The language of what the port itself writes: the debug menu and the notices
// (not a PS1 feature). The game's own text is the disc's.
//
// [text] language = auto (the computer's: Portuguese on one in Portuguese,
// English on any other), pt or en.
package qol

import "core:strings"
import host "ps:psx/host"
import sdl "vendor:sdl2"

Language :: enum {
	Auto,
	Pt,
	En,
}

@(private = "file")
spoken: Language // Auto until first asked

@(private)
language_reset :: proc() {
	spoken = config.text_language
	host.english = say("pt", "en") == "en"
}

// PT or EN, whichever is spoken.
@(private)
say :: proc(pt, en: string) -> string {
	if spoken == .Auto {
		spoken = config.text_language
		if spoken == .Auto {
			spoken = system_portuguese() ? .Pt : .En
		}
	}
	return spoken == .En ? en : pt
}

// say, in the letters of the game's font (pt).
@(private)
say_game :: proc(p, en: string) -> string {
	return pt(say(p, en))
}

@(private = "file")
system_portuguese :: proc() -> bool {
	list := sdl.GetPreferredLocales()
	if list == nil {
		return false
	}
	defer sdl.free(list)
	return list[0].language != nil && strings.equal_fold(string(list[0].language), "pt")
}

LANGUAGE_KEYS := [Language]string{.Auto = "auto", .Pt = "pt", .En = "en"}
@(private)
LANGUAGE_TEXT := [Language]string{.Auto = "Auto", .Pt = "Portugues", .En = "English"}

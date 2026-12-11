package recorder

// Image Sequence: one PNG per frame.

import "core:c"
import "core:log"
import "core:os"
import "core:strings"
import stbi "vendor:stb/image"

@(recorder={name="Image Sequence", picture=true})
@(typ_guid={guid="781829fa-1706-46d5-b6ef-07ffe140a5ff"})
Recorder_ImageSequence :: struct {
	// Where each frame goes, relative to the project folder. <take> is the
	// take number, <frame> the frame number.
	path: string,
	// Keeps the picture's alpha. Off writes RGB, with no alpha channel.
	alpha: bool,
	rgb: []u8 `json:"-" inspect:"-"`,
}

type_reset_Recorder_ImageSequence :: proc(r: ^Recorder_ImageSequence) {
	type_cleanup_Recorder_ImageSequence(r)
	r.path = strings.clone("Recordings/Frames_<take>/frame_<frame>.png")
}

type_cleanup_Recorder_ImageSequence :: proc(r: ^Recorder_ImageSequence) {
	delete(r.path)
	r.path = ""
}

recorder_begin_Recorder_ImageSequence :: proc(r: ^Recorder_ImageSequence, s: ^Session) -> bool {
	if !strings.contains(r.path, "<frame>") {
		log.errorf("Recorder: the Image Sequence path %q has no <frame>, every frame would overwrite the last", r.path)
		return false
	}
	return make_parent_directory(output_path(s, r.path, 0))
}

recorder_frame_Recorder_ImageSequence :: proc(r: ^Recorder_ImageSequence, s: ^Session, f: ^Frame) {
	if f.pixels == nil do return
	path := strings.clone_to_cstring(output_path(s, r.path, f.index), context.temp_allocator)
	ok: c.int
	// stb's file writer is not built for wasm: a browser build writes no frames.
	when ODIN_ARCH != .wasm32 {
		if r.alpha {
			ok = stbi.write_png(path, c.int(f.width), c.int(f.height), 4, raw_data(f.pixels), c.ptrdiff_t(f.width * 4))
		} else {
			n := f.width * f.height
			if len(r.rgb) != n * 3 {
				delete(r.rgb)
				r.rgb = make([]u8, n * 3)
			}
			for i in 0 ..< n {
				r.rgb[i * 3 + 0] = f.pixels[i * 4 + 0]
				r.rgb[i * 3 + 1] = f.pixels[i * 4 + 1]
				r.rgb[i * 3 + 2] = f.pixels[i * 4 + 2]
			}
			ok = stbi.write_png(path, c.int(f.width), c.int(f.height), 3, raw_data(r.rgb), c.ptrdiff_t(f.width * 3))
		}
	}
	if ok == 0 do log.errorf("Recorder: frame %d could not be written to %s", f.index, path)
}

recorder_end_Recorder_ImageSequence :: proc(r: ^Recorder_ImageSequence, s: ^Session) {
	delete(r.rgb)
	r.rgb = nil
}

// Makes the folder `path` is in, with every folder above it. False, logged,
// when it cannot.
make_parent_directory :: proc(path: string) -> bool {
	dir, _ := os.split_path(path)
	if dir == "" || os.exists(dir) do return true
	if err := os.make_directory_all(dir); err != nil {
		log.errorf("Recorder: the folder %s cannot be made: %v", dir, err)
		return false
	}
	return true
}

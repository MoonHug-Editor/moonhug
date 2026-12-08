package recorder

// Image Sequence: one PNG per frame.

import "core:c"
import "core:log"
import "core:os"
import "core:strings"
import stbi "vendor:stb/image"

Image_Sequence :: struct {
	// Where each frame goes, relative to the project folder. <take> is the
	// take number, <frame> the frame number.
	path: string,
	// Keeps the picture's alpha. Off writes RGB, with no alpha channel.
	alpha: bool,
	rgb: []u8 `json:"-" inspect:"-"`,
}

@(recorder={name="Image Sequence"})
recorder_image_sequence :: proc() -> Kind {
	return kind(Image_Sequence, {.Picture}, _image_sequence_defaults, _image_sequence_begin, _image_sequence_frame, _image_sequence_end)
}

@(private = "file")
_image_sequence_defaults :: proc(r: ^Image_Sequence) {
	r.path = "Recordings/Frames_<take>/frame_<frame>.png"
}

@(private = "file")
_image_sequence_begin :: proc(r: ^Image_Sequence, s: ^Session) -> bool {
	if !strings.contains(r.path, "<frame>") {
		log.errorf("Recorder: the Image Sequence path %q has no <frame>, every frame would overwrite the last", r.path)
		return false
	}
	return make_parent_directory(output_path(s, r.path, 0))
}

@(private = "file")
_image_sequence_frame :: proc(r: ^Image_Sequence, s: ^Session, f: ^Frame) {
	if f.pixels == nil do return
	path := strings.clone_to_cstring(output_path(s, r.path, f.index), context.temp_allocator)
	ok: c.int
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
	if ok == 0 do log.errorf("Recorder: frame %d could not be written to %s", f.index, path)
}

@(private = "file")
_image_sequence_end :: proc(r: ^Image_Sequence, s: ^Session) {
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

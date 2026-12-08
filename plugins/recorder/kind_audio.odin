package recorder

// Audio: the game's sound as a WAV file.

import "core:encoding/endian"
import "core:log"
import "core:os"
import "core:strings"

Sample_Format :: enum {
	PCM_16,   // 16-bit integers, what every player reads
	Float_32, // 32-bit floats, the mix as it is
}

@(recorder={name="Audio", sound=true})
@(typ_guid={guid="a4015789-bc89-4bca-aa91-222ea8b28075"})
Recorder_Audio :: struct {
	// The WAV file, relative to the project folder. <take> is the take number.
	path:   string,
	format: Sample_Format,
	file:   ^os.File `json:"-" inspect:"-"`,
	bytes:  int `json:"-" inspect:"-"`,
	buf:    [dynamic]u8 `json:"-" inspect:"-"`,
}

type_reset_Recorder_Audio :: proc(r: ^Recorder_Audio) {
	type_cleanup_Recorder_Audio(r)
	r.path = strings.clone("Recordings/Audio_<take>.wav")
}

type_cleanup_Recorder_Audio :: proc(r: ^Recorder_Audio) {
	delete(r.path)
	r.path = ""
}

recorder_begin_Recorder_Audio :: proc(r: ^Recorder_Audio, s: ^Session) -> bool {
	if s.sample_rate == 0 {
		log.error("Recorder: the Audio recorder has no sound to record, the audio plugin is not installed")
		return false
	}
	path := output_path(s, r.path)
	if !make_parent_directory(path) do return false
	f, err := os.create(path)
	if err != nil {
		log.errorf("Recorder: %s cannot be written: %v", path, err)
		return false
	}
	r.file = f
	r.bytes = 0
	header := wav_header(s.sample_rate, s.channels, r.format, 0)
	_, _ = os.write(f, header[:])
	return true
}

recorder_frame_Recorder_Audio :: proc(r: ^Recorder_Audio, s: ^Session, f: ^Frame) {
	if r.file == nil || len(f.sound) == 0 do return
	wav_samples(&r.buf, f.sound, r.format)
	n, _ := os.write(r.file, r.buf[:])
	r.bytes += n
}

recorder_end_Recorder_Audio :: proc(r: ^Recorder_Audio, s: ^Session) {
	delete(r.buf)
	r.buf = nil
	if r.file == nil do return
	header := wav_header(s.sample_rate, s.channels, r.format, r.bytes)
	_, _ = os.write_at(r.file, header[:], 0)
	os.close(r.file)
	r.file = nil
}

// A WAV header for `data_bytes` bytes of samples.
wav_header :: proc(rate, channels: int, format: Sample_Format, data_bytes: int) -> (h: [44]u8) {
	bits := 16 if format == .PCM_16 else 32
	block := channels * bits / 8
	copy(h[0:], "RIFF")
	endian.put_u32(h[4:], .Little, u32(36 + data_bytes))
	copy(h[8:], "WAVEfmt ")
	endian.put_u32(h[16:], .Little, 16)
	endian.put_u16(h[20:], .Little, 1 if format == .PCM_16 else 3)
	endian.put_u16(h[22:], .Little, u16(channels))
	endian.put_u32(h[24:], .Little, u32(rate))
	endian.put_u32(h[28:], .Little, u32(rate * block))
	endian.put_u16(h[32:], .Little, u16(block))
	endian.put_u16(h[34:], .Little, u16(bits))
	copy(h[36:], "data")
	endian.put_u32(h[40:], .Little, u32(data_bytes))
	return
}

// The samples as WAV bytes in `out`, replacing what it held.
wav_samples :: proc(out: ^[dynamic]u8, sound: []f32, format: Sample_Format) {
	clear(out)
	switch format {
	case .PCM_16:
		resize(out, len(sound) * 2)
		for v, i in sound {
			endian.put_i16(out[i * 2:], .Little, i16(clamp(v, -1, 1) * 32767))
		}
	case .Float_32:
		resize(out, len(sound) * 4)
		for v, i in sound {
			endian.put_f32(out[i * 4:], .Little, v)
		}
	}
}

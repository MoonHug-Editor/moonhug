package recorder

// Movie: picture and sound in one mp4, encoded by ffmpeg. The frames go to
// ffmpeg through a pipe as they come. The sound goes to a WAV beside the
// movie, and when the recording ends a second ffmpeg run puts the two
// together and the WAV goes.
//
// ffmpeg is found on PATH, in /opt/homebrew/bin or /usr/local/bin, or where
// the MH_FFMPEG environment variable points.

import "core:fmt"
import "core:log"
import "core:os"
import "core:strings"

FFMPEG_ENV :: "MH_FFMPEG"

@(recorder={name="Movie", picture=true, sound=true})
@(typ_guid={guid="692d4199-c176-4f3a-bede-56ea30685180"})
Recorder_Movie :: struct {
	// The mp4 file, relative to the project folder. <take> is the take number.
	path:  string,
	// Records the game's sound into the movie.
	sound: bool,
	// 0 to 100, higher is better and larger. 100 is lossless, 90 looks
	// lossless, and each 16 less about halves the file (movie_crf).
	quality: int `decor:range(0, 100)`,
	_out:     string `json:"-" inspect:"-"`, // the movie, while recording
	_video:   string `json:"-" inspect:"-"`, // where the picture goes: the movie, or a file to mux
	_wav:     string `json:"-" inspect:"-"`,
	_pipe:    ^os.File `json:"-" inspect:"-"`,
	_ffmpeg:  os.Process `json:"-" inspect:"-"`,
	_audio:   ^os.File `json:"-" inspect:"-"`,
	_bytes:   int `json:"-" inspect:"-"`,
	_buf:     [dynamic]u8 `json:"-" inspect:"-"`,
	_broken:  bool `json:"-" inspect:"-"`,
}

type_reset_Recorder_Movie :: proc(r: ^Recorder_Movie) {
	type_cleanup_Recorder_Movie(r)
	r.path = strings.clone("Recordings/Movie_<take>.mp4")
	r.sound = true
	r.quality = 90
}

type_cleanup_Recorder_Movie :: proc(r: ^Recorder_Movie) {
	delete(r.path)
	r.path = ""
}

recorder_begin_Recorder_Movie :: proc(r: ^Recorder_Movie, s: ^Session) -> bool {
	exe := ffmpeg_find()
	if exe == "" {
		log.errorf("Recorder: the Movie recorder needs ffmpeg, which is not on PATH (install it, or set %s to its path)", FFMPEG_ENV)
		return false
	}
	out := output_path(s, r.path)
	if !make_parent_directory(out) do return false
	sound := r.sound && s.sample_rate > 0
	r._out = strings.clone(out)
	r._video = strings.clone(sound ? fmt.tprintf("%s.video.mp4", out) : out)
	r._wav = strings.clone(sound ? fmt.tprintf("%s.sound.wav", out) : "")
	r._broken = false
	_ignore_broken_pipes()

	read, write, perr := os.pipe()
	if perr != nil {
		log.errorf("Recorder: no pipe to ffmpeg: %v", perr)
		_movie_free(r)
		return false
	}
	command := []string{
		exe, "-y", "-loglevel", "error", "-nostdin",
		"-f", "rawvideo", "-pix_fmt", "rgba", "-s", fmt.tprintf("%dx%d", s.width, s.height), "-r", fmt.tprintf("%d", s.fps), "-i", "pipe:0",
		"-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", fmt.tprintf("%d", movie_crf(r.quality)), "-preset", "medium", "-movflags", "+faststart",
		"-an", r._video,
	}
	p, err := os.process_start({command = command, stdin = read, stderr = os.stderr})
	os.close(read)
	if err != nil {
		log.errorf("Recorder: ffmpeg did not start: %v", err)
		os.close(write)
		_movie_free(r)
		return false
	}
	r._ffmpeg = p
	r._pipe = write

	if sound {
		f, ferr := os.create(r._wav)
		if ferr != nil {
			log.errorf("Recorder: %s cannot be written: %v", r._wav, ferr)
			_movie_close(r, s, false)
			return false
		}
		r._audio = f
		r._bytes = 0
		header := wav_header(s.sample_rate, s.channels, .Float_32, 0)
		_, _ = os.write(f, header[:])
	}
	return true
}

recorder_frame_Recorder_Movie :: proc(r: ^Recorder_Movie, s: ^Session, f: ^Frame) {
	if r._pipe != nil && !r._broken && f.pixels != nil {
		if _, err := os.write(r._pipe, f.pixels); err != nil {
			log.errorf("Recorder: ffmpeg stopped taking frames at frame %d: %v", f.index, err)
			r._broken = true
		}
	}
	if r._audio != nil && len(f.sound) > 0 {
		wav_samples(&r._buf, f.sound, .Float_32)
		n, _ := os.write(r._audio, r._buf[:])
		r._bytes += n
	}
}

recorder_end_Recorder_Movie :: proc(r: ^Recorder_Movie, s: ^Session) {
	_movie_close(r, s, true)
}

// Closes what begin opened. `keep` false throws the output away: the
// recorder could not begin, so the movie would have no frame in it.
@(private = "file")
_movie_close :: proc(r: ^Recorder_Movie, s: ^Session, keep: bool) {
	ok := keep && !r._broken
	if r._pipe != nil {
		os.close(r._pipe)
		r._pipe = nil
		state, err := os.process_wait(r._ffmpeg)
		if keep && (err != nil || state.exit_code != 0) {
			log.errorf("Recorder: ffmpeg failed on %s (exit %d)", r._video, state.exit_code)
			ok = false
		}
	}
	if r._audio != nil {
		header := wav_header(s.sample_rate, s.channels, .Float_32, r._bytes)
		_, _ = os.write_at(r._audio, header[:], 0)
		os.close(r._audio)
		r._audio = nil
		if ok do ok = _movie_mux(r)
	}
	if r._wav != "" {
		// The two halves of a movie with sound.
		os.remove(r._wav)
		os.remove(r._video)
	} else if !keep {
		os.remove(r._video)
	}
	if ok do log.infof("Recorder: %s written", r._out)
	_movie_free(r)
}

// The H.264 constant rate factor for a quality of 0 to 100. The factor runs
// the other way, 0 lossless to 51 worst, and 18 looks lossless: quality 100
// is 0, 90 is 18, 0 is 51, in a straight line on each side of 90.
movie_crf :: proc(quality: int) -> int {
	q := f32(clamp(quality, 0, 100))
	crf := (100 - q) * 1.8 if q >= 90 else 18 + (90 - q) * 33 / 90
	return int(crf + 0.5)
}

// The picture and the sound into the movie, the picture as it is.
@(private = "file")
_movie_mux :: proc(r: ^Recorder_Movie) -> bool {
	command := []string{
		ffmpeg_find(), "-y", "-loglevel", "error", "-nostdin",
		"-i", r._video, "-i", r._wav,
		"-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart",
		r._out,
	}
	p, err := os.process_start({command = command, stderr = os.stderr})
	if err != nil {
		log.errorf("Recorder: ffmpeg did not start to add the sound: %v", err)
		return false
	}
	state, werr := os.process_wait(p)
	if werr != nil || state.exit_code != 0 {
		log.errorf("Recorder: ffmpeg could not add the sound to %s (exit %d)", r._out, state.exit_code)
		return false
	}
	return true
}

@(private = "file")
_movie_free :: proc(r: ^Recorder_Movie) {
	delete(r._out)
	delete(r._video)
	delete(r._wav)
	delete(r._buf)
	r._out, r._video, r._wav, r._buf = "", "", "", nil
}

// The ffmpeg to run: MH_FFMPEG, else the first on PATH, else Homebrew's.
// "" when there is none. Temp-allocated.
ffmpeg_find :: proc() -> string {
	if env := os.get_env(FFMPEG_ENV, context.temp_allocator); env != "" do return env
	name := "ffmpeg.exe" when ODIN_OS == .Windows else "ffmpeg"
	sep := ";" when ODIN_OS == .Windows else ":"
	path := os.get_env("PATH", context.temp_allocator)
	for dir in strings.split_iterator(&path, sep) {
		if dir == "" do continue
		candidate := fmt.tprintf("%s/%s", dir, name)
		if os.exists(candidate) do return candidate
	}
	for candidate in ([]string{"/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"}) {
		if os.exists(candidate) do return candidate
	}
	return ""
}

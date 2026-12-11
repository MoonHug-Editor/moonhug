package run

import rc "moonhug:editor/runconfig"

// The rendering demo as a browser page: `mh play rendering_sample:web`.
// `--smoke` checks the page in headless Chrome against web_frame.png, which
// `--smoke-write` writes.
SCENE :: "cd7a406e-fcb2-41b5-84f1-7995468c2b4b" // rendering_demo.scene

main :: proc() {
	rc.play_web({out = "builds/rendering_sample_web", web_frame = "packages/rendering_sample/run_configs/web_frame.png"}, SCENE)
}

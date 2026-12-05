package gpu_debug

// Whether a debug editor creates its GPU device in SDL's debug mode, per
// developer. On Vulkan (Windows, Linux) that loads the validation layer when
// the Vulkan SDK installed it, which reports a misused GPU call where it
// happens and costs a lot of CPU per frame. On Metal the checks cost little.
// A release editor never asks for it. Read before the GPU device exists
// (editor/main.odin), ahead of the other user settings, so a change applies
// at the next launch.
GPU_Debug :: struct {
	validation: bool `decor:help(text="Restart the editor to apply: the GPU device is created at startup. Debug editors only, make debug. A release editor, make run, never validates. On Windows and Linux this loads the Vulkan validation layer when the Vulkan SDK is installed: it reports a misused GPU call where it happens, and costs a lot of CPU per frame, so the editor draws far fewer frames. On macOS the Metal checks cost little.")`,
}

@(user_settings={name="GPU Debug", tab="GPU Debug"})
settings := GPU_Debug{validation = true}

// The settings' name, which names their file in UserSettings/.
NAME :: "GPU Debug"

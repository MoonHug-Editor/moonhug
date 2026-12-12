package rendering_sample

// Sample content for the renderer: the glTF models, materials, shaders and
// textures the demos share, the rendering demo scene, the sub-assets demo, and
// the scenes the fidelity compare and the render cost measurement use.
// assets/build/run.buildprofile plays the rendering demo. The package ships no code.

// Load-bearing: prebuild discovers packages by scanned DECLARATIONS, and a file
// with only a package clause is invisible to it.
RENDERING_SAMPLE :: true

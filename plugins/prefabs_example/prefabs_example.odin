package prefabs_example

// A test-bed package: its assets/ holds an editable prefab/variant chain
// (c -> c_Variant -> blobs -> blobs_Variant -> host), meant to be opened and
// edited in the editor. Its tests/ runs INVARIANT tests (byte-stable
// roundtrip, no spurious override capture, variant edit propagation, deep
// overrides) against a copy of that chain with its own guids,
// moonhug/tests/fixtures/prefab_chain, so editing the example breaks no test.
// The tests derive expectations from the files rather than hardcoding
// authored values: a chain edited in the editor can be copied over the
// fixture (with the fixture's guids kept) to test it.
//
// test_components.odin declares the components its tests use for behavior
// that components outside the engine package must share with engine ones.
PREFABS_EXAMPLE :: true

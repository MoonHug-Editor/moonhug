#+build !darwin
package host

// Poison (poison_darwin.odin) is not done on this system: a copy stays as it
// is after its session.

poison_copy :: proc(inside: rawptr, session: int) {}
poison_lift :: proc() {}
poison_test :: proc(inside: rawptr) {}

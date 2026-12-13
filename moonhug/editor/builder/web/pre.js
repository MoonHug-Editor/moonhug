// The page side of a MoonHug browser build.
//
// Odin's wasi_wasm32 code imports its file and clock calls from the module
// "wasi_snapshot_preview1". Emscripten supplies some of them. The rest are
// here, over Emscripten's file system, so core:os reads the preloaded files.
// The export writes MH_MIXER_NAMES in a file loaded before this one.
Module['instantiateWasm'] = (imports, done) => {
  const wasi = imports['wasi_snapshot_preview1'] = imports['wasi_snapshot_preview1'] || {};
  const OK = 0, BADF = 8, INVAL = 28, NOENT = 44, IO = 29;
  const dec = new TextDecoder();
  const str = (ptr, len) => dec.decode(HEAPU8.slice(ptr, ptr + len));
  const abs = (ptr, len) => PATH.normalize('/' + str(ptr, len));
  const errno = (e) => (e && e.errno) ? e.errno : IO;
  const args = ['game', '--project=/', '--catalog=/data/catalog.json'].concat(Module['mhArgs'] || []);
  const enc = new TextEncoder();
  const view = () => new DataView(HEAPU8.buffer);
  const put_stat = (buf, st) => {
    const v = view();
    for (let i = 0; i < 64; i += 4) v.setUint32(buf + i, 0, true);
    v.setBigUint64(buf + 0, BigInt(st.dev), true);
    v.setBigUint64(buf + 8, BigInt(st.ino), true);
    v.setUint8(buf + 16, FS.isDir(st.mode) ? 3 : 4);
    v.setBigUint64(buf + 24, BigInt(st.nlink), true);
    v.setBigUint64(buf + 32, BigInt(st.size), true);
    const ns = (d) => BigInt(d.getTime()) * 1000000n;
    v.setBigUint64(buf + 40, ns(st.atime), true);
    v.setBigUint64(buf + 48, ns(st.mtime), true);
    v.setBigUint64(buf + 56, ns(st.ctime), true);
  };
  let root_fd = -1;
  const mine = {
    // One preopened folder, the root, at descriptor 3.
    fd_prestat_get: (fd, buf) => {
      if (root_fd < 0) root_fd = FS.open('/', 0).fd;
      if (fd !== root_fd) return BADF;
      const v = view(); v.setUint8(buf, 0); v.setUint32(buf + 4, 1, true); return OK;
    },
    fd_prestat_dir_name: (fd, ptr, len) => { HEAPU8[ptr] = 47; return OK; },
    args_sizes_get: (argc, size) => {
      const v = view(); v.setUint32(argc, args.length, true);
      v.setUint32(size, args.reduce((n, a) => n + enc.encode(a).length + 1, 0), true); return OK;
    },
    args_get: (argv, buf) => {
      for (let i = 0; i < args.length; i++) {
        const b = enc.encode(args[i]);
        view().setUint32(argv + i * 4, buf, true);
        HEAPU8.set(b, buf); HEAPU8[buf + b.length] = 0; buf += b.length + 1;
      }
      return OK;
    },
    path_open: (dirfd, dirflags, ptr, len, oflags, rights, inheriting, fdflags, out) => {
      const read = (rights & 2n) !== 0n, write = (rights & 64n) !== 0n;
      let flags = write ? (read ? 2 : 1) : 0;
      if (oflags & 1) flags |= 0x40;
      if (oflags & 2) flags |= 0x10000;
      if (oflags & 4) flags |= 0x80;
      if (oflags & 8) flags |= 0x200;
      if (fdflags & 1) flags |= 0x400;
      try { view().setUint32(out, FS.open(abs(ptr, len), flags, 0o666).fd, true); return OK; } catch (e) { return errno(e); }
    },
    path_filestat_get: (dirfd, flags, ptr, len, buf) => {
      try { put_stat(buf, FS.stat(abs(ptr, len))); return OK; } catch (e) { return errno(e); }
    },
    fd_filestat_get: (fd, buf) => {
      try { put_stat(buf, FS.fstat(fd)); return OK; } catch (e) { return errno(e); }
    },
    path_create_directory: (dirfd, ptr, len) => { try { FS.mkdir(abs(ptr, len)); return OK; } catch (e) { return errno(e); } },
    path_remove_directory: (dirfd, ptr, len) => { try { FS.rmdir(abs(ptr, len)); return OK; } catch (e) { return errno(e); } },
    path_unlink_file: (dirfd, ptr, len) => { try { FS.unlink(abs(ptr, len)); return OK; } catch (e) { return errno(e); } },
    path_rename: (fd, ptr, len, nfd, nptr, nlen) => { try { FS.rename(abs(ptr, len), abs(nptr, nlen)); return OK; } catch (e) { return errno(e); } },
    // Emscripten's own fd_sync waits on the browser, which a frame cannot
    // do. The user data folder is written to browser storage after a file
    // closes (the mount at the end of this file), so there is nothing to wait for.
    fd_sync: () => OK,
    fd_datasync: () => OK,
  };
  for (const [name, fn] of Object.entries(mine)) wasi[name] = fn;

  // Odin's SDL_mixer binding imports its functions from a module named
  // "system:SDL3_mixer". The library is linked into this same wasm, so each
  // import forwards to the export of that name.
  let mh_exports = null;
  const mixer = imports['system:SDL3_mixer'] = {};
  for (const name of MH_MIXER_NAMES) mixer[name] = (...a) => mh_exports[name](...a);

  // Odin's allocator grows the wasm memory itself, which detaches the page's
  // views of it. Memory only grows while wasm runs, so the views are checked
  // each time wasm calls into the page and each time it returns to it.
  const fresh = () => { if (wasmMemory.buffer !== HEAPU8.buffer) updateMemoryViews(); };
  // An import that suspends the wasm (a sleep, a wait) stays as it is: it
  // must be called from wasm directly. Chrome makes one an object of the
  // Suspending class. Safari makes it a plain native function, told apart
  // only by looking the same as one made here.
  const probe = new WebAssembly.Suspending(async () => {});
  const suspends = (fn) => fn instanceof WebAssembly.Suspending ||
    (typeof probe === 'function' && typeof fn === 'function' && fn.name === probe.name && String(fn) === String(probe));
  for (const mod of Object.values(imports)) {
    for (const [name, fn] of Object.entries(mod)) {
      if (suspends(fn)) continue;
      if (typeof fn === 'function') mod[name] = function () { fresh(); return fn.apply(this, arguments); };
    }
  }
  WebAssembly.instantiateStreaming(fetch('index.wasm'), imports).then((out) => {
    mh_exports = out.instance.exports;
    done(out.instance, out.module);
    // The page writes into memory it got from malloc, so that call checks too.
    const malloc = _malloc;
    _malloc = (n) => { const p = malloc(n); fresh(); return p; };
  });
  return {};
};

// The game's own files (prefs and saves) are under SDL's pref path, which is
// below /libsdl. That folder is kept in the browser's IndexedDB: read back
// before the game starts, and written after a file in it closes.
Module['preRun'] = (Module['preRun'] || []).concat(() => {
  FS.mkdir('/libsdl');
  FS.mount(IDBFS, { autoPersist: true }, '/libsdl');
  addRunDependency('mh-user-data');
  FS.syncfs(true, (err) => {
    if (err) console.error('user data is not read from browser storage: ' + err);
    removeRunDependency('mh-user-data');
  });
});

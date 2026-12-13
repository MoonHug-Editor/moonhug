# MoonHug Demo

The demo game of the MoonHug engine. It is a MoonHug project: the game is the plugin in `packages/app`, and every engine plugin and sample is linked in `packages/`, so the editor opens each sample scene.

## Run

It lives in the engine repo, beside the engine it runs on: `engine` is a committed link to the parent folder, so a demo change and the engine change it needs are one commit. From this folder:

```sh
make setup
make run
```

- `make setup` builds what the engine needs, once per machine.
- `make run` builds the editor and opens the project. `make play` builds and runs the game, and `make help` lists every command.

## License

zlib, see [LICENSE](LICENSE).

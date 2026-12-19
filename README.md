# Home Assistant

Tools for my Home Assistant setup:

- [blueprints/](./blueprints/README.md): automation blueprints for room buttons
  and lights-off hours, with their tests and uploader.
- [nu-lib-dir/ha/](./nu-lib-dir/ha/mod.nu): the `ha` Nushell module, which
  downloads Home Assistant's logs and reports Matter outages and Thread border
  router errors. It draws them as charts with
  [render-press](https://github.com/maxburs/render-press).

## Development

You need [Nix](https://nixos.org/download/) with
[flakes turned on](https://wiki.nixos.org/wiki/Flakes#Setup), and Git. The
[flake](./flake.nix) pins Nushell, `uv`, Python, Ruff, Prettier and nixfmt, so
the commands below work whatever Nushell you have installed, or without one.
From the repo:

- `nix run .#check` checks that every Nushell file parses, then runs the `ha`
  module's tests and the blueprints' tests.
- `nix run .#format` formats Python with Ruff, YAML and Markdown with Prettier,
  and Nix with nixfmt.
- `nix develop --command nu` opens the pinned Nushell with those tools on your
  `PATH`. Plain `nix develop` opens Bash.

The first run downloads the tools, and `.#check` also downloads Home Assistant
for the blueprints' tests. To hide Nix's warning about uncommitted changes, add
`--no-warn-dirty` after `nix run`, as in `nix run --no-warn-dirty .#check`.

Once per clone, turn on the pre-commit hook, which stops a commit if any file
isn't formatted:

```sh
git config core.hooksPath .githooks
```

The hook checks the files in your working tree, not just the staged ones. To fix
them, run `nix run .#format`, then stage the changes. To commit anyway, run
`git commit --no-verify`.

To update the flake's pinned versions, run `nix flake update`. The blueprints'
tests pin Home Assistant's version separately, in the header of
[test_lighting.py](./blueprints/test_lighting.py).

The `ha` module runs in your own Nushell, whose version may differ from the
flake's. To test it on yours, run `nu nu-lib-dir/ha/test.nu`.

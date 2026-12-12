---
title: "Contribution"
description: "Ways to contribute, what a pull request needs, AI use and licensing"
weight: 30
tags: ["contributing"]
path: general/guides
---

## Ways to contribute
- Report a bug or propose a feature in a GitHub issue or on Discord.
- Fix a bug.
- Add a feature, in the editor or as a plugin.
- Add a test or improve a doc.

## Before a large change
- Ask on Discord first. It saves from duplicate work and what wouldn't fit editor's direction.
- A feature that does not fit the editor might still work as a custom plugin. A plugin lives in its own folder and is added or removed without touching the editor. See [Plugins](../core/Plugins.md).

## Setup
- [Install, Build and Run](InstallBuildAndRun.md) covers the engine checkout and the project that engine work runs in.

## A pull request
- One topic per pull request.
- `make build` and `make test` pass.
- No formatter run and no unrelated cleanup: the diff holds only lines the change needs.
- A change in behaviour comes with a test.
- A change a user can see comes with its doc update in the same pull request.
- The description says what changes and how it was checked.
- The commit message starts with `fix:` or `feat:`, with an optional scope such as `fix(inspector):`.

## AI use
- AI tools are OK. Author should understand the change, test it and be able to explain it.

## Code and docs
- Code follows the [Style Guide](StyleGuide.md).
- Docs describe how things are, in plain present tense.

## Licensing
- MoonHug is licensed under the zlib License (`LICENSE` at the repository root). A submitted contribution is licensed under the same terms. There is no CLA and no sign-off.
- Code the author did not write: the pull request says where it comes from and under what license.
- A new dependency gets a row in [Third Party Notices](THIRD_PARTY_NOTICES.md).

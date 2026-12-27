# AI Decision Record: Add MIT License to Template Repository

## Context & Goal

The `project-template` repository did not declare an open-source license. Because this repository is a Copier template (`_subdirectory: template`), adding a license requires distinguishing between the license governing the template repository itself and any license applied to downstream scaffolded projects.

## Architecture & Key Decisions

- **MIT License at Repository Root**: Added a canonical MIT `LICENSE` file (`Copyright (c) 2026 Meni Livne`) at the repository root and linked it in a new `## License` section in `README.md`.
- **Excluded from Scaffolded Projects**: Kept `LICENSE` outside `template/` (consistent with `copier.yml` setting `_subdirectory: template`) so generated projects do not silently inherit the template author's copyright notice or license choice.
- **Regression Assertion**: Added `test ! -f "$TMPDIR/rendered-default/LICENSE"` to `Justfile`'s `test-template` recipe alongside `copier.yml` to verify root-only scoping during `just validate`.

## Alternatives Considered & Rejected

- **Adding a Copier `license` variable and `template/LICENSE.jinja`**: Considered scaffolding a parameterized license for downstream projects as well, but opted to license only `project-template` itself for now to keep template prompts minimal and avoid imposing default licensing assumptions on newly generated private/public repositories.

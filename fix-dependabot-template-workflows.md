# AI Decision Record: Group root and template workflow Dependabot bumps

## Context & Goal
Dependabot PR #29 (`cachix/install-nix-action` v31 -> v32) failed CI in `just test-template` because it updated `.github/workflows/validate.yml` while leaving `template/.github/workflows/validate.yml` at v31, tripping `diff -u .github/workflows/validate.yml template/.github/workflows/validate.yml`. Similarly, `template/.github/workflows/pr-review.yml` was still on `actions/checkout@v4` while the root workflow had already moved to `v7`.

Two separate issues in `.github/dependabot.yml` caused this:
1. In `dependabot-core`'s `Dependabot::GithubActions::FileFetcher`, only `directory: "/"` is special-cased to scan `.github/workflows/`. Any non-root `directory` scans that directory itself (`*.ya?ml`, non-recursively). Because `template/` has no top-level YAML files, `directory: "/template"` matched nothing.
2. Even with `"/template/.github/workflows"`, keeping two separate `updates:` blocks produces two independent PRs (`github-actions` and `template-github-actions`), neither of which can pass the `validate.yml` parity check on its own.

## Architecture & Key Decisions
- **Single `updates:` entry with `directories: ["/", "/template/.github/workflows"]`**: Scans both `.github/workflows/` (via the `"/"` special case) and `template/.github/workflows/` directly, while grouping all GitHub Actions updates across both directories into a single weekly PR (`github-actions` group across 2 directories).
- **Keep `template/.github/dependabot.yml` on `directory: "/"`**: Scaffolded projects do not contain a `template/` directory, so generated repositories continue using standard root scanning.
- **Sync drifted action versions now**: Bump `cachix/install-nix-action` to `v32` in both `validate.yml` files (superseding PR #29) and bump `actions/checkout` from `v4` to `v7` in `template/.github/workflows/pr-review.yml`.
- **Guard in `just test-template`**: Assert that `.github/dependabot.yml` references `"/template/.github/workflows"` and does not regress to separate `directory:` entries.

## Alternatives Considered & Rejected
- **Two `updates:` entries pointing to `"/"` and `"/template/.github/workflows"`**: Fixes file discovery for `template/`, but Dependabot still opens two separate PRs that each break `diff -u .github/workflows/validate.yml template/.github/workflows/validate.yml`.
- **Relaxing or removing the `validate.yml` parity check in `Justfile`**: Rejected because silent drift between the repository's own validation workflow and the template's validation workflow was the original failure mode that `ci-harden-validate-workflow` set out to prevent.
- **Symlinking `.github/workflows/validate.yml` to `template/.github/workflows/validate.yml`**: Previously rejected because GitHub Actions does not reliably load symlinked workflow files.

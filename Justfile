# Project Task Runner

# List available recipes
default:
    @just --list

# Format code and configuration files
format: sync-agent-ignore
    @echo "No formatter configured yet. Customize this recipe in the Justfile!"

# Run code and markdown linting checks
lint:
    @echo "No linter configured yet. Customize this recipe in the Justfile!"

# Regenerate .claude/settings.json's Read-deny rules from .agentignore
sync-agent-ignore:
    @scripts/sync-agent-ignore.sh

# Check that .claude/settings.json is in sync with .agentignore
check-agent-ignore-sync:
    @scripts/sync-agent-ignore.sh --check

# Test Copier template generation and verification
test-template:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "Testing Copier template generation..."
    TMPDIR=$(mktemp -d)
    trap 'rm -rf "$TMPDIR"' EXIT

    # 1. Verify root developer tooling files are symlinks to template/
    failed=0
    for symlink in .agentignore .envrc .githooks/commit-msg .githooks/pre-commit .claude/settings.json; do
      if [[ ! -L "$symlink" ]]; then
        echo "error: root file '$symlink' is not a symlink to template/" >&2
        failed=1
      fi
    done
    if [[ "$failed" -ne 0 ]]; then
      exit 1
    fi
    diff -u .gitignore template/.gitignore

    # Verify sync-agent-ignore.sh is tracked as an executable regular file (not a symlink)
    test -f scripts/sync-agent-ignore.sh
    test ! -L scripts/sync-agent-ignore.sh
    test -x scripts/sync-agent-ignore.sh

    # 2. Test default template rendering (enable_pr_reviews=true)
    copier copy --defaults --trust . "$TMPDIR/rendered-default"
    test -f "$TMPDIR/rendered-default/README.md"
    test -f "$TMPDIR/rendered-default/shell.nix"
    test -f "$TMPDIR/rendered-default/.claude/settings.json"
    test -f "$TMPDIR/rendered-default/.github/workflows/pr-review.yml"
    test -f "$TMPDIR/rendered-default/.github/dependabot.yml"
    test -f "$TMPDIR/rendered-default/.github/workflows/validate.yml"
    test ! -f "$TMPDIR/rendered-default/LICENSE"
    test ! -f "$TMPDIR/rendered-default/copier.yml"
    test ! -f "$TMPDIR/rendered-default/scripts/create-project.sh"
    test ! -f "$TMPDIR/rendered-default/scripts/sync-agent-ignore.sh"
    test ! -d "$TMPDIR/rendered-default/scripts"
    test ! -d "$TMPDIR/rendered-default/.beads"

    # The root validate workflow is a separate file from the one shipped to
    # generated projects (GitHub does not reliably load symlinked workflows),
    # so assert they have not drifted apart.
    diff -u .github/workflows/validate.yml template/.github/workflows/validate.yml

    # Dependabot's github-actions fetcher only maps "/" to .github/workflows/;
    # non-root paths scan the named directory itself, and separate update
    # entries open separate PRs that would each fail the validate.yml diff above.
    grep -qF '"/"' .github/dependabot.yml
    grep -qF '"/template/.github/workflows"' .github/dependabot.yml
    directories_count=$(grep -cE '^[[:space:]]*(-[[:space:]]*)?directories:' .github/dependabot.yml || true)
    if [[ "$directories_count" -ne 1 ]] || grep -qE '^[[:space:]]*(-[[:space:]]*)?directory:' .github/dependabot.yml; then
      echo "error: .github/dependabot.yml must use a single 'directories:' list (and no 'directory:' entries) so root and template workflows bump in one PR" >&2
      exit 1
    fi

    # Same for the nixpkgs pin, which lives in two shell files: a bump must
    # update both, and an empty match means the pattern no longer finds a pin.
    pin_pattern='archive/[0-9a-f]{40}\.tar\.gz|sha256 = "[^"]+"'
    root_pin=$(grep -oE "$pin_pattern" shell.nix)
    template_pin=$(grep -oE "$pin_pattern" template/shell.nix.jinja)
    if [[ -z "$root_pin" || "$root_pin" != "$template_pin" ]]; then
      echo "error: nixpkgs pin differs between shell.nix and template/shell.nix.jinja" >&2
      exit 1
    fi

    # `just validate` below runs in the already-active root shell, so the
    # rendered shell.nix would otherwise never be evaluated. This catches a
    # broken pin (bad url or hash) or a templating mistake before a user does.
    nix-instantiate "$TMPDIR/rendered-default/shell.nix" >/dev/null

    # Verify rendered project passes its own validation suite
    (cd "$TMPDIR/rendered-default" && just validate)

    # 3. Test template rendering with PR reviews disabled (enable_pr_reviews=false)
    copier copy --defaults --trust -d enable_pr_reviews=false -d project_name="Custom CLI App" . "$TMPDIR/rendered-no-pr"
    test -f "$TMPDIR/rendered-no-pr/README.md"
    test ! -f "$TMPDIR/rendered-no-pr/.github/workflows/pr-review.yml"

    # 3b. The issue automation is off by default and on when asked for.
    test ! -f "$TMPDIR/rendered-default/.github/workflows/issue-triage.yml"
    test ! -f "$TMPDIR/rendered-default/.github/workflows/implement-issue.yml"
    copier copy --defaults --trust -d enable_issue_automation=true . "$TMPDIR/rendered-automation"
    test -f "$TMPDIR/rendered-automation/.github/workflows/issue-triage.yml"
    test -f "$TMPDIR/rendered-automation/.github/workflows/implement-issue.yml"
    test -x "$TMPDIR/rendered-automation/scripts/setup-github.sh"
    # The agent's pull requests are reviewed by the implementation workflow itself, and the
    # project's own review workflow steps aside for them so a click does not add a second one.
    # The jobs live in the shared workflow, called by @v1 (the latest 1.x release), never by a
    # branch such as @main, and nothing still names the repository's old name (GitHub does not
    # redirect uses: after a rename).
    grep -qE 'uses: menil/issue-and-pr-agent-actions/\.github/workflows/implement\.yml@v1( |$)' "$TMPDIR/rendered-automation/.github/workflows/implement-issue.yml"
    grep -q "startsWith(github.head_ref, 'agent/issue-')" "$TMPDIR/rendered-automation/.github/workflows/pr-review.yml"
    # (An if, not a leading !: with set -e a negated command never stops the script.)
    if grep -rnE 'pr-code-review-action|issue-and-pr-agent-actions[^ ]*@main' "$TMPDIR/rendered-default/.github" "$TMPDIR/rendered-automation/.github"; then
        echo "error: a generated workflow names the old repository or a branch of the new one" >&2
        exit 1
    fi
    grep -q "## Issue automation" "$TMPDIR/rendered-automation/README.md"
    ! grep -q "## Issue automation" "$TMPDIR/rendered-default/README.md"
    # A project without it says so, and one with it runs the script (which, outside a git
    # repository, only explains itself).
    (cd "$TMPDIR/rendered-default" && just setup-github | grep -q "generated without the issue automation")
    (cd "$TMPDIR/rendered-automation" && just setup-github | grep -q "not a git repository")
    (cd "$TMPDIR/rendered-automation" && just validate)
    # The scaffolding script must set it up after it creates the repository, not before.
    create_line=$(grep -n 'gh repo create' scripts/create-project.sh | head -1 | cut -d: -f1)
    setup_line=$(grep -n 'scripts/setup-github.sh' scripts/create-project.sh | head -1 | cut -d: -f1)
    if [[ -z "$setup_line" || "$setup_line" -le "$create_line" ]]; then
      echo "error: create-project.sh must run scripts/setup-github.sh after 'gh repo create'" >&2
      exit 1
    fi

    # 4. Test scaffolding script dry run
    ./scripts/create-project.sh --dry-run --defaults --template . "$TMPDIR/dry-run-app"
    test -f "$TMPDIR/dry-run-app/README.md"
    test ! -d "$TMPDIR/dry-run-app/scripts"

    # 5. Verify scaffolding script rejects target paths inside template directory (both shallow and multi-level)
    err_output=$(./scripts/create-project.sh --dry-run --defaults --template . "./internal-target-error" 2>&1 || true)
    if ! echo "$err_output" | grep -q "Target directory cannot be inside the template repository"; then
      echo "error: create-project.sh should have rejected target path inside template repository. Got:" >&2
      echo "$err_output" >&2
      exit 1
    fi
    test ! -d "./internal-target-error"

    # Verify '.' inside template repository is rejected
    err_output_dot=$(./scripts/create-project.sh --dry-run --defaults --template . "." 2>&1 || true)
    if ! echo "$err_output_dot" | grep -q "Target directory cannot be inside the template repository"; then
      echo "error: create-project.sh should have rejected '.' inside template repository. Got:" >&2
      echo "$err_output_dot" >&2
      exit 1
    fi

    # Verify multi-level nested target is rejected without leaking intermediate directories
    ./scripts/create-project.sh --dry-run --defaults --template . "./deep/nested/error-path" >/dev/null 2>&1 || true
    test ! -d "./deep"

    # 6. Verify pre-flight check catches nested git repositories before Copier runs
    NESTED_TEST_DIR="$TMPDIR/template-with-nested-git"
    mkdir -p "$NESTED_TEST_DIR/.git" "$NESTED_TEST_DIR/nested-repo/.git"
    touch "$NESTED_TEST_DIR/copier.yml"
    nested_err=$(./scripts/create-project.sh --dry-run --defaults --template "$NESTED_TEST_DIR" "$TMPDIR/nested-out" 2>&1 || true)
    if ! echo "$nested_err" | grep -q "Nested git repositories found inside template source"; then
      echo "error: create-project.sh should have detected nested .git directory. Got:" >&2
      echo "$nested_err" >&2
      exit 1
    fi

    echo "✅ Copier template verification passed."

# Test the one-time GitHub setup script against a fake gh and throwaway repositories
test-setup-github:
    tests/test-setup-github.sh

# Run all local checks (tests, format checks, lints)
validate: check-agent-ignore-sync lint test-template test-setup-github

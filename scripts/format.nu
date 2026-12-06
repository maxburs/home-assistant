# Formats the repo with the versions the flake pins: Python with Ruff (which
# also sorts imports), YAML and Markdown with Prettier, and Nix with nixfmt.
#
#   nix run .#format
#   nix run .#format -- --check     # check without editing, as the pre-commit hook does

const ROOT = path self ..

def main [
  --check # report unformatted files instead of formatting them
]: nothing -> nothing {
  cd $ROOT
  # Like Ruff and Prettier, skip ignored files but include untracked ones.
  let nix_files = ^git ls-files --cached --others --exclude-standard '*.nix' | lines
  if $check {
    ^ruff check --select I
    ^ruff format --check
    ^prettier --check '**/*.{md,yaml,yml}'
    ^nixfmt --check ...$nix_files
  } else {
    ^ruff check --select I --fix
    ^ruff format
    ^prettier --write --log-level warn '**/*.{md,yaml,yml}'
    ^nixfmt ...$nix_files
  }
}

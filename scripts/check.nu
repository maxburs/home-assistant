# Checks that every Nushell file parses, then runs the tests for the `ha` module
# and the blueprints. Stops at the first failure.
#
#   nix run .#check

const ROOT = path self ..

def main []: nothing -> nothing {
  cd $ROOT
  # glob returns absolute paths. nu-check needs them to resolve a file's
  # relative `use`; given a relative path, it resolves from this script's folder.
  for file in (glob **/*.nu) {
    if not (nu-check $file) {
      print -e $"($file) doesn't parse:"
      nu-check --debug $file # prints the parse error, then fails
    }
  }
  ^nu nu-lib-dir/ha/test.nu
  ^uv run --script blueprints/test_lighting.py
}

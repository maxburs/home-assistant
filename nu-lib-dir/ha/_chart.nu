# Charts, drawn with render-press's Nushell commands (`render timeline` and
# `render linechart`). They must be loaded before `use ha`, as dotfiles'
# config.nu loads them at startup, since Nushell finds the commands `ha` calls
# when it reads `ha`. The commands that draw return the chart, which shows at
# the prompt, and `save chart.png` saves; with --table, they return a table
# instead.

# How charts get times: without an offset, which render draws as written, so a
# chart shows the log's local times; with one, it would show UTC. Across a DST
# change, a span may look an hour longer or shorter; one under an hour, as the
# clocks go back, can seem to end before it starts, and render leaves it out
# with a warning.
export const CHART_TIME_FORMAT = '%Y-%m-%dT%H:%M:%S'

# Fails unless render-press's Nushell commands are loaded.
export def require-render []: nothing -> nothing {
  if (which 'render linechart' | is-empty) {
    error make --unspanned {
      msg: "render-press's `render` commands aren't loaded"
      help: (
        'Install render-press (nix profile add github:maxburs/render-press), and load '
        + 'its Nushell module, which `render init nu` prints, before `use ha`. Or pass '
        + '--table to get the table instead of a chart.'
      )
    }
  }
}

# The chart `draw` makes of the rows piped in, by calling render. Or, if there
# are none, nothing, after printing `none`: render can't draw an empty table.
export def draw-chart [none: string, draw: closure]: list -> any {
  let rows = $in
  if ($rows | is-empty) {
    print $none
    return
  }
  $rows | do $draw
}

# ha — download Home Assistant's logs, and read its OpenThread Border Router's
# and Matter Server's to see how the Thread network is doing.
#
# Load it when you need it (dotfiles' config.nu puts this repo's nu-lib-dir/
# folder on NU_LIB_DIRS, so this works from any folder), then type `ha` and
# press tab to list its commands. Leave off the `*` in `use ha *`, which would
# drop their `ha` prefix.
#
#   use ha
#   ha download                                 # the Thread add-ons' logs and the device names, into ha/data/
#   ha download core host --logs 1000           # any other logs (tab lists them), their last 1000 lines
#   ha matter disconnects --since 2026-10-11    # a timeline of when each device was offline, from then on
#   ha matter disconnects --daily               # a chart of how many outages began each day, by device
#   ha matter disconnects --table               # the outages as a table, with when each device was last heard
#   ha border-router errors --daily             # a chart of the border router's errors, by day
#   ha matter disconnects | save outages.png    # a chart, saved
#
# The commands read the downloaded data unless given a log's path, and
# `help ha <command>` shows a command's flags. They draw charts with
# render-press's Nushell commands, which must be loaded before `use ha`, as
# dotfiles' config.nu loads them; --table returns a table instead.
# Tests: nu nu-lib-dir/ha/test.nu

export use _download.nu download
export use border-router.nu
export use matter.nu

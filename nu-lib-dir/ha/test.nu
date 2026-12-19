# test.nu — tests for the ha module, through its commands, with small made-up
# logs.
# Run with:  nu ~/workspace/home-assistant/nu-lib-dir/ha/test.nu

# The expected times are Los Angeles times across its 2026 DST change, so run
# in that time zone whatever this machine's is.
const SELF = path self
if $env.TZ? != 'America/Los_Angeles' {
  with-env {TZ: 'America/Los_Angeles'} { ^$nu.current-exe $SELF }
  exit $env.LAST_EXIT_CODE
}

const HERE = path self .

# Stand-ins for render-press's commands, which `ha` calls to draw: what they
# were given, instead of a chart. They're defined before `use`, so `ha` sees
# them, as it sees the real ones when they're loaded first.
def "render timeline" [--start: string, --end: string, --by: list<string>, --color: string]: list -> record {
  {timeline: {start: $start, end: $end, by: $by, color: $color}, rows: $in}
}
def "render linechart" [--x: string, --y: list<string>, --by: list<string>]: list -> record {
  {linechart: {x: $x, y: $y, by: $by}, rows: $in}
}

use $HERE

$env.TESTS_PASSED = 0
$env.TESTS_FAILED = 0

def --env check [actual, expected, name: string]: nothing -> nothing {
  if $actual == $expected {
    print $"  ok   ($name)"
    $env.TESTS_PASSED += 1
  } else {
    print $"  FAIL ($name):\n    expected ($expected | to nuon)\n    got      ($actual | to nuon)"
    $env.TESTS_FAILED += 1
  }
}

# Run `ha download <args>` in the module copy at `module`, with `bin` first on
# PATH, after clearing its data/. Returns the files it saved, by name (logs as
# text, JSON parsed), and its error if it failed.
def download-in [module: path, bin: path, args: string]: nothing -> record {
  let data = $module | path join data
  rm -rf $data
  let result = with-env {PATH: ($env.PATH | prepend $bin)} {
    ^$nu.current-exe -n -c $"use ($module); ha download ($args) | ignore" | complete
  }
  let files = if ($data | path exists) { ls $data } else { [] }
  {
    files: ($files | reduce --fold {} {|f, all|
      let name = $f.name | path basename
      $all | insert $name (if ($name | str ends-with '.json') { open $f.name } else { open --raw $f.name | str trim })
    })
    error: (if $result.exit_code != 0 { $result.stderr | ansi strip })
  }
}

let workdir = mktemp -d

try {
  # otbr-agent was already running when this log starts, so the first run's
  # times are counted back from the restart. The restart's last error is after
  # the DST change, and the indented line continues the failed send.
  let border_router_log = $workdir | path join border-router.txt
  [
    '1d.00:00:00.000 [W] P-RadioSpinel-: Handle transmit done failed: ChannelAccessFailure'
    '2d.00:00:00.000 [N] Mle-----------: Role router -> leader'
    '2026-10-31 12:00:00 homeassistant zigpy.serial[234] DEBUG Connection lost: None'
    '[12:00:00] INFO: Starting otbr-agent...'
    '00:00:00.000 [C] P-RadioSpinel-: RCP => [C] Platform------: Reset info: 0x3 (EXT)'
    '13:59:59.000 [W] P-RadioSpinel-: Handle transmit done failed: ChannelAccessFailure'
    '3d.00:00:00.000 [N] MeshForwarder-: Failed to send IPv6 UDP msg, error:NoAck, prio:low'
    '3d.00:00:00.000 [N] MeshForwarder-:     dst:[fd0b::1]:5540'
  ] | str join "\n" | save $border_router_log

  let caf = 'Handle transmit done failed: ChannelAccessFailure'
  check (ha border-router errors $border_router_log) [
    {time: '2026-10-30 Fri 12:00:00', level: W, module: P-RadioSpinel, message: $caf}
    {time: '2026-11-01 Sun 01:59:59', level: W, module: P-RadioSpinel, message: $caf}
    {time: '2026-11-03 Tue 11:00:00', level: N, module: MeshForwarder, message: 'Failed to send IPv6 UDP msg, error:NoAck, prio:low'}
  ] "ha border-router errors: estimated first run, DST, continuation lines"
  check (ha border-router errors $border_router_log --daily --table) [
    {date: '2026-10-30 Fri', ChannelAccessFailure: 1, NoAck: 0, total: 1}
    {date: '2026-10-31 Sat', ChannelAccessFailure: 0, NoAck: 0, total: 0}
    {date: '2026-11-01 Sun', ChannelAccessFailure: 1, NoAck: 0, total: 1}
    {date: '2026-11-02 Mon', ChannelAccessFailure: 0, NoAck: 0, total: 0}
    {date: '2026-11-03 Tue', ChannelAccessFailure: 0, NoAck: 1, total: 1}
  ] "ha border-router errors --daily --table: a column per kind, days without errors"
  let daily = ha border-router errors $border_router_log --daily
  check {linechart: $daily.linechart, rows: ($daily.rows | length), errors: ($daily.rows | where errors > 0)} {
    linechart: {x: day, y: [errors], by: [kind]}
    rows: 10
    errors: [
      {day: '2026-10-30', kind: ChannelAccessFailure, errors: 1}
      {day: '2026-11-01', kind: ChannelAccessFailure, errors: 1}
      {day: '2026-11-03', kind: NoAck, errors: 1}
    ]
  } "ha border-router errors --daily: a line per kind, a point per day, days without errors too"
  check (ha border-router errors $border_router_log --since '2026-11-01 12:00' | get time) ['2026-11-03 Tue 11:00:00'] "ha border-router errors --since"

  # Node 0xa (10) is removed while offline. 0x12 (18) comes back twice; before
  # its second outage, its subscription times out but comes back, so when it
  # was last heard is unknown. 7 never comes back, and its subscription times
  # out after it went offline, which still says when it was last heard. The
  # server's own node going offline isn't an outage.
  let matter_log = $workdir | path join matter.txt
  [
    '2026-10-01 10:00:00.000 INFO   ClientSubscription   Subscription aa to peer @1:a timed out after 1m 41s'
    '2026-10-01 10:03:00.000 INFO   ClientNode           server-2-134b.@1:a is offline'
    '2026-10-01 11:00:00.000 INFO   Peer                 Removing @1:a'
    '2026-10-01 12:00:00.000 INFO   ClientSubscription   Subscription bb to peer @1:12 timed out after 15m 38s'
    '2026-10-01 12:03:00.000 INFO   ClientNode           server-2-134b.@1:12 is offline'
    '2026-10-01 12:30:00.000 INFO   ClientNode           server-2-134b.@1:12 is online'
    '2026-10-03 07:00:00.000 INFO   ClientSubscription   Subscription cc to peer @1:12 timed out after 15m 38s'
    '2026-10-03 07:00:01.000 INFO   ClientInteraction    Subscription successful « @1:12•3aed⇵4ca1 3↔3+1 id: dd interval: 15m timeout: 15m 38s'
    '2026-10-03 08:00:00.000 INFO   ClientNode           server-2-134b.@1:12 is offline'
    '2026-10-03 09:00:00.000 INFO   ClientNode           server-2-134b.@1:12 is online'
    '2026-10-04 06:00:00.000 INFO   ClientNode           server-2-134b.@1:7 is offline'
    '2026-10-04 06:00:00.100 NOTICE Node                 server-2-134b is offline'
    '2026-10-04 06:05:00.000 INFO   ClientSubscription   Subscription ee to peer @1:7 timed out after 15m 38s'
    '2026-10-05 12:00:00.000 INFO   ClientInteraction    Invoke » @1:6•9c02⇵b86f 1.onOff.on with (no payload)'
  ] | str join "\n" | save $matter_log
  # `ha download` saves names next to the log; only node 18's is known here.
  [{node: 18, name: 'Bedroom lightswitch'}] | to json | save ($workdir | path join matter-nodes.json)

  let switch = 'Bedroom lightswitch'
  check (ha matter disconnects $matter_log) {
    timeline: {start: offline, end: until, by: [device], color: state}
    rows: [
      {device: 'node 10', offline: '2026-10-01T10:03:00', until: '2026-10-01T11:00:00', state: offline}
      {device: $switch, offline: '2026-10-01T12:03:00', until: '2026-10-01T12:30:00', state: offline}
      {device: $switch, offline: '2026-10-03T08:00:00', until: '2026-10-03T09:00:00', state: offline}
      {device: 'node 7', offline: '2026-10-04T06:00:00', until: '2026-10-05T12:00:00', state: offline}
    ]
  } "ha matter disconnects: a lane per device, outages until online, removed or the log's end, in local time"
  check (ha matter disconnects $matter_log --table) [
    {node: 10, name: null, last_heard: '2026-10-01 Thu 09:58:19', offline: '2026-10-01 Thu 10:03:00', online: removed, down: 57min}
    {node: 18, name: $switch, last_heard: '2026-10-01 Thu 11:44:22', offline: '2026-10-01 Thu 12:03:00', online: '2026-10-01 Thu 12:30:00', down: 27min}
    {node: 18, name: $switch, last_heard: null, offline: '2026-10-03 Sat 08:00:00', online: '2026-10-03 Sat 09:00:00', down: 1hr}
    {node: 7, name: null, last_heard: '2026-10-04 Sun 05:49:22', offline: '2026-10-04 Sun 06:00:00', online: 'still offline', down: 30hr}
  ] "ha matter disconnects --table: names, last heard, removed, still offline"
  check (ha matter disconnects $matter_log --daily --table) [
    {date: '2026-10-01 Thu', 'node 7': 0, 'node 10': 1, 'node 18': 1, total: 2}
    {date: '2026-10-02 Fri', 'node 7': 0, 'node 10': 0, 'node 18': 0, total: 0}
    {date: '2026-10-03 Sat', 'node 7': 0, 'node 10': 0, 'node 18': 1, total: 1}
    {date: '2026-10-04 Sun', 'node 7': 1, 'node 10': 0, 'node 18': 0, total: 1}
    {date: '2026-10-05 Mon', 'node 7': 0, 'node 10': 0, 'node 18': 0, total: 0}
  ] "ha matter disconnects --daily --table: a column per node, days without outages"
  let daily = ha matter disconnects $matter_log --daily
  check {linechart: $daily.linechart, rows: ($daily.rows | length), outages: ($daily.rows | where outages > 0)} {
    linechart: {x: day, y: [outages], by: [device]}
    rows: 15
    outages: [
      {day: '2026-10-01', device: 'node 10', outages: 1}
      {day: '2026-10-01', device: $switch, outages: 1}
      {day: '2026-10-03', device: $switch, outages: 1}
      {day: '2026-10-04', device: 'node 7', outages: 1}
    ]
  } "ha matter disconnects --daily: a line per device, a point per day, days without outages too"

  # Without render-press's commands loaded, a command fails instead of drawing.
  let without = ^$nu.current-exe -n -c $"use ($HERE); ha matter disconnects ($matter_log)" | complete
  check ($without.stderr | str contains "render-press's `render` commands aren't loaded") true "ha matter disconnects: fails without render-press's commands"

  # `ha download` saves into its own module's data/, so it runs in a copy of
  # the module, with a stand-in ssh that prints the command it was given, or a
  # device registry with one Matter device for `cat`.
  let module = $workdir | path join ha
  mkdir $module
  glob ($HERE | path join '*.nu') | each {|f| cp $f $module } | ignore
  let bin = $workdir | path join bin
  mkdir $bin
  let registry = {data: {devices: [
    {identifiers: [[matter deviceid_E6CE0CDD66449486-0000000000000012-MatterNodeDevice]], name: 'BILRESA dual button', name_by_user: $switch}
    {identifiers: [[hue bridge]], name: 'Hue bridge', name_by_user: null}
    # Paired again as node 0x14: the registry keeps both nodes' IDs.
    {identifiers: [[matter deviceid_E6CE0CDD66449486-0000000000000014-MatterNodeDevice] [matter deviceid_E6CE0CDD66449486-0000000000000013-MatterNodeDevice] [matter serial_103597000014531A]], name: 'BILRESA dual button', name_by_user: null}
  ]}} | to json --raw
  [
    '#!/bin/sh'
    'case "$2" in'
    ("  cat*) echo '" + $registry + "' ;;")
    '  *) echo "$2" ;;'
    'esac'
  ] | str join "\n" | save ($bin | path join ssh)
  ^chmod +x ($bin | path join ssh)

  check (download-in $module $bin '') {
    files: {
      core_openthread_border_router.log: 'ha apps logs core_openthread_border_router --lines 10000'
      core_matter_server.log: 'ha apps logs core_matter_server --lines 50000'
      matter-nodes.json: [{node: 18, name: $switch} {node: 19, name: 'BILRESA dual button'} {node: 20, name: 'BILRESA dual button'}]
    }
    error: null
  } "ha download: the border router's and Matter Server's logs, named by slug, and the Matter devices' names"
  check (download-in $module $bin 'core_openthread_border_router --logs 5') {
    files: {core_openthread_border_router.log: 'ha apps logs core_openthread_border_router --lines 5'}
    error: null
  } "ha download <log> --logs: just that log, without the device names"
  check (download-in $module $bin 'host core_ssh') {
    files: {
      host.log: 'ha host logs --lines 10000'
      core_ssh.log: 'ha apps logs core_ssh --lines 10000'
    }
    error: null
  } "ha download <logs>: Home Assistant's own logs and other add-ons'"
  let unknown = download-in $module $bin 'core_openthread_border_router nope'
  check {files: $unknown.files, unknown: ($unknown.error | str contains 'Unknown log: nope')} {files: {}, unknown: true} "ha download: an unknown log downloads nothing"
} catch { |err|
  # Unexpected error: clean up, then report it as a failure.
  rm -rf $workdir
  print -e $err.rendered
  exit 2
}

rm -rf $workdir
print $"\n($env.TESTS_PASSED) passed, ($env.TESTS_FAILED) failed"
if $env.TESTS_FAILED > 0 { exit 1 }

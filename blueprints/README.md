# Room buttons and lights-off hours

Adaptive Lighting sets each light's brightness and color. Two blueprints build
on it:

- **BILRESA room lighting**
  ([blueprint](./automation/local/bilresa_room_lighting.yaml)): tap button 1
  to turn a room on and button 2 to turn it off. Hold button 1 for full
  brightness, and hold it again to resume Adaptive Lighting. Hold button 2 for
  night light.
- **Lights off policy**
  ([blueprint](./automation/local/lights_off_policy.yaml)): a list of lights,
  each with its off hours: when they start, the light turns off, and until they
  end, turning its room on skips it. It works for any light, whether or not it
  uses Adaptive Lighting.

## Set up

1. Set up the uploader. It reads a Home Assistant token from 1Password:
   1. Install the 1Password CLI with `brew install --cask 1password-cli` (it's
      in dotfiles'
      [brewfile.rb](https://github.com/maxburs/dotfiles/blob/master/brewfile.rb)).
      In the 1Password app, turn on
      **Settings → Developer → Integrate with 1Password CLI**.
   2. Create a long-lived access token: open your Home Assistant profile's
      [**Security** tab](https://my.home-assistant.io/redirect/profile_security),
      scroll to **Long-lived access tokens** near the bottom, and select
      **Create token**. Home Assistant shows the token only once.
   3. In 1Password, save it as an **API Credential** item named
      `Home Assistant (ha-yellow)`, with the token in the **credential** field.

   Then, from the repo root, run `nu blueprints/upload.nu`. The uploader
   copies the blueprint files to `/config/blueprints/` over SSH, using the
   `ha-yellow` alias from dotfiles'
   [ssh-config](https://github.com/maxburs/dotfiles/blob/master/ssh-config),
   then reloads all YAML configuration. It doesn't delete other blueprints. If
   the configuration is invalid, Home Assistant reports the error and reloads
   nothing.

   1Password asks you to approve the first upload in each terminal window,
   with Touch ID or your password. It asks again after 10 minutes without a
   1Password command in that window, or after 12 hours.
2. In **Settings → Automations & scenes → Blueprints**, create an automation
   from **Lights off policy**. Add a row for each light, then save:

   | Light | Off from | Off until |
   |---|---|---|
   | Shelf light | 18:00 | 07:00 |

   List individual lights rather than light groups: tapping button 1 still
   turns on a listed group's members.

3. For each room, create one automation from **BILRESA room lighting**. Select
   the room's remotes and, under **Lights off policy**, the automation from
   step 2. To use night light, also select the room's **Night lights**.

The hold finds a room's Adaptive Lighting profiles through their devices, so
assign each profile's device to the room of its lights, and keep each profile
within one room. In a room without a profile, the hold does nothing.

To change the lights or hours later, edit the list and save.

## Behavior

### Buttons

- **Tap button 1** to turn the room on, skipping lights in their off hours.
  **Tap button 2** to turn the whole room off.
- **Hold button 1** for **full brightness**: the room's lights go to 100% and
  neutral white (4000 K), and the lights in its Adaptive Lighting profiles stay
  *overridden* (Adaptive Lighting's "manual control"): Adaptive Lighting leaves
  each one alone until it turns off or you resume.
- If a room profile is off or a lit light is overridden, for example after full
  brightness or night light, holding button 1 **resumes** instead: with a
  Lights off policy, lights in their off hours turn off, even overridden ones,
  and Adaptive Lighting adjusts the remaining lit lights.
- **Hold button 2** for **night light**: the room's night lights go red at
  their lowest brightness and are overridden, like full brightness, and its
  other lights turn off. Lights that can't show color dim to their warmest
  white instead, just dim, or just turn on. Holding button 2 again sets night
  light again; without night lights selected, it does nothing. Tapping button
  1 turns the room on as usual but leaves the night lights as they are; to
  leave night light, resume or turn the room off.

Overrides end when Home Assistant restarts, since Adaptive Lighting doesn't
keep them.

### Off hours

- **When a light's off hours start**, it turns off if it's on, unless it's
  overridden.
- **During its off hours**, tapping button 1 skips the light, along with any
  Home Assistant light group in the room that contains it. Full brightness and
  night light still turn it on and override it, so it stays on, even past the
  next start of its off hours, until you turn it off or resume. Resuming during
  its off hours turns it off; resuming outside them clears the override, so it
  turns off when they next start. A light outside Adaptive Lighting, or in a
  profile that's off, can't be overridden, so it turns off when its off hours
  next start.
- **When its off hours end**, nothing turns on.

Off hours apply every day, can cross midnight, and are checked to the minute.
Equal **Off from** and **Off until** times mean all day. A light can have more
than one row. Editing the list doesn't turn anything off right away.

On their own, off hours only turn a light off as they start. If Home Assistant
is restarting or reloading automations then (`upload.nu` reloads them), the
light is offline, or the start falls in the hour skipped when daylight saving
time begins, the light stays on until something else turns it off.

Dashboard, voice, scenes and other direct commands bypass the policy. Hue rooms
and zones aren't checked for members, so if one is in the room, tapping button
1 turns it on, including any member in its off hours. Turning the Lights off
policy automation off pauses it: off hours don't start, tapping button 1 turns
the whole room on, and resuming turns nothing off.

## Use the policy from another automation

Another button or automation can turn a room on through the policy. Pass the
room's area ID, such as `living_room`, not its display name. Anything else
stops with an error and turns nothing on:

```yaml
- action: automation.trigger
  target:
    entity_id: automation.lights_off_policy  # use your automation's entity ID
  data:
    variables:
      room: living_room
```

To turn lights off instead, add `enforce: true` to `variables`. The policy then
turns off the room's lights that are in their off hours, even overridden ones,
and waits up to 5 seconds for them to report off. Resuming does this for its
room before Adaptive Lighting takes over, so Adaptive Lighting, which only
adjusts lights that are on, skips them.

## Development

From the repo root:

```sh
nix develop --command uv run --script blueprints/test_lighting.py
```

The repo's [flake](../flake.nix) provides `uv` and Python 3.14, pinned in
`flake.lock`, and stops `uv` from downloading another Python. Nix reads the
flake from Git, so commit or `git add` changes to `flake.nix` and `flake.lock`
first. To update the pins, run `nix flake update`.

The test script declares its Home Assistant version inline. Tests load the
blueprints in a temporary HA configuration, advance a simulated clock, change
Adaptive Lighting and button states, and check which commands reach the lights
and Adaptive Lighting. No SSH, HACS, credentials or hardware are used. To test
another Core version, change the dependency pin.

# /// script
# requires-python = ">=3.14.2,<3.15"
# dependencies = ["homeassistant==2026.11.3"]
# ///
"""Run from the repo root: `nix develop --command uv run --script blueprints/test_lighting.py`."""

import shutil
import tempfile
import unittest
from datetime import timedelta
from pathlib import Path
from unittest.mock import AsyncMock, patch

import homeassistant.util.dt as dt_util
import probatio
from homeassistant import bootstrap, config_entries, loader, setup
from homeassistant.const import EntityCategory
from homeassistant.core import HomeAssistant, callback
from homeassistant.helpers import area_registry, device_registry, entity_registry, event
from homeassistant.helpers import config_validation as cv
from homeassistant.helpers.entity import entity_sources

ROOT = Path(__file__).resolve().parent
ROOM = "living_room"
SHELF, CEILING, INDICATOR, GROUP = (
    "light.shelf",
    "light.ceiling",
    "light.indicator",
    "light.room_group",
)
LAMP, FLOOR = "light.color_lamp", "light.floor_lamp"  # only some tests add these
ORB = "light.bedroom_orb"
POLICY = "automation.lights_off"
PROFILE, OTHER_SWITCH = "switch.room_profile", "switch.room_adapt_brightness"
# HA appends a number when several remotes share a name, as with a second BILRESA.
REMOTE_BUTTON = "event.bilresa_dual_button_button_{}_3"
SECOND_REMOTE_BUTTON = "event.bilresa_dual_button_button_{}_4"
RANGES = [
    {"light": SHELF, "from": "18:00:00", "until": "07:00:00"},
    {
        "light": CEILING,
        "from": "18:01:00",
        "until": "18:02:00",
    },  # starts the very next minute
    {"light": ORB, "from": "18:00:00", "until": "07:00:00"},
]


class LightsOffPolicyTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        shutil.copytree(ROOT / "automation", Path(tmp.name, "blueprints", "automation"))
        h = self.hass = HomeAssistant(tmp.name)
        h.config.skip_pip = True
        loader.async_setup(h)
        h.config_entries = config_entries.ConfigEntries(h, {})
        self.assertTrue(await bootstrap.async_load_base_functionality(h))
        self.addAsyncCleanup(h.async_stop, force=True)

        # Use tomorrow so every simulated time is still ahead of HA's real timers.
        self.day = dt_util.start_of_local_day() + timedelta(days=1)
        self.clock = self.day.replace(hour=12)
        clock = patch.object(
            dt_util, "now", side_effect=lambda time_zone=None: self.clock
        )
        clock.start()
        self.addCleanup(clock.stop)

        for area in ("Living Room", "Bedroom"):
            area_registry.async_get(h).async_create(area)
        self.add_entity(SHELF)
        self.add_entity(ORB, area="bedroom")
        self.add_entity(CEILING)
        self.add_entity(INDICATOR, category=EntityCategory.CONFIG)
        await self.add_profile(PROFILE, OTHER_SWITCH)
        remotes = []
        for name, button_id in (
            ("BILRESA", REMOTE_BUTTON),
            ("BILRESA 2", SECOND_REMOTE_BUTTON),
        ):
            remote = await self.add_device("matter", name)
            remotes.append(remote.id)
            for button in (1, 2):
                self.add_entity(button_id.format(button), device=remote, area=None)
                h.states.async_set(
                    button_id.format(button), "2026-01-01T00:00:00+00:00"
                )

        # Service calls: to lights with their targets and data, to Adaptive Lighting with their
        # data, and the order of all of them.
        self.calls, self.light_data, self.al_calls, self.log = [], [], [], []
        self.report_delay = (
            0  # seconds before a light reports its new state, as Matter lights can take
        )

        @callback
        def light_action(call):
            self.calls.append(
                (
                    call.service,
                    call.data["entity_id"]
                    if "entity_id" in call.data
                    else call.data["area_id"],
                )
            )
            self.light_data.append(
                {
                    k: v
                    for k, v in call.data.items()
                    if k not in ("entity_id", "area_id")
                }
            )
            self.log.append(f"light.{call.service}")
            for lamp in call.data.get("entity_id", []):
                state = "on" if call.service == "turn_on" else "off"
                h.loop.call_later(self.report_delay, h.states.async_set, lamp, state)

        @callback
        def al_action(call):
            self.al_calls.append((f"{call.domain}.{call.service}", dict(call.data)))
            self.log.append(f"{call.domain}.{call.service}")

        for action in ("turn_on", "turn_off"):
            h.services.async_register(
                "light",
                action,
                light_action,
                cv.make_entity_service_schema({}, extra=probatio.ALLOW_EXTRA),
            )
        for domain, action in (
            ("adaptive_lighting", "set_manual_control"),
            ("switch", "turn_on"),
        ):
            h.services.async_register(domain, action, al_action)

        config = {
            "automation": [
                {
                    "id": "lights_off",
                    "alias": "Lights off",
                    "use_blueprint": {
                        "path": "local/lights_off_policy.yaml",
                        "input": {"ranges": RANGES},
                    },
                },
                {
                    "id": "room_button",
                    "alias": "Room button",
                    "use_blueprint": {
                        "path": "local/bilresa_room_lighting.yaml",
                        "input": {
                            "remote": remotes,
                            "room": ROOM,
                            "lights_off_policy": POLICY,
                            "night_lights": [SHELF, CEILING, LAMP],
                        },
                    },
                },
            ]
        }
        for domain in ("homeassistant", "automation"):
            self.assertTrue(await setup.async_setup_component(h, domain, config))
        await h.async_start()
        await h.async_block_till_done()
        for automation in (POLICY, "automation.room_button"):
            self.assertEqual(
                h.states.get(automation).state, "on", f"{automation} failed to load"
            )

    def add_entity(self, entity_id, *, category=None, device=None, area=ROOM):
        domain, object_id = entity_id.split(".")
        reg = entity_registry.async_get(self.hass)
        entry = reg.async_get_or_create(
            domain,
            "fixture",
            object_id,
            suggested_object_id=object_id,
            device_id=device.id if device else None,
            entity_category=category,
        )
        reg.async_update_entity(entry.entity_id, area_id=area)
        self.assertEqual(entry.entity_id, entity_id)
        if domain == "light":
            self.hass.states.async_set(entity_id, "on")

    async def add_device(self, domain, name, area=None):
        entry = config_entries.ConfigEntry(
            domain=domain,
            title=name,
            data={},
            options={},
            source="user",
            version=1,
            minor_version=1,
            unique_id=None,
            discovery_keys={},
            subentries_data=(),
        )
        with patch.object(
            config_entries.ConfigEntries, "async_setup", new_callable=AsyncMock
        ):
            await self.hass.config_entries.async_add(entry)
        devices = device_registry.async_get(self.hass)
        device = devices.async_get_or_create(
            config_entry_id=entry.entry_id, identifiers={(domain, name)}, name=name
        )
        return devices.async_update_device(device.id, area_id=area)

    async def add_profile(self, profile, other_switch):
        """Simulate an Adaptive Lighting profile device assigned to the room."""
        device = await self.add_device("adaptive_lighting", profile, area=ROOM)
        for entity_id in (profile, other_switch):
            self.add_entity(entity_id, device=device, area=None)
            entity_sources(self.hass)[entity_id] = {"domain": "adaptive_lighting"}
        self.hass.states.async_set(
            other_switch, "on"
        )  # like Adapt Brightness: no configuration
        self.set_profile(profile)

    def set_profile(self, profile=PROFILE, *, state="on", manual=()):
        """Set a profile's switch the way Adaptive Lighting does, with overrides only while on."""
        attrs = {"configuration": {}}
        if state == "on":
            attrs["manual_control"] = list(manual)
        self.hass.states.async_set(profile, state, attrs)

    async def at(self, hhmm, day=0):
        """Advance the clock and run HA's due time listeners, like its test helper does."""
        hour, minute = map(int, hhmm.split(":"))
        # HA offsets minute timers by a random fraction of a second.
        self.clock = (self.day + timedelta(days=day)).replace(
            hour=hour, minute=minute, second=1
        )
        utc = dt_util.as_utc(self.clock)
        with (
            patch.object(event, "time_tracker_utcnow", return_value=utc),
            patch.object(event, "time_tracker_timestamp", return_value=utc.timestamp()),
        ):
            for handle in list(self.hass.loop._scheduled):
                if (
                    isinstance(tracker := handle._callback, event._TrackPointUTCTime)
                    and not handle.cancelled()
                ):
                    handle.cancel()
                    tracker()
        await self.hass.async_block_till_done()

    def lights(self, service):
        return [
            light
            for called, lights in self.calls
            if called == service
            for light in lights
        ]

    async def request(self, **variables):
        await self.hass.services.async_call(
            "automation",
            "trigger",
            {"entity_id": POLICY, "variables": variables},
            blocking=True,
        )
        await self.hass.async_block_till_done()

    async def press(self, button, event_type="multi_press_1", remote=REMOTE_BUTTON):
        self.hass.states.async_set(
            remote.format(button),
            dt_util.utcnow().isoformat(),
            {"event_type": event_type},
        )
        await self.hass.async_block_till_done()

    async def hold(self, button=1):
        await self.press(button, "long_press")

    async def test_range_start_turns_off_listed_lights(self):
        await self.at("17:59")
        self.assertEqual(self.calls, [])
        await self.at("18:00")
        await self.at("18:01")
        self.assertEqual(
            self.calls, [("turn_off", [SHELF, ORB]), ("turn_off", [CEILING])]
        )
        await self.at("07:00", day=1)
        self.assertEqual(len(self.calls), 2)  # ending never wakes a bulb

    async def test_room_requests_skip_lights_in_their_off_hours(self):
        self.add_entity(GROUP)
        self.hass.states.async_set(GROUP, "on", {"entity_id": [SHELF, CEILING]})
        entity_sources(self.hass)[GROUP] = {"domain": "group"}
        await self.at("19:00")
        await self.request(room=ROOM)
        # The configuration light and the group holding the shelf stay off.
        self.assertEqual(self.calls, [("turn_on", [CEILING])])
        await self.at("02:00", day=1)
        await self.request(room=ROOM)
        self.assertEqual(
            self.calls[-1], ("turn_on", [CEILING])
        )  # the off hours cross midnight
        await self.at("07:00", day=1)
        await self.request(room=ROOM)
        self.assertEqual(self.calls[-1], ("turn_on", [CEILING, GROUP, SHELF]))

    async def test_overrides_only_spare_lights_when_their_off_hours_start(self):
        self.set_profile(manual=[SHELF])  # e.g. after full brightness
        await self.at("18:00")
        self.assertEqual(self.lights("turn_off"), [ORB])
        # Room requests still skip it, for example once it's off but kept its override.
        self.hass.states.async_set(SHELF, "off")
        await self.request(room=ROOM)
        self.assertNotIn(SHELF, self.lights("turn_on"))

    async def test_room_buttons_turn_the_room_on_through_the_policy_and_off_directly(
        self,
    ):
        await self.at("19:00")
        for button in (1, 2):
            await self.press(button)
        # Tapping button 1 also turns off the shelf, in its off hours.
        self.assertEqual(
            self.calls,
            [("turn_off", [SHELF]), ("turn_on", [CEILING]), ("turn_off", [ROOM])],
        )
        await self.hass.services.async_call(
            "automation", "turn_off", {"entity_id": POLICY}, blocking=True
        )
        await self.press(1, remote=SECOND_REMOTE_BUTTON)  # the room's other remote
        self.assertEqual(
            self.calls[-1], ("turn_on", [CEILING, SHELF])
        )  # a paused policy turns on the whole room

    async def test_missing_policy_turns_the_whole_room_on_and_reports_an_error(self):
        entity_registry.async_get(self.hass).async_update_entity(
            POLICY, new_entity_id="automation.renamed"
        )
        await self.hass.async_block_till_done()
        with self.assertLogs(
            "homeassistant.components.automation.room_button", "INFO"
        ) as logs:
            await self.press(1)
            await self.press(2)  # doesn't use the policy, so no error
        self.assertEqual(self.calls, [("turn_on", [ROOM]), ("turn_off", [ROOM])])
        errors = [line for line in logs.output if "Error script sequence" in line]
        self.assertEqual(len(errors), 1)
        self.assertIn("The selected Lights off policy automation is missing", errors[0])

    async def test_hold_sets_full_brightness_every_time(self):
        await self.hold()
        # Even with lit overrides, as after full brightness, or a paused profile.
        self.set_profile(manual=[SHELF, CEILING])
        await self.hold()
        self.set_profile(state="off")
        await self.hold()
        self.assertEqual(
            self.al_calls,
            [
                (
                    "adaptive_lighting.set_manual_control",
                    {"entity_id": [PROFILE], "manual_control": True},
                )
            ]
            * 3,
        )
        self.assertEqual(self.calls, [("turn_on", [ROOM])] * 3)
        self.assertEqual(
            self.light_data, [{"brightness_pct": 100, "color_temp_kelvin": 4000}] * 3
        )

    async def test_tap_button_1_resumes_a_paused_profile_or_overrides(self):
        await self.add_profile("switch.other_profile", "switch.other_adapt_brightness")
        # Even on a light that's off, as when it was already off for night light.
        self.set_profile(manual=[CEILING])
        self.hass.states.async_set(CEILING, "off")
        await self.press(1)
        # The other profile has no overrides, so it's left alone.
        self.assertEqual(
            self.al_calls,
            [
                (
                    "adaptive_lighting.set_manual_control",
                    {"entity_id": [PROFILE], "manual_control": False},
                )
            ],
        )
        # Before the room turns on, so Adaptive Lighting adjusts the ceiling as it turns on.
        self.assertEqual(
            self.log, ["adaptive_lighting.set_manual_control", "light.turn_on"]
        )
        self.set_profile(state="off")
        await self.press(1)
        self.assertEqual(
            self.al_calls[1:], [("switch.turn_on", {"entity_id": [PROFILE]})]
        )

    async def test_tap_button_1_turns_off_the_rooms_lights_in_their_off_hours(self):
        await self.at("19:00")
        self.set_profile(manual=[SHELF, CEILING])  # e.g. after full brightness
        self.report_delay = 0.05
        event.async_track_state_change_event(
            self.hass,
            [SHELF],
            callback(lambda e: self.log.append(f"{SHELF} {e.data['new_state'].state}")),
        )
        await self.press(1)
        # Even the overridden shelf. The orb is in another room, and the ceiling's off hours are over.
        self.assertEqual(self.calls, [("turn_off", [SHELF]), ("turn_on", [CEILING])])
        # Adaptive Lighting takes over only once the shelf reports off; it would turn back on a light
        # still reported as on.
        self.assertEqual(
            self.log,
            [
                "light.turn_off",
                f"{SHELF} off",
                "adaptive_lighting.set_manual_control",
                "light.turn_on",
            ],
        )
        await self.request(room="bedroom", enforce=True)
        self.assertEqual(self.calls[-1], ("turn_off", [ORB]))
        await self.hass.services.async_call(
            "automation", "turn_off", {"entity_id": POLICY}, blocking=True
        )
        self.hass.states.async_set(SHELF, "on")
        await self.press(1)
        # A paused policy turns nothing off.
        self.assertEqual(self.lights("turn_off"), [SHELF, ORB])

    async def test_hold_does_nothing_in_a_room_without_a_profile(self):
        devices = device_registry.async_get(self.hass)
        profile_device = (
            entity_registry.async_get(self.hass).async_get(PROFILE).device_id
        )
        devices.async_update_device(profile_device, area_id="bedroom")
        with self.assertLogs(
            "homeassistant.components.automation.room_button", "INFO"
        ) as logs:
            await self.hold()
        self.assertEqual((self.calls, self.al_calls), ([], []))
        self.assertIn(
            "Stop script sequence: No Adaptive Lighting profile in this room",
            "\n".join(logs.output),
        )

    async def test_hold_button_2_sets_night_light(self):
        self.hass.states.async_set(
            SHELF, "on", {"supported_color_modes": ["brightness"]}
        )
        self.hass.states.async_set(
            CEILING,
            "on",
            {"supported_color_modes": ["color_temp"], "min_color_temp_kelvin": 2700},
        )
        self.add_entity(LAMP)
        self.hass.states.async_set(
            LAMP, "off", {"supported_color_modes": ["color_temp", "xy"]}
        )
        self.add_entity(FLOOR)
        self.add_entity(GROUP)
        self.hass.states.async_set(GROUP, "on", {"entity_id": [CEILING, FLOOR]})
        entity_sources(self.hass)[GROUP] = {"domain": "group"}
        await self.hold(2)
        # Overridden first, so Adaptive Lighting leaves the night lights alone.
        self.assertEqual(self.log[0], "adaptive_lighting.set_manual_control")
        self.assertEqual(
            self.al_calls,
            [
                (
                    "adaptive_lighting.set_manual_control",
                    {"entity_id": [PROFILE], "manual_control": True},
                )
            ],
        )
        # Red where the light can show it, else its warmest white, else just dim. The group holding
        # the ceiling stays on, and the configuration light is left alone.
        self.assertEqual(
            self.calls,
            [
                ("turn_on", [SHELF]),
                ("turn_on", [CEILING]),
                ("turn_on", [LAMP]),
                ("turn_off", [FLOOR]),
            ],
        )
        self.assertEqual(
            self.light_data[:3],
            [
                {"brightness": 1},
                {"brightness": 1, "color_temp_kelvin": 2700},
                {"brightness": 1, "rgb_color": [255, 0, 0]},
            ],
        )

    async def test_invalid_request_turns_nothing_on(self):
        await self.request(room="nowhere")
        await self.request()
        self.assertEqual(self.calls, [])


if __name__ == "__main__":
    unittest.main()

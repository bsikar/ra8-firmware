//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `fw_os.input_buttons`: debouncer glitch rejection,
//! repeat-rate key-hold, left/right-hand page-turn remap, and multi-button
//! chords (screenshot, camera AF-lock, long-power shutdown, 10s force-reset).

const std = @import("std");
const os = @import("fw_os");

const PhysButton = os.PhysButton;
const ButtonInputProcessor = os.ButtonInputProcessor;
const InputAction = os.InputAction;
const maskOf = os.input_buttons.maskOf;

test "debounce rejects transient press and release glitches" {
    var proc = ButtonInputProcessor.init(.{ .debounce_ms = 25 });
    const m = maskOf(&.{.page_bottom});

    // 20ms bounce (< 25ms) then drop -> zero events.
    try std.testing.expectEqual(@as(usize, 0), proc.update(m, 10));
    try std.testing.expectEqual(@as(usize, 0), proc.update(m, 10));
    try std.testing.expectEqual(@as(usize, 0), proc.update(0, 10));
    try std.testing.expect(!proc.isPressed(.page_bottom));
    try std.testing.expectEqual(@as(usize, 0), proc.pendingCount());

    // Stable 30ms press -> emits exactly one press event.
    _ = proc.update(m, 15);
    try std.testing.expectEqual(@as(usize, 0), proc.pendingCount());
    _ = proc.update(m, 15);
    try std.testing.expect(proc.isPressed(.page_bottom));
    const press = proc.popAction().?;
    try std.testing.expect(press.eql(.{ .button = .{ .button = .page_next, .pressed = true } }));

    // Transient 15ms release glitch -> stays pressed, zero release event.
    _ = proc.update(0, 15);
    _ = proc.update(m, 10);
    try std.testing.expect(proc.isPressed(.page_bottom));
    try std.testing.expectEqual(@as(usize, 0), proc.pendingCount());

    // Stable 25ms release -> emits release event.
    _ = proc.update(0, 25);
    try std.testing.expect(!proc.isPressed(.page_bottom));
    const rel = proc.popAction().?;
    try std.testing.expect(rel.eql(.{ .button = .{ .button = .page_next, .pressed = false } }));
}

test "left and right hand page-turn remap with invert and volume-turns-pages" {
    var proc = ButtonInputProcessor.init(.{ .debounce_ms = 10, .handedness = .right_handed });

    // Right-handed default: bottom=next, top=prev.
    try std.testing.expectEqual(os.Button.page_prev, proc.remapButton(.page_top).?);
    try std.testing.expectEqual(os.Button.page_next, proc.remapButton(.page_bottom).?);
    try std.testing.expectEqual(os.Button.volume_up, proc.remapButton(.volume_up).?);

    // Switch to left-handed: top=next, bottom=prev.
    proc.setHandedness(.left_handed);
    try std.testing.expectEqual(os.Button.page_next, proc.remapButton(.page_top).?);
    try std.testing.expectEqual(os.Button.page_prev, proc.remapButton(.page_bottom).?);

    // Press physical top button in left-handed mode -> emits page_next.
    _ = proc.update(maskOf(&.{.page_top}), 10);
    const a1 = proc.popAction().?;
    try std.testing.expect(a1.eql(.{ .button = .{ .button = .page_next, .pressed = true } }));
    _ = proc.update(0, 10);
    _ = proc.popAction();

    // Invert flag flips back while left-handed, and volume_turns_pages follows handedness.
    proc.setInvertPageTurn(true);
    proc.setVolumeTurnsPages(true);
    try std.testing.expectEqual(os.Button.page_prev, proc.remapButton(.page_top).?);
    try std.testing.expectEqual(os.Button.page_next, proc.remapButton(.page_bottom).?);
    try std.testing.expectEqual(os.Button.page_prev, proc.remapButton(.volume_up).?);
    try std.testing.expectEqual(os.Button.page_next, proc.remapButton(.volume_down).?);
}

test "repeat-rate key-hold fires after repeat_delay and paces repeat_interval" {
    var proc = ButtonInputProcessor.init(.{
        .debounce_ms = 20,
        .repeat_delay_ms = 400,
        .repeat_interval_ms = 100,
    });
    const m = maskOf(&.{.volume_up});

    // Press accepted at 20ms.
    _ = proc.update(m, 20);
    const first = proc.popAction().?;
    try std.testing.expect(first.eql(.{ .button = .{ .button = .volume_up, .pressed = true } }));

    // Hold 350ms (< 400ms) -> no repeat yet.
    _ = proc.update(m, 350);
    try std.testing.expectEqual(@as(usize, 0), proc.pendingCount());

    // +50ms reaches 400ms -> first repeat fires.
    _ = proc.update(m, 50);
    const r1 = proc.popAction().?;
    try std.testing.expect(r1.eql(.{ .button_repeat = .volume_up }));
    try std.testing.expectEqual(os.Button.volume_up, r1.toButtonEvent().?.button);

    // +250ms -> fires 2 more repeats (at 500ms and 600ms), carrying 50ms remainder.
    _ = proc.update(m, 250);
    var buf: [8]InputAction = undefined;
    const n = proc.drainActions(&buf);
    try std.testing.expectEqual(@as(usize, 2), n);
    try std.testing.expect(buf[0].eql(.{ .button_repeat = .volume_up }));
    try std.testing.expect(buf[1].eql(.{ .button_repeat = .volume_up }));

    // +50ms completes the carried remainder -> 4th repeat.
    _ = proc.update(m, 50);
    try std.testing.expect(proc.popAction().?.eql(.{ .button_repeat = .volume_up }));

    // Non-repeatable button (home) emits long_press once instead of repeating.
    _ = proc.update(0, 20);
    _ = proc.popAction(); // volume_up release
    const home_m = maskOf(&.{.home});
    _ = proc.update(home_m, 20);
    try std.testing.expect(proc.popAction().?.eql(.{ .button = .{ .button = .home, .pressed = true, .long_press = false } }));
    _ = proc.update(home_m, 700);
    try std.testing.expect(proc.popAction().?.eql(.{ .button = .{ .button = .home, .pressed = true, .long_press = true } }));
    _ = proc.update(home_m, 700);
    try std.testing.expectEqual(@as(usize, 0), proc.pendingCount());
}

test "power+vol_down screenshot chord suppresses sleep and volume blip" {
    var proc = ButtonInputProcessor.init(.{
        .debounce_ms = 20,
        .chord_hold_ms = 250,
    });
    const pwr = maskOf(&.{.power});
    const chord = maskOf(&.{ .power, .volume_down });

    // Press power first, then add volume_down -> zero premature volume_down blip.
    _ = proc.update(pwr, 20);
    _ = proc.update(chord, 20);
    try std.testing.expectEqual(@as(usize, 0), proc.pendingCount());

    // Hold chord for 250ms -> emits screenshot chord once.
    _ = proc.update(chord, 250);
    const act = proc.popAction().?;
    try std.testing.expect(act.eql(.{ .chord = .screenshot }));

    // Continuing to hold does not duplicate screenshot.
    _ = proc.update(chord, 500);
    try std.testing.expectEqual(@as(usize, 0), proc.pendingCount());

    // Releasing both buttons must NOT trigger power_short_sleep or volume_down release.
    _ = proc.update(0, 20);
    try std.testing.expectEqual(@as(usize, 0), proc.pendingCount());
}

test "two-stage camera shutter half-press AF-lock and full capture" {
    var proc = ButtonInputProcessor.init(.{
        .debounce_ms = 15,
        .af_lock_hold_ms = 40,
    });
    const half = maskOf(&.{.shutter_half});
    const full = maskOf(&.{ .shutter_half, .shutter_full });

    // Half-press debounces then holds 40ms -> AF lock engaged.
    _ = proc.update(half, 15);
    try std.testing.expect(!proc.isAfLocked());
    _ = proc.update(half, 40);
    try std.testing.expect(proc.isAfLocked());
    try std.testing.expect(proc.popAction().?.eql(.{ .chord = .camera_af_lock }));

    // Press through to full shutter -> emits logical shutter button press.
    _ = proc.update(full, 15);
    try std.testing.expect(proc.popAction().?.eql(.{ .button = .{ .button = .shutter, .pressed = true } }));

    // Release back to half-press -> shutter release, AF stays locked.
    _ = proc.update(half, 15);
    try std.testing.expect(proc.isAfLocked());
    try std.testing.expect(proc.popAction().?.eql(.{ .button = .{ .button = .shutter, .pressed = false } }));

    // Full release -> emits camera_af_release and clears AF lock.
    _ = proc.update(0, 15);
    try std.testing.expect(!proc.isAfLocked());
    try std.testing.expect(proc.popAction().?.eql(.{ .chord = .camera_af_release }));
}

test "power short sleep, 3s long shutdown, 10s force reset, and both-pages refresh" {
    var proc = ButtonInputProcessor.init(.{
        .debounce_ms = 20,
        .long_power_ms = 3_000,
        .force_reset_ms = 10_000,
        .chord_hold_ms = 200,
    });
    const pwr = maskOf(&.{.power});

    // Short press (300ms) + release -> power_short_sleep.
    _ = proc.update(pwr, 20);
    _ = proc.update(pwr, 300);
    try std.testing.expectEqual(@as(usize, 0), proc.pendingCount());
    _ = proc.update(0, 20);
    try std.testing.expect(proc.popAction().?.eql(.{ .chord = .power_short_sleep }));

    // Sustained hold -> 3s emits power_long_shutdown, 10s emits force_reset.
    _ = proc.update(pwr, 20);
    _ = proc.update(pwr, 2_999);
    try std.testing.expectEqual(@as(usize, 0), proc.pendingCount());
    _ = proc.update(pwr, 1);
    try std.testing.expect(proc.popAction().?.eql(.{ .chord = .power_long_shutdown }));

    _ = proc.update(pwr, 6_999);
    try std.testing.expectEqual(@as(usize, 0), proc.pendingCount());
    _ = proc.update(pwr, 1);
    try std.testing.expect(proc.popAction().?.eql(.{ .chord = .force_reset }));
    try std.testing.expectEqual(@as(u32, 10_000), proc.holdDurationMs(.power));

    // Releasing after force_reset must NOT emit power_short_sleep.
    _ = proc.update(0, 20);
    try std.testing.expectEqual(@as(usize, 0), proc.pendingCount());

    // Both page buttons held -> page_both_refresh chord.
    const both = maskOf(&.{ .page_top, .page_bottom });
    _ = proc.update(both, 20);
    _ = proc.update(both, 200);
    try std.testing.expect(proc.popAction().?.eql(.{ .chord = .page_both_refresh }));
    _ = proc.update(0, 20);
    try std.testing.expectEqual(@as(usize, 0), proc.pendingCount());
}

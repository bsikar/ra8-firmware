//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap hardware button debouncer, repeat-rate key-hold generator,
//! left/right-hand page-turn remapper, and multi-button chord detector
//! (`power+vol_down` screenshot, `shutter_half` camera AF-lock, long-power
//! shutdown, 10s force-reset, and optional both-pages GC16 refresh).

const std = @import("std");
const types = @import("types.zig");

const Button = types.Button;
const ButtonEvent = types.ButtonEvent;

/// Fixed event queue capacity (zero heap allocation).
pub const ACTION_QUEUE_CAPACITY: usize = 32;

/// Maximum auto-repeat ticks emitted for one button during a single `update()`.
pub const MAX_REPEATS_PER_TICK: usize = 8;

/// Physical hardware switch inputs (bit index into raw `u16` GPIO mask).
pub const PhysButton = enum(u4) {
    page_top = 0,
    page_bottom = 1,
    volume_up = 2,
    volume_down = 3,
    home = 4,
    back = 5,
    power = 6,
    play_pause = 7,
    shutter_half = 8,
    shutter_full = 9,

    pub const COUNT: usize = 10;

    pub fn mask(self: PhysButton) u16 {
        return @as(u16, 1) << @backingInt(self);
    }

    pub fn fromIndex(idx: usize) ?PhysButton {
        return switch (idx) {
            0 => .page_top,
            1 => .page_bottom,
            2 => .volume_up,
            3 => .volume_down,
            4 => .home,
            5 => .back,
            6 => .power,
            7 => .play_pause,
            8 => .shutter_half,
            9 => .shutter_full,
            else => null,
        };
    }
};

/// Combine a slice of physical buttons into a raw active-high `u16` bitmask.
pub fn maskOf(buttons: []const PhysButton) u16 {
    var m: u16 = 0;
    for (buttons) |b| m |= b.mask();
    return m;
}

/// Default bitmask of buttons eligible for key-hold auto-repeat.
pub const DEFAULT_REPEAT_MASK: u16 =
    (@as(u16, 1) << @backingInt(PhysButton.page_top)) |
    (@as(u16, 1) << @backingInt(PhysButton.page_bottom)) |
    (@as(u16, 1) << @backingInt(PhysButton.volume_up)) |
    (@as(u16, 1) << @backingInt(PhysButton.volume_down));

/// Ergonomic grip handedness controlling top/bottom page-turn button remap.
pub const Handedness = enum(u8) {
    /// Right-hand grip: bottom button advances (`page_next`), top goes back (`page_prev`).
    right_handed = 0,
    /// Left-hand grip (180-deg flip): top button advances (`page_next`), bottom goes back (`page_prev`).
    left_handed = 1,
};

/// System-level chords and dedicated hardware gestures.
pub const SystemChord = enum(u8) {
    /// `power + volume_down` held together -> capture framebuffer screenshot.
    screenshot = 0,
    /// Two-stage camera shutter half-press held -> engage AF/AE lock.
    camera_af_lock = 1,
    /// Two-stage camera shutter half-press released after lock -> release AF/AE lock.
    camera_af_release = 2,
    /// Short `power` press-and-release without chord -> toggle sleep/screensaver.
    power_short_sleep = 3,
    /// Sustained `power` hold (default 3s) -> clean OS shutdown prompt/sequence.
    power_long_shutdown = 4,
    /// Emergency sustained `power` hold (default 10s) -> unconditional force reset.
    force_reset = 5,
    /// Both physical page-turn buttons held together -> manual GC16 full refresh.
    page_both_refresh = 6,
};

/// Output action emitted by `ButtonInputProcessor`.
pub const InputAction = union(enum) {
    /// Logical press or release event compatible with `Os.pushButton`.
    button: ButtonEvent,
    /// Auto-repeat tick while a repeatable key is held past `repeat_delay_ms`.
    button_repeat: Button,
    /// Multi-button chord or power/shutter gesture.
    chord: SystemChord,

    /// Convert standard button and repeat actions into a `ButtonEvent` for apps.
    pub fn toButtonEvent(self: InputAction) ?ButtonEvent {
        return switch (self) {
            .button => |ev| ev,
            .button_repeat => |b| .{ .button = b, .pressed = true, .long_press = false },
            .chord => null,
        };
    }

    pub fn eql(self: InputAction, other: InputAction) bool {
        return std.meta.eql(self, other);
    }
};

/// Debounce, repeat-rate, handedness, and chord timing configuration.
pub const DebounceConfig = struct {
    /// Symmetric stability window (ms) required before a raw edge is accepted.
    debounce_ms: u16 = 25,
    /// Hold duration (ms) before key auto-repeat begins.
    repeat_delay_ms: u16 = 450,
    /// Period (ms) between consecutive repeat events while held.
    repeat_interval_ms: u16 = 120,
    /// Hold duration (ms) for non-repeating button `long_press` events.
    long_press_ms: u16 = 650,
    /// Simultaneous hold duration (ms) for `power+vol_down` and both-page chords.
    chord_hold_ms: u16 = 250,
    /// Hold duration (ms) on `shutter_half` before asserting `camera_af_lock`.
    af_lock_hold_ms: u16 = 40,
    /// Sustained `power` hold (ms) triggering `power_long_shutdown`.
    long_power_ms: u32 = 3_000,
    /// Sustained `power` hold (ms) triggering unconditional `force_reset`.
    force_reset_ms: u32 = 10_000,
    /// Grip handedness for page-turn remapping.
    handedness: Handedness = .right_handed,
    /// User override inverting the top/bottom page-turn mapping.
    invert_page_turn: bool = false,
    /// When true, `volume_up`/`volume_down` remap to page turns (honoring handedness).
    volume_turns_pages: bool = false,
    /// When true, holding both `page_top + page_bottom` emits `page_both_refresh`.
    enable_both_pages_refresh: bool = true,
    /// Bitmask of `PhysButton` lines allowed to auto-repeat while held.
    repeat_mask: u16 = DEFAULT_REPEAT_MASK,
};

const ButtonChannelState = struct {
    debounced: bool = false,
    debounce_elapsed_ms: u32 = 0,
    hold_ms: u32 = 0,
    repeat_accum_ms: u32 = 0,
    repeating: bool = false,
    long_press_emitted: bool = false,
    press_emitted: bool = false,
    chord_consumed: bool = false,
    shutdown_emitted: bool = false,
    force_reset_emitted: bool = false,
};

/// Zero-heap stateful hardware button debouncer, remapper, and chord engine.
pub const ButtonInputProcessor = struct {
    config: DebounceConfig = .{},
    channels: [PhysButton.COUNT]ButtonChannelState = @splat(.{}),

    screenshot_chord_ms: u32 = 0,
    screenshot_fired: bool = false,
    page_chord_ms: u32 = 0,
    page_chord_fired: bool = false,
    af_locked: bool = false,

    queue: [ACTION_QUEUE_CAPACITY]InputAction = undefined,
    q_head: usize = 0,
    q_count: usize = 0,
    dropped_events: u32 = 0,

    pub fn init(cfg: DebounceConfig) ButtonInputProcessor {
        return .{ .config = cfg };
    }

    pub fn reset(self: *ButtonInputProcessor) void {
        const cfg = self.config;
        self.* = init(cfg);
    }

    pub fn setHandedness(self: *ButtonInputProcessor, handedness: Handedness) void {
        self.config.handedness = handedness;
    }

    pub fn setInvertPageTurn(self: *ButtonInputProcessor, invert: bool) void {
        self.config.invert_page_turn = invert;
    }

    pub fn setVolumeTurnsPages(self: *ButtonInputProcessor, enabled: bool) void {
        self.config.volume_turns_pages = enabled;
    }

    /// Map a physical button to its logical `fw_os.Button` under the active
    /// handedness and inversion settings. Returns `null` for `shutter_half`.
    pub fn remapButton(self: *const ButtonInputProcessor, phys: PhysButton) ?Button {
        const swap_pages = (self.config.handedness == .left_handed) != self.config.invert_page_turn;
        return switch (phys) {
            .page_top => if (swap_pages) .page_next else .page_prev,
            .page_bottom => if (swap_pages) .page_prev else .page_next,
            .volume_up => if (self.config.volume_turns_pages)
                (if (swap_pages) .page_next else .page_prev)
            else
                .volume_up,
            .volume_down => if (self.config.volume_turns_pages)
                (if (swap_pages) .page_prev else .page_next)
            else
                .volume_down,
            .home => .home,
            .back => .back,
            .power => .power,
            .play_pause => .play_pause,
            .shutter_half => null,
            .shutter_full => .shutter,
        };
    }

    /// Return current debounced active-high bitmask across all physical buttons.
    pub fn debouncedMask(self: *const ButtonInputProcessor) u16 {
        var m: u16 = 0;
        for (0..PhysButton.COUNT) |i| {
            if (self.channels[i].debounced) {
                m |= (@as(u16, 1) << @intCast(i));
            }
        }
        return m;
    }

    pub fn isPressed(self: *const ButtonInputProcessor, btn: PhysButton) bool {
        return self.channels[@backingInt(btn)].debounced;
    }

    pub fn holdDurationMs(self: *const ButtonInputProcessor, btn: PhysButton) u32 {
        return self.channels[@backingInt(btn)].hold_ms;
    }

    pub fn isAfLocked(self: *const ButtonInputProcessor) bool {
        return self.af_locked;
    }

    pub fn pendingCount(self: *const ButtonInputProcessor) usize {
        return self.q_count;
    }

    pub fn droppedEvents(self: *const ButtonInputProcessor) u32 {
        return self.dropped_events;
    }

    /// Pop the oldest queued `InputAction`, or `null` if empty.
    pub fn popAction(self: *ButtonInputProcessor) ?InputAction {
        if (self.q_count == 0) return null;
        const item = self.queue[self.q_head];
        self.q_head = (self.q_head + 1) % ACTION_QUEUE_CAPACITY;
        self.q_count -= 1;
        return item;
    }

    /// Drain queued actions into `out`, returning the number of items copied.
    pub fn drainActions(self: *ButtonInputProcessor, out: []InputAction) usize {
        var n: usize = 0;
        while (n < out.len) {
            const act = self.popAction() orelse break;
            out[n] = act;
            n += 1;
        }
        return n;
    }

    /// Sample active-high `raw_mask` after `dt_ms` milliseconds and emit any
    /// newly debounced edges, chords, long-presses, or repeat ticks.
    /// Returns the number of actions appended during this call.
    pub fn update(self: *ButtonInputProcessor, raw_mask: u16, dt_ms: u32) usize {
        const before_total = self.q_count;
        var just_rose: [PhysButton.COUNT]bool = @splat(false);

        // Phase 1: Per-channel symmetric debouncer & edge handling.
        for (0..PhysButton.COUNT) |i| {
            const phys = PhysButton.fromIndex(i) orelse continue;
            const raw_pressed = (raw_mask & phys.mask()) != 0;
            const ch = &self.channels[i];

            if (raw_pressed == ch.debounced) {
                ch.debounce_elapsed_ms = 0;
                continue;
            }

            ch.debounce_elapsed_ms = ch.debounce_elapsed_ms +| dt_ms;
            if (ch.debounce_elapsed_ms < self.config.debounce_ms) {
                continue;
            }

            ch.debounced = raw_pressed;
            ch.debounce_elapsed_ms = 0;

            if (raw_pressed) {
                just_rose[i] = true;
                ch.hold_ms = 0;
                ch.repeat_accum_ms = 0;
                ch.repeating = false;
                ch.long_press_emitted = false;
                ch.press_emitted = false;
                ch.chord_consumed = false;
                ch.shutdown_emitted = false;
                ch.force_reset_emitted = false;
            } else {
                self.handleRelease(phys);
            }
        }

        // Phase 2: Emit immediate press edges (suppressing chord-participating secondary keys).
        for (0..PhysButton.COUNT) |i| {
            if (!just_rose[i]) continue;
            const phys = PhysButton.fromIndex(i) orelse continue;
            self.handlePress(phys);
        }

        // Phase 3: Advance hold timers for buttons held prior to this tick.
        for (0..PhysButton.COUNT) |i| {
            if (self.channels[i].debounced and !just_rose[i]) {
                self.channels[i].hold_ms = self.channels[i].hold_ms +| dt_ms;
            }
        }

        // Phase 4: Evaluate chords, AF-lock, long-power shutdown, and 10s force reset.
        self.evaluateChords(dt_ms, &just_rose);

        // Phase 5: Auto-repeat & single-button long-press for held keys.
        self.evaluateRepeatsAndLongPress(dt_ms, &just_rose);

        if (self.q_count >= before_total) return self.q_count - before_total;
        return 0;
    }

    fn handlePress(self: *ButtonInputProcessor, phys: PhysButton) void {
        const ch = &self.channels[@backingInt(phys)];
        switch (phys) {
            .power, .shutter_half => return,
            .volume_down => {
                // Suppress volume blip when power is already held for screenshot chord.
                if (self.channels[@backingInt(PhysButton.power)].debounced) return;
            },
            .page_top => {
                if (self.config.enable_both_pages_refresh and
                    self.channels[@backingInt(PhysButton.page_bottom)].debounced)
                {
                    return;
                }
            },
            .page_bottom => {
                if (self.config.enable_both_pages_refresh and
                    self.channels[@backingInt(PhysButton.page_top)].debounced)
                {
                    return;
                }
            },
            else => {},
        }

        const logical = self.remapButton(phys) orelse return;
        ch.press_emitted = true;
        self.pushAction(.{
            .button = .{
                .button = logical,
                .pressed = true,
                .long_press = false,
            },
        });
    }

    fn handleRelease(self: *ButtonInputProcessor, phys: PhysButton) void {
        const ch = &self.channels[@backingInt(phys)];
        switch (phys) {
            .power => {
                if (!ch.chord_consumed and !ch.shutdown_emitted and !ch.force_reset_emitted) {
                    self.pushAction(.{ .chord = .power_short_sleep });
                }
            },
            .shutter_half => {
                if (self.af_locked) {
                    self.af_locked = false;
                    self.pushAction(.{ .chord = .camera_af_release });
                }
            },
            else => {
                if (!ch.chord_consumed and ch.press_emitted) {
                    if (self.remapButton(phys)) |logical| {
                        self.pushAction(.{
                            .button = .{
                                .button = logical,
                                .pressed = false,
                                .long_press = ch.long_press_emitted,
                            },
                        });
                    }
                }
            },
        }

        ch.hold_ms = 0;
        ch.repeat_accum_ms = 0;
        ch.repeating = false;
        ch.long_press_emitted = false;
        ch.press_emitted = false;
        ch.chord_consumed = false;
        ch.shutdown_emitted = false;
        ch.force_reset_emitted = false;
    }

    fn evaluateChords(
        self: *ButtonInputProcessor,
        dt_ms: u32,
        just_rose: *const [PhysButton.COUNT]bool,
    ) void {
        const pwr_idx = @backingInt(PhysButton.power);
        const vd_idx = @backingInt(PhysButton.volume_down);
        const pt_idx = @backingInt(PhysButton.page_top);
        const pb_idx = @backingInt(PhysButton.page_bottom);
        const sh_idx = @backingInt(PhysButton.shutter_half);

        // 1. `power + volume_down` -> screenshot chord.
        if (self.channels[pwr_idx].debounced and self.channels[vd_idx].debounced) {
            if (!just_rose[pwr_idx] and !just_rose[vd_idx]) {
                self.screenshot_chord_ms = self.screenshot_chord_ms +| dt_ms;
            }
            if (!self.screenshot_fired and self.screenshot_chord_ms >= self.config.chord_hold_ms) {
                self.screenshot_fired = true;
                self.channels[pwr_idx].chord_consumed = true;
                self.channels[vd_idx].chord_consumed = true;
                self.pushAction(.{ .chord = .screenshot });
            }
        } else {
            self.screenshot_chord_ms = 0;
            self.screenshot_fired = false;
        }

        // 2. `page_top + page_bottom` -> manual full GC16 refresh chord.
        if (self.config.enable_both_pages_refresh and
            self.channels[pt_idx].debounced and
            self.channels[pb_idx].debounced)
        {
            if (!just_rose[pt_idx] and !just_rose[pb_idx]) {
                self.page_chord_ms = self.page_chord_ms +| dt_ms;
            }
            if (!self.page_chord_fired and self.page_chord_ms >= self.config.chord_hold_ms) {
                self.page_chord_fired = true;
                self.channels[pt_idx].chord_consumed = true;
                self.channels[pb_idx].chord_consumed = true;
                self.pushAction(.{ .chord = .page_both_refresh });
            }
        } else {
            self.page_chord_ms = 0;
            self.page_chord_fired = false;
        }

        // 3. `shutter_half` -> camera AF-lock.
        if (self.channels[sh_idx].debounced and !self.af_locked) {
            if (self.channels[sh_idx].hold_ms >= self.config.af_lock_hold_ms) {
                self.af_locked = true;
                self.pushAction(.{ .chord = .camera_af_lock });
            }
        }

        // 4. `power` sustained holds -> 3s shutdown and unconditional 10s force-reset.
        const pwr = &self.channels[pwr_idx];
        if (pwr.debounced) {
            if (!pwr.chord_consumed and
                !pwr.shutdown_emitted and
                !self.channels[vd_idx].debounced and
                self.config.long_power_ms > 0 and
                pwr.hold_ms >= self.config.long_power_ms)
            {
                pwr.shutdown_emitted = true;
                self.pushAction(.{ .chord = .power_long_shutdown });
            }

            if (!pwr.force_reset_emitted and
                self.config.force_reset_ms > 0 and
                pwr.hold_ms >= self.config.force_reset_ms)
            {
                pwr.force_reset_emitted = true;
                self.pushAction(.{ .chord = .force_reset });
            }
        }
    }

    fn evaluateRepeatsAndLongPress(
        self: *ButtonInputProcessor,
        dt_ms: u32,
        just_rose: *const [PhysButton.COUNT]bool,
    ) void {
        const pwr_held = self.channels[@backingInt(PhysButton.power)].debounced;
        const both_pages_held = self.config.enable_both_pages_refresh and
            self.channels[@backingInt(PhysButton.page_top)].debounced and
            self.channels[@backingInt(PhysButton.page_bottom)].debounced;

        for (0..PhysButton.COUNT) |i| {
            const phys = PhysButton.fromIndex(i) orelse continue;
            if (phys == .power or phys == .shutter_half or phys == .shutter_full) continue;

            const ch = &self.channels[i];
            if (!ch.debounced or ch.chord_consumed or just_rose[i]) continue;
            if (phys == .volume_down and pwr_held) continue;
            if ((phys == .page_top or phys == .page_bottom) and both_pages_held) continue;

            const logical = self.remapButton(phys) orelse continue;
            const repeatable = (self.config.repeat_mask & phys.mask()) != 0 and
                self.config.repeat_interval_ms > 0;

            if (repeatable) {
                if (!ch.repeating) {
                    if (ch.hold_ms >= self.config.repeat_delay_ms) {
                        ch.repeating = true;
                        ch.repeat_accum_ms = ch.hold_ms - self.config.repeat_delay_ms;
                        self.pushAction(.{ .button_repeat = logical });
                    } else {
                        continue;
                    }
                } else {
                    ch.repeat_accum_ms = ch.repeat_accum_ms +| dt_ms;
                }

                var emitted: usize = 0;
                while (ch.repeat_accum_ms >= self.config.repeat_interval_ms and emitted < MAX_REPEATS_PER_TICK) {
                    ch.repeat_accum_ms -= self.config.repeat_interval_ms;
                    self.pushAction(.{ .button_repeat = logical });
                    emitted += 1;
                }
            } else {
                if (!ch.long_press_emitted and
                    self.config.long_press_ms > 0 and
                    ch.hold_ms >= self.config.long_press_ms)
                {
                    ch.long_press_emitted = true;
                    self.pushAction(.{
                        .button = .{
                            .button = logical,
                            .pressed = true,
                            .long_press = true,
                        },
                    });
                }
            }
        }
    }

    fn pushAction(self: *ButtonInputProcessor, action: InputAction) void {
        if (self.q_count >= ACTION_QUEUE_CAPACITY) {
            self.dropped_events +|= 1;
            return;
        }
        const tail = (self.q_head + self.q_count) % ACTION_QUEUE_CAPACITY;
        self.queue[tail] = action;
        self.q_count += 1;
    }
};

test "ButtonInputProcessor handles extreme dt_ms and full action queue without overflow" {
    var proc = ButtonInputProcessor.init(.{ .debounce_ms = 20, .repeat_delay_ms = 100, .repeat_interval_ms = 50 });
    _ = proc.update(PhysButton.page_bottom.mask(), std.math.maxInt(u32));
    for (0..20) |_| {
        _ = proc.update(PhysButton.page_bottom.mask(), std.math.maxInt(u32));
    }
    try std.testing.expect(proc.pendingCount() <= ACTION_QUEUE_CAPACITY);
    try std.testing.expect(proc.droppedEvents() > 0);
}

const os = @import("fw_os.zig");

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

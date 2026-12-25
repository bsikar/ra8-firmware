//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end functional tests for all 4 freestanding SDK sample apps
//! (Calculator, 2048, Pomodoro, Hex Viewer) executed through `VersionedDispatcher`
//! with a simulated framebuffer, touch event queue, clock, LED, and sandboxed
//! filesystem (`RA8FW-1807`).

const std = @import("std");
const sdk = @import("fw_app_sdk");
const rt = @import("app_runtime");

const api = rt.api;
const sabi = rt.syscall_abi;

const SimFile = struct {
    used: bool = false,
    path_buf: [128]u8 = @splat(0),
    path_len: usize = 0,
    data: [1024]u8 = @splat(0),
    len: usize = 0,

    fn path(self: *const SimFile) []const u8 {
        return self.path_buf[0..self.path_len];
    }
};

const OpenHandle = struct {
    used: bool = false,
    file_idx: usize = 0,
    pos: usize = 0,
};

const SimHostState = struct {
    now_ms: u32 = 1000,
    draw_rect_count: u32 = 0,
    led_state: [4]bool = @splat(false),
    touch_q: [16]api.abi.TouchEvent = @splat(.{}),
    touch_head: usize = 0,
    touch_tail: usize = 0,
    files: [8]SimFile = @splat(.{}),
    handles: [8]OpenHandle = @splat(.{}),
    app_id: []const u8 = "com.ra8.test",
    caps: u64 = rt.package_v3.CapMask.known,

    fn reset(self: *SimHostState, app_id: []const u8, caps: u64) void {
        self.* = .{ .app_id = app_id, .caps = caps };
    }

    fn pushTouch(self: *SimHostState, ev: api.abi.TouchEvent) void {
        self.touch_q[self.touch_tail % self.touch_q.len] = ev;
        self.touch_tail += 1;
    }

    fn pushTap(self: *SimHostState, x: u16, y: u16) void {
        self.pushTouch(.{ .kind = .press, .x = x, .y = y });
        self.pushTouch(.{ .kind = .release, .x = x, .y = y });
    }

    fn pushSwipe(self: *SimHostState, x0: u16, y0: u16, x1: u16, y1: u16) void {
        self.pushTouch(.{ .kind = .press, .x = x0, .y = y0 });
        self.pushTouch(.{ .kind = .release, .x = x1, .y = y1 });
    }

    fn seedFile(self: *SimHostState, full_path: []const u8, content: []const u8) void {
        for (&self.files) |*f| {
            if (!f.used) {
                f.used = true;
                @memcpy(f.path_buf[0..full_path.len], full_path);
                f.path_len = full_path.len;
                @memcpy(f.data[0..content.len], content);
                f.len = content.len;
                return;
            }
        }
    }

    fn exitFn(_: *anyopaque, _: *const api.kernel.Caller, _: u32) void {}

    fn ticksFn(ctx: *anyopaque, _: *const api.kernel.Caller) u32 {
        const self: *SimHostState = @ptrCast(@alignCast(ctx));
        return self.now_ms;
    }

    fn sleepFn(ctx: *anyopaque, _: *const api.kernel.Caller, ms: u32) void {
        const self: *SimHostState = @ptrCast(@alignCast(ctx));
        self.now_ms +%= ms;
    }

    fn screenFn(_: *anyopaque, _: *const api.kernel.Caller) api.abi.ScreenInfo {
        return .{ .width = 320, .height = 240, .bytes_per_pixel = 4 };
    }

    fn fillFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: api.abi.Rect, _: u32) api.abi.Status {
        const self: *SimHostState = @ptrCast(@alignCast(ctx));
        self.draw_rect_count += 1;
        return .ok;
    }

    fn blitFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: api.abi.Rect, _: []const u8) api.abi.Status {
        const self: *SimHostState = @ptrCast(@alignCast(ctx));
        self.draw_rect_count += 1;
        return .ok;
    }

    fn openFn(ctx: *anyopaque, _: *const api.kernel.Caller, path: []const u8, flags: u32, handle_out: *u32) api.abi.Status {
        const self: *SimHostState = @ptrCast(@alignCast(ctx));
        var found: ?usize = null;
        for (&self.files, 0..) |*f, idx| {
            if (f.used and std.mem.eql(u8, f.path(), path)) {
                found = idx;
                break;
            }
        }
        if (found == null) {
            if ((flags & api.abi.OpenFlag.create) == 0) return .not_found;
            for (&self.files, 0..) |*f, idx| {
                if (!f.used) {
                    f.used = true;
                    @memcpy(f.path_buf[0..path.len], path);
                    f.path_len = path.len;
                    f.len = 0;
                    found = idx;
                    break;
                }
            }
        } else if ((flags & api.abi.OpenFlag.create) != 0) {
            self.files[found.?].len = 0;
        }
        const fidx = found orelse return .no_resource;
        for (&self.handles, 0..) |*h, hidx| {
            if (!h.used) {
                h.* = .{ .used = true, .file_idx = fidx, .pos = 0 };
                handle_out.* = @intCast(hidx + 1);
                return .ok;
            }
        }
        return .no_resource;
    }

    fn readFn(ctx: *anyopaque, _: *const api.kernel.Caller, h: u32, buf: []u8, done: *u32) api.abi.Status {
        const self: *SimHostState = @ptrCast(@alignCast(ctx));
        if (h == 0 or h > self.handles.len or !self.handles[h - 1].used) return .not_found;
        const oh = &self.handles[h - 1];
        const f = &self.files[oh.file_idx];
        const avail = f.len -| oh.pos;
        const n = @min(avail, buf.len);
        @memcpy(buf[0..n], f.data[oh.pos..][0..n]);
        oh.pos += n;
        done.* = @intCast(n);
        return .ok;
    }

    fn writeFn(ctx: *anyopaque, _: *const api.kernel.Caller, h: u32, bytes: []const u8, done: *u32) api.abi.Status {
        const self: *SimHostState = @ptrCast(@alignCast(ctx));
        if (h == 0 or h > self.handles.len or !self.handles[h - 1].used) return .not_found;
        const oh = &self.handles[h - 1];
        const f = &self.files[oh.file_idx];
        const cap = f.data.len -| oh.pos;
        const n = @min(cap, bytes.len);
        @memcpy(f.data[oh.pos..][0..n], bytes[0..n]);
        oh.pos += n;
        if (oh.pos > f.len) f.len = oh.pos;
        done.* = @intCast(n);
        return .ok;
    }

    fn closeFn(ctx: *anyopaque, _: *const api.kernel.Caller, h: u32) api.abi.Status {
        const self: *SimHostState = @ptrCast(@alignCast(ctx));
        if (h == 0 or h > self.handles.len or !self.handles[h - 1].used) return .not_found;
        self.handles[h - 1].used = false;
        return .ok;
    }

    fn touchFn(ctx: *anyopaque, _: *const api.kernel.Caller, out: *api.abi.TouchEvent) api.abi.Status {
        const self: *SimHostState = @ptrCast(@alignCast(ctx));
        if (self.touch_head == self.touch_tail) return .no_event;
        out.* = self.touch_q[self.touch_head % self.touch_q.len];
        self.touch_head += 1;
        return .ok;
    }

    fn ledFn(ctx: *anyopaque, _: *const api.kernel.Caller, idx: u32, on: bool) api.abi.Status {
        const self: *SimHostState = @ptrCast(@alignCast(ctx));
        if (idx >= self.led_state.len) return .bad_argument;
        self.led_state[idx] = on;
        return .ok;
    }

    fn legacyBackend(self: *SimHostState) api.kernel.Backend {
        return .{
            .ctx = self,
            .exit = exitFn,
            .ticks = ticksFn,
            .sleep = sleepFn,
            .screen = screenFn,
            .fill = fillFn,
            .blit = blitFn,
            .open = openFn,
            .read = readFn,
            .write = writeFn,
            .close = closeFn,
            .touch = touchFn,
            .led = ledFn,
        };
    }
};

var g_sim: SimHostState = .{};

fn simTrap(request: u32, p1: api.abi.Word, p2: api.abi.Word, p3: api.abi.Word) callconv(.c) u32 {
    var caller: sabi.CallerV3 = .{
        .app_id = g_sim.app_id,
        .app_abi = sabi.AbiVersion.v3_0,
        .capabilities = g_sim.caps,
        .owned = .{ .data = .{ .start = 1, .end = std.math.maxInt(api.abi.Word) } },
    };
    const disp: sabi.VersionedDispatcher = .{
        .host_version = sabi.AbiVersion.v3_0,
        .legacy = g_sim.legacyBackend(),
    };
    return disp.dispatch(&caller, request, p1, p2, p3);
}

const SimHost = sdk.syscall.Client(&simTrap);

test "Sample App #1: Calculator arithmetic, divide-by-zero, touch keypad, and render" {
    g_sim.reset(sdk.apps.calculator.manifest.app_id, sdk.apps.calculator.manifest.capabilities);
    var calc: sdk.apps.calculator.Calculator = .{};

    // 12 + 34 = 46, * 2 = 92, / 0 -> ERR, C -> 0
    calc.pressKey(.d1);
    calc.pressKey(.d2);
    calc.pressKey(.add);
    calc.pressKey(.d3);
    calc.pressKey(.d4);
    calc.pressKey(.eq);
    try std.testing.expectEqual(@as(i64, 46), calc.displayValue());

    calc.pressKey(.mul);
    calc.pressKey(.d2);
    calc.pressKey(.eq);
    try std.testing.expectEqual(@as(i64, 92), calc.displayValue());

    calc.pressKey(.neg);
    try std.testing.expectEqual(@as(i64, -92), calc.displayValue());

    calc.pressKey(.div);
    calc.pressKey(.d0);
    calc.pressKey(.eq);
    try std.testing.expect(calc.err_flag);

    // Tap 'C' button at top-left of keypad (col=0, row=0 -> y=60..96, x=0..80)
    g_sim.pushTap(20, 75);
    try calc.step(SimHost);
    try std.testing.expect(!calc.err_flag);
    try std.testing.expectEqual(@as(i64, 0), calc.displayValue());
    try std.testing.expect(g_sim.draw_rect_count > 10);
}

test "Sample App #2: 2048 slide/merge rules, swipe input, and sandboxed high-score persistence" {
    g_sim.reset(sdk.apps.game_2048.manifest.app_id, sdk.apps.game_2048.manifest.capabilities);
    var game = sdk.apps.game_2048.Game2048.initWithSeed(12345);
    // Set deterministic row: [2, 2, 4, 4] -> single merge left -> [4, 8, 0, 0] (+12 pts)
    game.grid = .{
        .{ 2, 2, 4, 4 },
        .{ 0, 0, 0, 0 },
        .{ 0, 0, 0, 0 },
        .{ 0, 0, 0, 0 },
    };
    game.score = 0;

    g_sim.pushSwipe(200, 100, 80, 100); // swipe left
    try game.step(SimHost);
    try std.testing.expectEqual(@as(u16, 4), game.grid[0][0]);
    try std.testing.expectEqual(@as(u16, 8), game.grid[0][1]);
    try std.testing.expectEqual(@as(u32, 12), game.score);
    try std.testing.expectEqual(@as(u32, 12), game.best_score);
    try std.testing.expect(g_sim.draw_rect_count > 16);

    // Verify best score reloaded cleanly from sandboxed storage in a fresh instance!
    var game2 = sdk.apps.game_2048.Game2048.initWithSeed(99);
    game2.loadBest(SimHost);
    try std.testing.expectEqual(@as(u32, 12), game2.best_score);
}

test "Sample App #3: Pomodoro timer ticks, phase transitions, LED alert, and stats persistence" {
    g_sim.reset(sdk.apps.pomodoro.manifest.app_id, sdk.apps.pomodoro.manifest.capabilities);
    var pomo = sdk.apps.pomodoro.Pomodoro.init(.{
        .work_ms = 5000,
        .short_break_ms = 2000,
        .long_break_ms = 4000,
        .cycles_before_long = 2,
    });
    g_sim.now_ms = 1000;
    pomo.toggleStartPause(g_sim.now_ms);
    try pomo.step(SimHost);
    try std.testing.expect(!g_sim.led_state[0]);

    // Advance 5000ms -> completes 1st work session -> short break + LED on!
    g_sim.now_ms = 6000;
    try pomo.step(SimHost);
    try std.testing.expectEqual(sdk.apps.pomodoro.Phase.short_break, pomo.phase);
    try std.testing.expectEqual(@as(u32, 1), pomo.completed_work_cycles);
    try std.testing.expect(g_sim.led_state[0]);

    // Complete short break -> back to work + LED off.
    g_sim.now_ms = 8000;
    try pomo.step(SimHost);
    try std.testing.expectEqual(sdk.apps.pomodoro.Phase.work, pomo.phase);
    try std.testing.expect(!g_sim.led_state[0]);

    // Complete 2nd work session -> triggers long break and persists 2 completed sessions.
    g_sim.now_ms = 13000;
    try pomo.step(SimHost);
    try std.testing.expectEqual(sdk.apps.pomodoro.Phase.long_break, pomo.phase);
    try std.testing.expectEqual(@as(u32, 2), pomo.completed_work_cycles);

    var reloaded = sdk.apps.pomodoro.Pomodoro.init(.{});
    reloaded.loadStats(SimHost);
    try std.testing.expectEqual(@as(u32, 2), reloaded.completed_work_cycles);
}

test "Sample App #4: Hex Viewer loads sandboxed file, formats rows, scrolls, and inspects cursor" {
    g_sim.reset(sdk.apps.hex_viewer.manifest.app_id, sdk.apps.hex_viewer.manifest.capabilities);
    const payload = "FWAP\x03\x00\x00\x00HelloSDK0123456789ABCDEF";
    g_sim.seedFile("/apps/com.ra8.sdk.hexviewer/sample.bin", payload);

    var hv: sdk.apps.hex_viewer.HexViewer = .{ .visible_rows = 2 };
    const loaded = try hv.loadFile(SimHost, "sample.bin");
    try std.testing.expectEqual(payload.len, loaded);

    // Inspect offset 0 -> 'F','W','A','P' little-endian = 0x50415746
    const c0 = hv.inspectCursor().?;
    try std.testing.expectEqual(@as(u8, 'F'), c0.u8_val);
    try std.testing.expectEqual(@as(?u32, 0x5041_5746), c0.u32_le);

    var row_buf: [48]u8 = undefined;
    const row0 = hv.formatRow(0, &row_buf);
    try std.testing.expect(std.mem.startsWith(u8, row0, "0000: 46 57 41 50 03 00 00 00 FWAP...."));

    // Swipe up scrolls down 1 row, swipe left advances cursor by 1 byte.
    g_sim.pushSwipe(100, 150, 100, 80); // swipe up -> top_row = 1
    g_sim.pushSwipe(180, 100, 120, 100); // swipe left -> cursor +1
    try hv.step(SimHost);
    try std.testing.expectEqual(@as(usize, 1), hv.top_row);
    try std.testing.expectEqual(@as(usize, 9), hv.cursor);
    try std.testing.expect(g_sim.draw_rect_count > 5);
}

test "HexViewer handles minInt(i32) deltas, zero visible_rows, and huge formatRow index safely" {
    var hv: sdk.apps.hex_viewer.HexViewer = .{};
    try std.testing.expectEqual(@as(?sdk.apps.hex_viewer.CursorValues, null), hv.inspectCursor());
    hv.scrollBy(std.math.minInt(i32));
    hv.moveCursor(std.math.minInt(i32));

    hv.loadSlice("ABCDEF");
    hv.visible_rows = 0;
    hv.moveCursor(std.math.maxInt(i32));
    try std.testing.expectEqual(@as(usize, 5), hv.cursor);
    const tail = hv.inspectCursor().?;
    try std.testing.expectEqual(@as(u8, 'F'), tail.u8_val);
    try std.testing.expectEqual(@as(?u16, null), tail.u16_le);
    try std.testing.expectEqual(@as(?u32, null), tail.u32_le);

    hv.scrollBy(std.math.minInt(i32));
    hv.moveCursor(std.math.minInt(i32));
    try std.testing.expectEqual(@as(usize, 0), hv.cursor);

    var row_buf: [48]u8 = undefined;
    try std.testing.expectEqualStrings("", hv.formatRow(std.math.maxInt(usize), &row_buf));
}

test "Calculator handles divide-by-zero, minInt(i64) negation/division, and clear recovery" {
    var calc: sdk.apps.calculator.Calculator = .{};
    calc.accumulator = std.math.minInt(i64);
    calc.pressKey(.neg);
    try std.testing.expect(calc.err_flag);
    calc.pressKey(.c);
    try std.testing.expect(!calc.err_flag);
    try std.testing.expectEqual(@as(i64, 0), calc.displayValue());

    calc.accumulator = std.math.minInt(i64);
    calc.pending_op = .div;
    calc.entry = -1;
    calc.entering = true;
    calc.pressKey(.eq);
    try std.testing.expect(calc.err_flag);
    calc.pressKey(.c);

    // Divide by zero -> err_flag.
    calc.pressKey(.d9);
    calc.pressKey(.div);
    calc.pressKey(.d0);
    calc.pressKey(.eq);
    try std.testing.expect(calc.err_flag);
}

test "Pomodoro handles u32 tick wraparound and zero cycles_before_long safely" {
    var p = sdk.apps.pomodoro.Pomodoro.init(.{
        .work_ms = 100,
        .short_break_ms = 50,
        .long_break_ms = 150,
        .cycles_before_long = 0,
    });
    p.toggleStartPause(std.math.maxInt(u32) - 40);
    // Wrap across 0xFFFF_FFFF -> 60 ms elapsed -> 40 ms remaining.
    try std.testing.expect(!p.updateTime(19));
    try std.testing.expectEqual(@as(u32, 40), p.remaining_ms);
    // Finish work phase -> must enter short_break without dividing by zero.
    try std.testing.expect(p.updateTime(60));
    try std.testing.expectEqual(sdk.apps.pomodoro.Phase.short_break, p.phase);
}

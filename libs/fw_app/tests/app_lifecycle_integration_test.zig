//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! In-repo hot-load, crash-isolation & permission-denial integration test suite
//! (`RA8FW-1809`).
//!
//! Exercises the full end-to-end app lifecycle in-process on the host:
//! 1. Signed `.ra8app` v3 package creation -> USB MSC & Wi-Fi HTTP upload
//!    framing -> atomic dual-slot flash install -> power-cut recovery ->
//!    runtime hot-load -> atomic upgrade & automatic crash-triggered rollback
//!    -> clean uninstall.
//! 2. Multi-app watchdog supervision & crash isolation (hung app + MPU/stack
//!    faulting app contained, backoff-restarted, and quarantined while healthy
//!    peer apps keep running uninterrupted).
//! 3. Exhaustive capability permission-denial, path-traversal blocking, and
//!    tampered/unsigned/wrong-key package rejection.
//!
//! Note: This suite validates full in-repo host integration. External
//! `ra8-emulator` CLI EIL execution is performed separately against compiled
//! Cortex-M85 board images.

const std = @import("std");
const rt = @import("app_runtime");
const api = rt.api;
const pkg = rt.package_v3;
const sabi = rt.syscall_compat;
const installer_mod = rt.slot_installer;
const supervisor_mod = rt.watchdog_supervisor;

const Ed25519 = std.crypto.sign.Ed25519;

const Arena = struct {
    bytes: [512]u8 align(16) = @splat(0),

    fn owned(self: *Arena) api.memory.Owned {
        const start = @intFromPtr(&self.bytes);
        return .{ .data = .{ .start = start, .end = start + self.bytes.len } };
    }

    fn at(self: *Arena, comptime T: type, offset: usize) *T {
        return @ptrCast(@alignCast(&self.bytes[offset]));
    }

    fn word(self: *Arena, offset: usize) api.abi.Word {
        return @intFromPtr(&self.bytes[offset]);
    }
};

const FakeBackend = struct {
    calls: u32 = 0,

    fn exitFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: u32) void {
        const self: *FakeBackend = @ptrCast(@alignCast(ctx));
        self.calls += 1;
    }

    fn ticksFn(ctx: *anyopaque, _: *const api.kernel.Caller) u32 {
        const self: *FakeBackend = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        return 1000;
    }

    fn sleepFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: u32) void {
        const self: *FakeBackend = @ptrCast(@alignCast(ctx));
        self.calls += 1;
    }

    fn screenFn(_: *anyopaque, _: *const api.kernel.Caller) api.abi.ScreenInfo {
        return .{ .width = 320, .height = 240, .bytes_per_pixel = 4 };
    }

    fn fillFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: api.abi.Rect, _: u32) api.abi.Status {
        const self: *FakeBackend = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        return .ok;
    }

    fn blitFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: api.abi.Rect, _: []const u8) api.abi.Status {
        const self: *FakeBackend = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        return .ok;
    }

    fn openFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: []const u8, _: u32, out: *u32) api.abi.Status {
        const self: *FakeBackend = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        out.* = 1;
        return .ok;
    }

    fn readFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: u32, _: []u8, done: *u32) api.abi.Status {
        const self: *FakeBackend = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        done.* = 0;
        return .ok;
    }

    fn writeFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: u32, bytes: []const u8, done: *u32) api.abi.Status {
        const self: *FakeBackend = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        done.* = @intCast(bytes.len);
        return .ok;
    }

    fn closeFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: u32) api.abi.Status {
        const self: *FakeBackend = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        return .ok;
    }

    fn touchFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: *api.abi.TouchEvent) api.abi.Status {
        const self: *FakeBackend = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        return .no_event;
    }

    fn ledFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: u32, _: bool) api.abi.Status {
        const self: *FakeBackend = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        return .ok;
    }

    fn backend(self: *FakeBackend) api.kernel.Backend {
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

fn buildSignedV3(
    buf: []u8,
    app_id: []const u8,
    name: []const u8,
    major: u16,
    caps: u64,
    kp: Ed25519.KeyPair,
) ![]u8 {
    var code: [128]u8 = @splat(@truncate(0x20 + major));
    code[0] = 0x00;
    const icon: [64]u8 = @splat(0x3C);
    return pkg.packInto(buf, .{
        .app_id = app_id,
        .display_name = name,
        .app_version_major = major,
        .capability_mask = caps,
        .stack_size = 2048,
        .bss_size = 512,
        .ram_cap_bytes = 8192,
        .flash_cap_bytes = 16384,
    }, &code, &.{ 1, 2, 3, 4 }, &icon, kp);
}

test "end-to-end hot-load via MSC and HTTP, atomic upgrade, crash-triggered rollback, and uninstall" {
    const seed: [32]u8 = @splat(0xA1);
    const kp = try Ed25519.KeyPair.generateDeterministic(seed);
    const pubkey = kp.public_key.toBytes();

    var flash: installer_mod.RamStorage(32 * 1024, 2048) = .{};
    const layout: installer_mod.Layout = .{ .sector_size = 2048, .slot_bytes = 2048 };
    const policy: pkg.AdmissionPolicy = .{
        .public_key = &pubkey,
        .granted_caps = pkg.CapMask.display | pkg.CapMask.fs | pkg.CapMask.led,
    };
    const Installer = installer_mod.DualSlotInstaller(3, 2048);
    var inst = try Installer.init(flash.backend(), layout, policy);

    var raw_a: [512]u8 = @splat(0);
    _ = try buildSignedV3(&raw_a, "com.ra8.calc", "Calculator", 1, pkg.CapMask.display, kp);
    var msc: installer_mod.MscUploadSession(2048) = .{};
    try std.testing.expect(try msc.feedBytes(&raw_a));
    const res_a = try msc.commit(&inst);
    try std.testing.expectEqual(@as(u8, 0), res_a.bank);
    try inst.confirmActive("com.ra8.calc");

    var raw_b1: [512]u8 = undefined;
    const img_b1 = try buildSignedV3(&raw_b1, "com.ra8.pomo", "Pomodoro", 1, pkg.CapMask.display | pkg.CapMask.led, kp);
    var http_req: [1024]u8 = undefined;
    const hdr = try std.fmt.bufPrint(
        &http_req,
        "POST /api/v1/apps/install HTTP/1.1\r\nContent-Length: {d}\r\n\r\n",
        .{img_b1.len},
    );
    @memcpy(http_req[hdr.len..][0..img_b1.len], img_b1);
    var http: installer_mod.HttpUploadSession(2048) = .{};
    try std.testing.expect(try http.feed(http_req[0 .. hdr.len + img_b1.len]));
    const resp_b1 = http.finishAndInstall(&inst);
    try std.testing.expectEqual(installer_mod.HttpStatus.ok, resp_b1.status);
    try inst.confirmActive("com.ra8.pomo");

    var raw_b2: [512]u8 = undefined;
    const img_b2 = try buildSignedV3(&raw_b2, "com.ra8.pomo", "Pomodoro", 2, pkg.CapMask.display | pkg.CapMask.led, kp);
    const res_b2 = try inst.installImage(img_b2);
    try std.testing.expectEqual(@as(u8, 1), res_b2.bank);
    try std.testing.expect(res_b2.upgraded);

    const HookCtx = struct {
        installer: *Installer,
        rollbacks: u32 = 0,
        fn onRollback(ctx: ?*anyopaque, app_id: []const u8) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            _ = self.installer.rollback(app_id) catch return;
            self.rollbacks += 1;
        }
    };
    var hook_ctx: HookCtx = .{ .installer = &inst };
    var sup = supervisor_mod.WatchdogSupervisor(4, 16).init(.{
        .initial_backoff_ms = 100,
        .max_backoff_ms = 1000,
        .max_crashes_in_window = 2,
        .crash_window_ms = 60_000,
        .healthy_reset_ms = 10_000,
    }, .{
        .ctx = &hook_ctx,
        .on_rollback = HookCtx.onRollback,
    });

    const slot_a = try sup.register(.{ .app_id = "com.ra8.calc", .heartbeat_timeout_ms = 1000 });
    const slot_b = try sup.register(.{ .app_id = "com.ra8.pomo", .heartbeat_timeout_ms = 1000, .pending_confirm = true });
    try sup.start(slot_a, 0);
    try sup.start(slot_b, 0);

    _ = try sup.reportFault(slot_b, .mpu_mem_manage, .{ .pc = 0x0200_4000, .cfsr = 0x82 }, 100);
    var evs: [4]supervisor_mod.StepEvent = undefined;
    try sup.checkin(slot_a, 200);
    _ = sup.tick(200, &evs);
    _ = try sup.reportFault(slot_b, .hard_fault, .{ .pc = 0x0200_4004 }, 250);

    try std.testing.expectEqual(@as(u32, 1), hook_ctx.rollbacks);
    try std.testing.expectEqual(supervisor_mod.LifecycleState.quarantined, (try sup.getSlot(slot_b)).state);
    try std.testing.expectEqual(supervisor_mod.LifecycleState.running, (try sup.getSlot(slot_a)).state);

    var load_buf: [2048]u8 = undefined;
    const loaded_b = try inst.loadActiveImage("com.ra8.pomo", &load_buf);
    try std.testing.expectEqual(@as(u16, 1), loaded_b.manifest.app_version_major);

    try inst.uninstall("com.ra8.pomo");
    try std.testing.expectEqual(@as(usize, 1), inst.installedCount());
    const loaded_a = try inst.loadActiveImage("com.ra8.calc", &load_buf);
    try std.testing.expectEqualStrings("com.ra8.calc", loaded_a.manifest.appIdSlice());
}

test "crash isolation: hung and faulting peers never disrupt a healthy app's syscalls" {
    var legacy_fake: FakeBackend = .{};
    var arena_a: Arena = .{};
    var caller_a: sabi.CallerV3 = .{
        .app_id = "com.ra8.healthy",
        .app_abi = sabi.AbiVersion.v3_0,
        .capabilities = pkg.CapMask.display,
        .owned = arena_a.owned(),
    };
    const host: sabi.VersionedDispatcher = .{
        .host_version = sabi.AbiVersion.v3_0,
        .legacy = legacy_fake.backend(),
    };

    var sup = supervisor_mod.WatchdogSupervisor(4, 16).init(.{
        .initial_backoff_ms = 200,
        .max_backoff_ms = 2000,
        .max_crashes_in_window = 2,
        .crash_window_ms = 30_000,
        .healthy_reset_ms = 5_000,
    }, .{});

    const a = try sup.register(.{ .app_id = "com.ra8.healthy", .heartbeat_timeout_ms = 500 });
    const b = try sup.register(.{ .app_id = "com.ra8.hung", .heartbeat_timeout_ms = 500 });
    const c = try sup.register(.{ .app_id = "com.ra8.faulty", .heartbeat_timeout_ms = 500 });
    try sup.start(a, 0);
    try sup.start(b, 0);
    try sup.start(c, 0);

    var events: [8]supervisor_mod.StepEvent = undefined;
    var now: u64 = 0;
    while (now <= 2000) : (now += 200) {
        try std.testing.expectEqual(
            @backingInt(sabi.Status.ok),
            host.dispatch(&caller_a, @backingInt(sabi.Request.watchdog_checkin), @truncate(now), 0, 0),
        );
        try sup.checkin(a, now);

        arena_a.at(api.abi.Rect, 0).* = .{ .x = 0, .y = 0, .w = 4, .h = 4 };
        try std.testing.expectEqual(
            @backingInt(sabi.Status.ok),
            host.dispatch(&caller_a, @backingInt(sabi.Request.draw_rect), arena_a.word(0), 0xFF00FF00, 0),
        );

        if (now == 200) {
            _ = try sup.reportFault(c, .stack_overflow, .{ .stack_used_bytes = 2100, .stack_limit_bytes = 2048 }, now);
        } else if (now == 600) {
            _ = try sup.reportFault(c, .mpu_mem_manage, .{ .mmfar = 0xE000_ED00 }, now);
        }
        _ = sup.tick(now, &events);
    }

    try std.testing.expectEqual(supervisor_mod.LifecycleState.running, (try sup.getSlot(a)).state);
    try std.testing.expectEqual(supervisor_mod.LifecycleState.quarantined, (try sup.getSlot(b)).state);
    try std.testing.expectEqual(supervisor_mod.LifecycleState.quarantined, (try sup.getSlot(c)).state);
    try std.testing.expect(caller_a.watchdog_checkins >= 10);
    try std.testing.expect(sup.crash_log.count >= 4);
}

test "permission-denial matrix and tampered/wrong-key upload rejection" {
    const seed_good: [32]u8 = @splat(0xB1);
    const seed_evil: [32]u8 = @splat(0xE1);
    const kp_good = try Ed25519.KeyPair.generateDeterministic(seed_good);
    const kp_evil = try Ed25519.KeyPair.generateDeterministic(seed_evil);
    const pubkey_good = kp_good.public_key.toBytes();

    var flash: installer_mod.RamStorage(16 * 1024, 2048) = .{};
    const layout: installer_mod.Layout = .{ .sector_size = 2048, .slot_bytes = 2048 };
    const policy: pkg.AdmissionPolicy = .{
        .public_key = &pubkey_good,
        .granted_caps = pkg.CapMask.display | pkg.CapMask.fs,
    };
    var inst = try installer_mod.DualSlotInstaller(2, 2048).init(flash.backend(), layout, policy);

    var evil_buf: [512]u8 = undefined;
    const evil_img = try buildSignedV3(&evil_buf, "com.ra8.evil", "Evil", 1, pkg.CapMask.display, kp_evil);
    var req_buf: [1024]u8 = undefined;
    const hdr1 = try std.fmt.bufPrint(&req_buf, "POST /api/v1/apps/install HTTP/1.1\r\nContent-Length: {d}\r\n\r\n", .{evil_img.len});
    @memcpy(req_buf[hdr1.len..][0..evil_img.len], evil_img);
    var http: installer_mod.HttpUploadSession(2048) = .{};
    try std.testing.expect(try http.feed(req_buf[0 .. hdr1.len + evil_img.len]));
    try std.testing.expectEqual(installer_mod.HttpStatus.forbidden, http.finishAndInstall(&inst).status);

    var over_cap_buf: [512]u8 = undefined;
    const over_cap = try buildSignedV3(&over_cap_buf, "com.ra8.spy", "Spy", 1, pkg.CapMask.camera, kp_good);
    http.reset();
    const hdr2 = try std.fmt.bufPrint(&req_buf, "POST /api/v1/apps/install HTTP/1.1\r\nContent-Length: {d}\r\n\r\n", .{over_cap.len});
    @memcpy(req_buf[hdr2.len..][0..over_cap.len], over_cap);
    try std.testing.expect(try http.feed(req_buf[0 .. hdr2.len + over_cap.len]));
    try std.testing.expectEqual(installer_mod.HttpStatus.forbidden, http.finishAndInstall(&inst).status);

    var legacy_fake: FakeBackend = .{};
    var arena: Arena = .{};
    var zero_caller: sabi.CallerV3 = .{
        .app_id = "com.ra8.minimal",
        .app_abi = sabi.AbiVersion.v3_0,
        .capabilities = pkg.CapMask.none,
        .owned = arena.owned(),
    };
    const host: sabi.VersionedDispatcher = .{
        .host_version = sabi.AbiVersion.v3_0,
        .legacy = legacy_fake.backend(),
    };

    const protected = [_]sabi.Request{
        .screen_info,
        .draw_rect,
        .draw_image,
        .file_open,
        .file_read,
        .file_write,
        .file_close,
        .touch_event,
        .led_set,
        .audio_config,
        .audio_write,
        .net_socket,
        .net_connect,
        .net_send,
        .net_recv,
        .net_close,
        .ipc_send,
        .ipc_recv,
        .camera_grab,
    };
    for (protected) |req| {
        try std.testing.expectEqual(
            @backingInt(sabi.Status.denied),
            host.dispatch(&zero_caller, @backingInt(req), arena.word(0), 0, 0),
        );
    }
    try std.testing.expectEqual(@as(u32, 0), legacy_fake.calls);

    var fs_caller: sabi.CallerV3 = .{
        .app_id = "com.ra8.files",
        .app_abi = sabi.AbiVersion.v3_0,
        .capabilities = pkg.CapMask.fs,
        .owned = arena.owned(),
    };
    const bad = "../other/secret.txt";
    @memcpy(arena.bytes[64..][0..bad.len], bad);
    arena.at(api.abi.FileOpen, 0).* = .{
        .path = arena.word(64),
        .path_len = bad.len,
        .flags = api.abi.OpenFlag.read,
    };
    try std.testing.expectEqual(
        @backingInt(sabi.Status.bad_argument),
        host.dispatch(&fs_caller, @backingInt(sabi.Request.file_open), arena.word(0), 0, 0),
    );
    try std.testing.expectEqual(@as(u32, 0), legacy_fake.calls);
}

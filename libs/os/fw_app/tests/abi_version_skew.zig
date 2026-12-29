//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Syscall ABI compatibility & version-skew conformance test suite (`RA8FW-1808`).
//! Verifies frozen v1/v2 request numbers, wire struct sizes/offsets, legacy
//! v1/v2 package compatibility on v3 hosts, forward version-skew rejection,
//! and v3 extended syscall dispatch boundaries.

const std = @import("std");
const rt = @import("app_runtime");
const api = rt.api;
const appimg_pack = rt.appimg_pack;
const pkg = rt.package_v3;
const sabi = rt.syscall_abi;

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

const LegacyFake = struct {
    calls: u32 = 0,
    led_on: bool = false,

    fn exitFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: u32) void {
        const self: *LegacyFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
    }

    fn ticksFn(ctx: *anyopaque, _: *const api.kernel.Caller) u32 {
        const self: *LegacyFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        return 1234;
    }

    fn sleepFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: u32) void {
        const self: *LegacyFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
    }

    fn screenFn(_: *anyopaque, _: *const api.kernel.Caller) api.abi.ScreenInfo {
        return .{ .width = 32, .height = 16, .bytes_per_pixel = 4 };
    }

    fn fillFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: api.abi.Rect, _: u32) api.abi.Status {
        const self: *LegacyFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        return .ok;
    }

    fn blitFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: api.abi.Rect, _: []const u8) api.abi.Status {
        const self: *LegacyFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        return .ok;
    }

    fn openFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: []const u8, _: u32, out: *u32) api.abi.Status {
        const self: *LegacyFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        out.* = 1;
        return .ok;
    }

    fn readFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: u32, _: []u8, done: *u32) api.abi.Status {
        const self: *LegacyFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        done.* = 0;
        return .ok;
    }

    fn writeFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: u32, bytes: []const u8, done: *u32) api.abi.Status {
        const self: *LegacyFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        done.* = @intCast(bytes.len);
        return .ok;
    }

    fn closeFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: u32) api.abi.Status {
        const self: *LegacyFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        return .ok;
    }

    fn touchFn(ctx: *anyopaque, _: *const api.kernel.Caller, _: *api.abi.TouchEvent) api.abi.Status {
        const self: *LegacyFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        return .no_event;
    }

    fn ledFn(ctx: *anyopaque, _: *const api.kernel.Caller, idx: u32, on: bool) api.abi.Status {
        const self: *LegacyFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        if (idx >= 3) return .bad_argument;
        self.led_on = on;
        return .ok;
    }

    fn backend(self: *LegacyFake) api.kernel.Backend {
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

const ExtFake = struct {
    calls: u32 = 0,
    audio_rate: u32 = 0,
    audio_bytes: usize = 0,
    net_connected_port: u16 = 0,
    net_sent_bytes: usize = 0,
    ipc_last_channel: u32 = 0,
    ipc_sent_bytes: usize = 0,
    camera_grabs: u32 = 0,

    fn audioConfig(ctx: *anyopaque, _: *const sabi.CallerV3, cfg: sabi.AudioConfig) sabi.Status {
        const self: *ExtFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        self.audio_rate = cfg.sample_rate_hz;
        return .ok;
    }

    fn audioWrite(ctx: *anyopaque, _: *const sabi.CallerV3, pcm: []const u8, written: *u32) sabi.Status {
        const self: *ExtFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        self.audio_bytes += pcm.len;
        written.* = @intCast(pcm.len);
        return .ok;
    }

    fn netSocket(ctx: *anyopaque, _: *const sabi.CallerV3, _: u32, handle_out: *u32) sabi.Status {
        const self: *ExtFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        handle_out.* = 42;
        return .ok;
    }

    fn netConnect(ctx: *anyopaque, _: *const sabi.CallerV3, conn: sabi.NetConnect) sabi.Status {
        const self: *ExtFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        self.net_connected_port = conn.port;
        return .ok;
    }

    fn netSend(ctx: *anyopaque, _: *const sabi.CallerV3, _: u32, data: []const u8, done: *u32) sabi.Status {
        const self: *ExtFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        self.net_sent_bytes += data.len;
        done.* = @intCast(data.len);
        return .ok;
    }

    fn netRecv(ctx: *anyopaque, _: *const sabi.CallerV3, _: u32, out: []u8, done: *u32) sabi.Status {
        const self: *ExtFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        const msg = "PONG";
        const n = @min(msg.len, out.len);
        @memcpy(out[0..n], msg[0..n]);
        done.* = @intCast(n);
        return .ok;
    }

    fn netClose(ctx: *anyopaque, _: *const sabi.CallerV3, _: u32) sabi.Status {
        const self: *ExtFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        return .ok;
    }

    fn ipcSend(ctx: *anyopaque, _: *const sabi.CallerV3, ch: u32, data: []const u8, done: *u32) sabi.Status {
        const self: *ExtFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        self.ipc_last_channel = ch;
        self.ipc_sent_bytes += data.len;
        done.* = @intCast(data.len);
        return .ok;
    }

    fn ipcRecv(ctx: *anyopaque, _: *const sabi.CallerV3, ch: u32, out: []u8, done: *u32) sabi.Status {
        const self: *ExtFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        self.ipc_last_channel = ch;
        const msg = "IPC_OK";
        const n = @min(msg.len, out.len);
        @memcpy(out[0..n], msg[0..n]);
        done.* = @intCast(n);
        return .ok;
    }

    fn cameraGrab(ctx: *anyopaque, _: *const sabi.CallerV3, out: []u8, meta: *sabi.CameraFrame) sabi.Status {
        const self: *ExtFake = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        self.camera_grabs += 1;
        @memset(out, 0x5A);
        meta.width = 16;
        meta.height = 16;
        meta.format = 3;
        return .ok;
    }

    fn extBackend(self: *ExtFake) sabi.ExtBackend {
        return .{
            .ctx = self,
            .audio_config = audioConfig,
            .audio_write = audioWrite,
            .net_socket = netSocket,
            .net_connect = netConnect,
            .net_send = netSend,
            .net_recv = netRecv,
            .net_close = netClose,
            .ipc_send = ipcSend,
            .ipc_recv = ipcRecv,
            .camera_grab = cameraGrab,
        };
    }
};

test "request numbers, status words, and capability bits remain strictly append-only across v1/v2/v3" {
    try std.testing.expectEqual(@as(u32, 1), @backingInt(sabi.Request.api_version));
    try std.testing.expectEqual(@as(u32, 12), @backingInt(sabi.Request.last_v1));
    try std.testing.expectEqual(@as(u32, 13), @backingInt(sabi.Request.last_v2));
    try std.testing.expectEqual(@as(u32, 25), @backingInt(sabi.Request.last_v3));

    try std.testing.expectEqual(@as(u32, 0), @backingInt(sabi.Status.ok));
    try std.testing.expectEqual(@as(u32, 1), @backingInt(sabi.Status.unknown_request));
    try std.testing.expectEqual(@as(u32, 2), @backingInt(sabi.Status.denied));
    try std.testing.expectEqual(@as(u32, 3), @backingInt(sabi.Status.bad_pointer));
    try std.testing.expectEqual(@as(u32, 4), @backingInt(sabi.Status.bad_argument));
    try std.testing.expectEqual(@as(u32, 8), @backingInt(sabi.Status.no_event));

    try std.testing.expectEqual(@as(u64, api.abi.Capability.display), pkg.CapMask.display);
    try std.testing.expectEqual(@as(u64, api.abi.Capability.storage), pkg.CapMask.fs);
    try std.testing.expectEqual(@as(u64, api.abi.Capability.network), pkg.CapMask.net);
    try std.testing.expectEqual(@as(u64, api.abi.Capability.led), pkg.CapMask.led);
}

test "v3 containers packed by appimg_pack admit on v3 host while legacy v1/v2 are rejected" {
    const seed: [32]u8 = @splat(0x19);
    const kp = try Ed25519.KeyPair.generateDeterministic(seed);
    const pubkey = kp.public_key.toBytes();
    const code: [64]u8 = @splat(0x47);
    const icon: [64]u8 = @splat(0x55);

    const v3_img = try appimg_pack.pack(std.testing.allocator, .{
        .entry_offset = 0,
        .stack_size = 2048,
        .app_id = "com.ra8.v3_app",
        .display_name = "V3 App",
        .abi_major = 2,
        .capabilities = api.abi.Capability.display | api.abi.Capability.led,
        .icon = &icon,
    }, &code, &.{}, kp);
    defer std.testing.allocator.free(v3_img);

    const policy: pkg.AdmissionPolicy = .{
        .public_key = &pubkey,
        .granted_caps = pkg.CapMask.known,
        .limits = .{ .host_abi_major = 3, .host_abi_minor = 0 },
    };

    const m3 = try pkg.verify(policy, v3_img);
    try std.testing.expectEqual(@as(u32, 3), m3.format_version);
    try std.testing.expectEqual(@as(u16, 2), m3.abi_major);
    try std.testing.expectEqual(pkg.CapMask.display | pkg.CapMask.led, m3.capability_mask);
    try std.testing.expectEqual(@as(usize, 64), m3.iconSlice(v3_img).?.len);

    var legacy_v1: [160 + 64]u8 = @splat(0);
    @memcpy(legacy_v1[0..4], &pkg.Format.magic);
    std.mem.writeInt(u32, legacy_v1[4..8], 1, .little);
    try std.testing.expectError(pkg.Error.UnsupportedFormat, pkg.verify(policy, &legacy_v1));

    var legacy_v2: [168 + 64]u8 = @splat(0);
    @memcpy(legacy_v2[0..4], &pkg.Format.magic);
    std.mem.writeInt(u32, legacy_v2[4..8], 2, .little);
    try std.testing.expectError(pkg.Error.UnsupportedFormat, pkg.verify(policy, &legacy_v2));

    // Cross-compatibility: package_v3.packInto default (abi_major = 3) must be
    // admitted by BOTH package_v3.verify and appimg_verify.verify with "FWAP" on disk.
    var v3_buf: [512]u8 = undefined;
    const packed_v3 = try pkg.packInto(&v3_buf, .{
        .app_id = "com.ra8.unified",
        .display_name = "Unified",
        .stack_size = 2048,
        .ram_cap_bytes = 8192,
        .flash_cap_bytes = 16384,
        .capability_mask = pkg.CapMask.display | pkg.CapMask.led,
    }, &code, &.{}, &icon, kp);
    try std.testing.expectEqualSlices(u8, "FWAP", packed_v3[0..4]);
    const admitted_appimg = try appimg_pack.gate.verify(
        appimg_pack.hostBackend(&pubkey, api.appimg.Capability.known),
        packed_v3,
    );
    try std.testing.expectEqual(pkg.abi_major, admitted_appimg.abi_major);
    try std.testing.expectEqualSlices(u8, "FWAP", &admitted_appimg.magic);
    const admitted_pkg = try pkg.verify(policy, packed_v3);
    try std.testing.expectEqual(pkg.abi_major, admitted_pkg.abi_major);
}

test "version-skew host gating: v1/v2 host rejects newer requests without touching backend" {
    var legacy_fake: LegacyFake = .{};
    var ext_fake: ExtFake = .{};
    var arena: Arena = .{};

    var caller: sabi.CallerV3 = .{
        .app_id = "com.ra8.skew",
        .app_abi = sabi.AbiVersion.v1_0,
        .capabilities = pkg.CapMask.known,
        .owned = arena.owned(),
    };

    const host_v1: sabi.VersionedDispatcher = .{
        .host_version = sabi.AbiVersion.v1_0,
        .legacy = legacy_fake.backend(),
        .ext = ext_fake.extBackend(),
    };
    try std.testing.expectEqual(@as(u32, 1), host_v1.dispatch(&caller, @backingInt(sabi.Request.api_version), 0, 0, 0));
    try std.testing.expectEqual(
        @backingInt(sabi.Status.unknown_request),
        host_v1.dispatch(&caller, @backingInt(sabi.Request.led_set), 0, 1, 0),
    );
    try std.testing.expectEqual(
        @backingInt(sabi.Status.unknown_request),
        host_v1.dispatch(&caller, @backingInt(sabi.Request.audio_config), arena.word(0), 0, 0),
    );

    const host_v2: sabi.VersionedDispatcher = .{
        .host_version = sabi.AbiVersion.v2_0,
        .legacy = legacy_fake.backend(),
        .ext = ext_fake.extBackend(),
    };
    try std.testing.expectEqual(@as(u32, 2), host_v2.dispatch(&caller, @backingInt(sabi.Request.api_version), 0, 0, 0));
    try std.testing.expectEqual(
        @backingInt(sabi.Status.ok),
        host_v2.dispatch(&caller, @backingInt(sabi.Request.led_set), 0, 1, 0),
    );
    try std.testing.expectEqual(
        @backingInt(sabi.Status.unknown_request),
        host_v2.dispatch(&caller, @backingInt(sabi.Request.watchdog_checkin), 1, 0, 0),
    );
    try std.testing.expectEqual(@as(u32, 0), ext_fake.calls);

    const host_v3: sabi.VersionedDispatcher = .{
        .host_version = sabi.AbiVersion.v3_0,
        .legacy = legacy_fake.backend(),
        .ext = ext_fake.extBackend(),
    };
    for ([_]u32{ 0, 26, 999, std.math.maxInt(u32) }) |bad_req| {
        try std.testing.expectEqual(
            @backingInt(sabi.Status.unknown_request),
            host_v3.dispatch(&caller, bad_req, 0, 0, 0),
        );
    }
}

test "v3 extended syscalls enforce pointer bounds, capabilities, and monotonic cap_drop" {
    var legacy_fake: LegacyFake = .{};
    var ext_fake: ExtFake = .{};
    var arena: Arena = .{};
    var outside: Arena = .{};

    var caller: sabi.CallerV3 = .{
        .app_id = "com.ra8.v3app",
        .app_abi = sabi.AbiVersion.v3_0,
        .capabilities = pkg.CapMask.audio | pkg.CapMask.net | pkg.CapMask.ipc | pkg.CapMask.camera,
        .owned = arena.owned(),
    };
    const host_v3: sabi.VersionedDispatcher = .{
        .host_version = sabi.AbiVersion.v3_0,
        .legacy = legacy_fake.backend(),
        .ext = ext_fake.extBackend(),
    };

    arena.at(sabi.AudioConfig, 0).* = .{ .sample_rate_hz = 48_000, .channels = 2, .bits_per_sample = 16 };
    try std.testing.expectEqual(
        @backingInt(sabi.Status.ok),
        host_v3.dispatch(&caller, @backingInt(sabi.Request.audio_config), arena.word(0), 0, 0),
    );
    try std.testing.expectEqual(@as(u32, 48_000), ext_fake.audio_rate);

    arena.at(sabi.AudioWrite, 32).* = .{ .buffer = arena.word(128), .len = 64, .written = 0 };
    try std.testing.expectEqual(
        @backingInt(sabi.Status.ok),
        host_v3.dispatch(&caller, @backingInt(sabi.Request.audio_write), arena.word(32), 0, 0),
    );
    try std.testing.expectEqual(@as(u32, 64), arena.at(sabi.AudioWrite, 32).written);

    const calls_before = ext_fake.calls;
    try std.testing.expectEqual(
        @backingInt(sabi.Status.bad_pointer),
        host_v3.dispatch(&caller, @backingInt(sabi.Request.audio_config), outside.word(0), 0, 0),
    );
    try std.testing.expectEqual(calls_before, ext_fake.calls);

    try std.testing.expectEqual(
        @backingInt(sabi.Status.ok),
        host_v3.dispatch(&caller, @backingInt(sabi.Request.net_socket), 1, arena.word(64), 0),
    );
    const sock = arena.at(u32, 64).*;
    try std.testing.expectEqual(@as(u32, 42), sock);

    arena.at(sabi.NetConnect, 80).* = .{ .socket_handle = sock, .ipv4 = 0x0A000001, .port = 443, .flags = 1 };
    try std.testing.expectEqual(
        @backingInt(sabi.Status.ok),
        host_v3.dispatch(&caller, @backingInt(sabi.Request.net_connect), arena.word(80), 0, 0),
    );
    try std.testing.expectEqual(@as(u16, 443), ext_fake.net_connected_port);

    arena.at(sabi.IpcMsg, 160).* = .{ .channel = 3, .buffer = arena.word(256), .len = 12, .done = 0 };
    try std.testing.expectEqual(
        @backingInt(sabi.Status.ok),
        host_v3.dispatch(&caller, @backingInt(sabi.Request.ipc_send), arena.word(160), 0, 0),
    );
    try std.testing.expectEqual(@as(u32, 3), ext_fake.ipc_last_channel);

    arena.at(sabi.CameraFrame, 200).* = .{ .buffer = arena.word(256), .len = 64 };
    try std.testing.expectEqual(
        @backingInt(sabi.Status.ok),
        host_v3.dispatch(&caller, @backingInt(sabi.Request.camera_grab), arena.word(200), 0, 0),
    );
    try std.testing.expectEqual(@as(u16, 16), arena.at(sabi.CameraFrame, 200).width);

    try std.testing.expectEqual(
        @backingInt(sabi.Status.ok),
        host_v3.dispatch(&caller, @backingInt(sabi.Request.watchdog_checkin), 77, 0, 0),
    );
    try std.testing.expectEqual(@as(u32, 1), caller.watchdog_checkins);
    try std.testing.expectEqual(@as(u32, 77), caller.last_checkin_seq);

    const reduced = pkg.CapMask.audio;
    try std.testing.expectEqual(
        @backingInt(sabi.Status.ok),
        host_v3.dispatch(&caller, @backingInt(sabi.Request.cap_drop), @truncate(reduced), 0, 0),
    );
    try std.testing.expectEqual(
        @backingInt(sabi.Status.denied),
        host_v3.dispatch(&caller, @backingInt(sabi.Request.net_connect), arena.word(80), 0, 0),
    );
    try std.testing.expectEqual(
        @backingInt(sabi.Status.denied),
        host_v3.dispatch(&caller, @backingInt(sabi.Request.cap_drop), @truncate(pkg.CapMask.audio | pkg.CapMask.net), 0, 0),
    );
}

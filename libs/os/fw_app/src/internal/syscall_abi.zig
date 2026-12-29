//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Versioned syscall ABI compatibility & version-skew negotiation layer
//! (`RA8FW-1808`).
//!
//! Guarantees append-only stability across ABI generations:
//! - v1.0: Requests 1..12 (`api_version` .. `touch_event`)
//! - v2.0: Request 13 (`led_set`), 4-bit capability mask (`0xF`)
//! - v3.0: Requests 14..25 (audio, net, ipc, camera, runtime `cap_drop`,
//!         `watchdog_checkin`), 64-bit capability mask (`CapMask.known`)
//!
//! Pure freestanding Zig, zero heap allocation.

const std = @import("std");
const legacy_abi = @import("api/types.zig");
const legacy_memory = @import("api/memory.zig");
const legacy_kernel = @import("api/kernel.zig");
const pkg = @import("package_v3.zig");

pub const CapMask = pkg.CapMask;
pub const Word = legacy_abi.Word;
pub const Status = legacy_abi.Status;

/// Semantic syscall ABI version pair `(major, minor)`.
pub const AbiVersion = struct {
    major: u16,
    minor: u16 = 0,

    pub const v1_0: AbiVersion = .{ .major = 1, .minor = 0 };
    pub const v2_0: AbiVersion = .{ .major = 2, .minor = 0 };
    pub const v3_0: AbiVersion = .{ .major = 3, .minor = 0 };
    pub const current: AbiVersion = .{
        .major = pkg.Format.abi_major_current,
        .minor = pkg.Format.abi_minor_current,
    };

    /// Pack as `(major << 16) | minor` for the `api_version_ext` / wire representation.
    pub fn encode(self: AbiVersion) u32 {
        return (@as(u32, self.major) << 16) | @as(u32, self.minor);
    }

    pub fn decode(raw: u32) AbiVersion {
        return .{
            .major = @intCast((raw >> 16) & 0xFFFF),
            .minor = @intCast(raw & 0xFFFF),
        };
    }

    /// True if `self` is greater than or equal to `other`.
    pub fn atLeast(self: AbiVersion, other: AbiVersion) bool {
        if (self.major != other.major) return self.major > other.major;
        return self.minor >= other.minor;
    }
};

/// Result of checking an app's declared minimum ABI against the running host.
pub const SkewVerdict = enum(u8) {
    compatible = 0,
    invalid_zero_version = 1,
    major_too_new = 2,
    minor_too_new = 3,
};

/// Negotiate whether a host running `host` can admit an app requiring `app_min`.
pub fn checkVersionSkew(app_min: AbiVersion, host: AbiVersion) SkewVerdict {
    if (app_min.major == 0) return .invalid_zero_version;
    if (app_min.major > host.major) return .major_too_new;
    if (app_min.major == host.major and app_min.minor > host.minor) return .minor_too_new;
    return .compatible;
}

/// Append-only syscall request numbers across ABI v1, v2, and v3.
pub const Request = enum(u32) {
    // v1.0 (frozen)
    api_version = 1,
    exit = 2,
    ticks = 3,
    sleep = 4,
    screen_info = 5,
    draw_rect = 6,
    draw_image = 7,
    file_open = 8,
    file_read = 9,
    file_write = 10,
    file_close = 11,
    touch_event = 12,
    // v2.0 (frozen)
    led_set = 13,
    // v3.0 (extended)
    audio_config = 14,
    audio_write = 15,
    net_socket = 16,
    net_connect = 17,
    net_send = 18,
    net_recv = 19,
    net_close = 20,
    ipc_send = 21,
    ipc_recv = 22,
    camera_grab = 23,
    cap_drop = 24,
    watchdog_checkin = 25,
    _,

    pub const last_v1: Request = .touch_event;
    pub const last_v2: Request = .led_set;
    pub const last_v3: Request = .watchdog_checkin;
};

// Pin exact identity with frozen v1/v2 request numbers in `api/types.zig`.
comptime {
    std.debug.assert(@backingInt(Request.api_version) == @backingInt(legacy_abi.Request.api_version));
    std.debug.assert(@backingInt(Request.exit) == @backingInt(legacy_abi.Request.exit));
    std.debug.assert(@backingInt(Request.ticks) == @backingInt(legacy_abi.Request.ticks));
    std.debug.assert(@backingInt(Request.sleep) == @backingInt(legacy_abi.Request.sleep));
    std.debug.assert(@backingInt(Request.screen_info) == @backingInt(legacy_abi.Request.screen_info));
    std.debug.assert(@backingInt(Request.draw_rect) == @backingInt(legacy_abi.Request.draw_rect));
    std.debug.assert(@backingInt(Request.draw_image) == @backingInt(legacy_abi.Request.draw_image));
    std.debug.assert(@backingInt(Request.file_open) == @backingInt(legacy_abi.Request.file_open));
    std.debug.assert(@backingInt(Request.file_read) == @backingInt(legacy_abi.Request.file_read));
    std.debug.assert(@backingInt(Request.file_write) == @backingInt(legacy_abi.Request.file_write));
    std.debug.assert(@backingInt(Request.file_close) == @backingInt(legacy_abi.Request.file_close));
    std.debug.assert(@backingInt(Request.touch_event) == @backingInt(legacy_abi.Request.touch_event));
    std.debug.assert(@backingInt(Request.led_set) == @backingInt(legacy_abi.Request.led_set));
    std.debug.assert(@backingInt(Request.last_v2) == @backingInt(legacy_abi.Request.last));
}

/// Wire argument structs for v3 syscalls (naturally aligned, little-endian).
pub const AudioConfig = extern struct {
    sample_rate_hz: u32 = 44_100,
    channels: u16 = 2,
    bits_per_sample: u16 = 16,
};

pub const AudioWrite = extern struct {
    buffer: Word = 0,
    len: u32 = 0,
    written: u32 = 0,
};

pub const NetConnect = extern struct {
    socket_handle: u32 = 0,
    ipv4: u32 = 0,
    port: u16 = 0,
    flags: u16 = 0, // bit 0 = TLS required
};

pub const NetIo = extern struct {
    socket_handle: u32 = 0,
    buffer: Word = 0,
    len: u32 = 0,
    done: u32 = 0,
};

pub const IpcMsg = extern struct {
    channel: u32 = 0,
    buffer: Word = 0,
    len: u32 = 0,
    done: u32 = 0,
};

pub const CameraFrame = extern struct {
    buffer: Word = 0,
    len: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u16 = 0, // 1 = RGB565, 2 = YUV422, 3 = GRAY8
    reserved: u16 = 0,
};

comptime {
    std.debug.assert(@sizeOf(AudioConfig) == 8);
    std.debug.assert(@offsetOf(AudioConfig, "channels") == 4);
    std.debug.assert(@offsetOf(AudioConfig, "bits_per_sample") == 6);
    std.debug.assert(@sizeOf(NetConnect) == 12);
    std.debug.assert(@offsetOf(NetConnect, "port") == 8);
    std.debug.assert(@offsetOf(NetConnect, "flags") == 10);
    std.debug.assert(@offsetOf(AudioWrite, "len") == @sizeOf(Word));
    std.debug.assert(@offsetOf(NetIo, "buffer") == @max(4, @alignOf(Word)));
    std.debug.assert(@offsetOf(IpcMsg, "buffer") == @max(4, @alignOf(Word)));
    std.debug.assert(@offsetOf(CameraFrame, "len") == @sizeOf(Word));
}

/// Minimum ABI version that introduced `req`.
pub fn minVersionFor(req_num: u32) ?AbiVersion {
    if (req_num == 0) return null;
    if (req_num <= @backingInt(Request.last_v1)) return AbiVersion.v1_0;
    if (req_num <= @backingInt(Request.last_v2)) return AbiVersion.v2_0;
    if (req_num <= @backingInt(Request.last_v3)) return AbiVersion.v3_0;
    return null;
}

/// Maximum valid request number supported by a host at `host_ver`.
pub fn maxRequestFor(host_ver: AbiVersion) u32 {
    if (host_ver.major >= 3) return @backingInt(Request.last_v3);
    if (host_ver.major == 2) return @backingInt(Request.last_v2);
    if (host_ver.major == 1) return @backingInt(Request.last_v1);
    return 0;
}

/// Return true if `req_num` is defined and served by a host at `host_ver`.
pub fn isSupportedOn(req_num: u32, host_ver: AbiVersion) bool {
    const intro = minVersionFor(req_num) orelse return false;
    return host_ver.atLeast(intro);
}

/// Capability mask bit(s) required for `req_num`.
pub fn requiredCapability(req_num: u32) u64 {
    const req: Request = @fromBackingInt(req_num);
    return switch (req) {
        .screen_info, .draw_rect, .draw_image, .touch_event => CapMask.display,
        .file_open, .file_read, .file_write, .file_close => CapMask.fs,
        .led_set => CapMask.led,
        .audio_config, .audio_write => CapMask.audio,
        .net_socket, .net_connect, .net_send, .net_recv, .net_close => CapMask.net,
        .ipc_send, .ipc_recv => CapMask.ipc,
        .camera_grab => CapMask.camera,
        .api_version, .exit, .ticks, .sleep, .cap_drop, .watchdog_checkin => CapMask.none,
        _ => CapMask.none,
    };
}

/// Extended caller state tracked by the v3 dispatcher.
pub const CallerV3 = struct {
    app_id: []const u8,
    app_abi: AbiVersion,
    capabilities: u64,
    owned: legacy_memory.Owned,
    watchdog_checkins: u32 = 0,
    last_checkin_seq: u32 = 0,
};

/// Extended backend hooks for v3 syscalls (optional: null returns `io_error` or `no_resource`).
pub const ExtBackend = struct {
    ctx: *anyopaque,
    audio_config: ?*const fn (ctx: *anyopaque, caller: *const CallerV3, cfg: AudioConfig) Status = null,
    audio_write: ?*const fn (ctx: *anyopaque, caller: *const CallerV3, pcm: []const u8, written: *u32) Status = null,
    net_socket: ?*const fn (ctx: *anyopaque, caller: *const CallerV3, proto: u32, handle_out: *u32) Status = null,
    net_connect: ?*const fn (ctx: *anyopaque, caller: *const CallerV3, conn: NetConnect) Status = null,
    net_send: ?*const fn (ctx: *anyopaque, caller: *const CallerV3, handle: u32, data: []const u8, done: *u32) Status = null,
    net_recv: ?*const fn (ctx: *anyopaque, caller: *const CallerV3, handle: u32, out: []u8, done: *u32) Status = null,
    net_close: ?*const fn (ctx: *anyopaque, caller: *const CallerV3, handle: u32) Status = null,
    ipc_send: ?*const fn (ctx: *anyopaque, caller: *const CallerV3, channel: u32, data: []const u8, done: *u32) Status = null,
    ipc_recv: ?*const fn (ctx: *anyopaque, caller: *const CallerV3, channel: u32, out: []u8, done: *u32) Status = null,
    camera_grab: ?*const fn (ctx: *anyopaque, caller: *const CallerV3, out: []u8, meta: *CameraFrame) Status = null,
};

/// Version-aware syscall dispatcher supporting v1/v2/v3 apps on a configured host ABI.
pub const VersionedDispatcher = struct {
    host_version: AbiVersion = AbiVersion.current,
    legacy: legacy_kernel.Backend,
    ext: ?ExtBackend = null,

    /// Dispatch a syscall request with strict version-skew, capability, and pointer checks.
    pub fn dispatch(
        self: *const VersionedDispatcher,
        caller: *CallerV3,
        request: u32,
        p1: Word,
        p2: Word,
        p3: Word,
    ) u32 {
        if (!isSupportedOn(request, self.host_version)) {
            return @backingInt(Status.unknown_request);
        }

        const req: Request = @fromBackingInt(request);
        if (req == .api_version) {
            // Preserve v1/v2 scalar generation response: return host major version.
            return @as(u32, self.host_version.major);
        }

        const need = requiredCapability(request);
        if ((caller.capabilities & need) != need) {
            return @backingInt(Status.denied);
        }

        // Delegate frozen v1/v2 requests (2..13) directly to `api/kernel.zig`.
        if (request <= @backingInt(Request.last_v2)) {
            const legacy_caller: legacy_kernel.Caller = .{
                .app_id = caller.app_id,
                .capabilities = @truncate(caller.capabilities & 0xF),
                .owned = caller.owned,
            };
            return legacy_kernel.dispatch(self.legacy, &legacy_caller, request, p1, p2, p3);
        }

        return @backingInt(self.dispatchV3(caller, req, p1, p2, p3));
    }

    fn dispatchV3(
        self: *const VersionedDispatcher,
        caller: *CallerV3,
        req: Request,
        p1: Word,
        p2: Word,
        p3: Word,
    ) Status {
        _ = p3;
        switch (req) {
            .cap_drop => {
                // p1 = low32, p2 = high32 of desired new mask; must be subset of current capabilities.
                const lo: u64 = @as(u32, @truncate(p1));
                const hi: u64 = @as(u32, @truncate(p2));
                const new_mask: u64 = lo | (hi << 32);
                if ((new_mask & ~CapMask.known) != 0) return .bad_argument;
                if ((new_mask & ~caller.capabilities) != 0) return .denied;
                caller.capabilities = new_mask;
                return .ok;
            },
            .watchdog_checkin => {
                caller.watchdog_checkins +|= 1;
                caller.last_checkin_seq = @truncate(p1);
                return .ok;
            },
            .audio_config => {
                const ext = self.ext orelse return .no_resource;
                const cb = ext.audio_config orelse return .no_resource;
                const cfg = take(AudioConfig, caller, p1) orelse return .bad_pointer;
                if (cfg.sample_rate_hz == 0 or cfg.channels == 0 or cfg.bits_per_sample == 0) return .bad_argument;
                return cb(ext.ctx, caller, cfg);
            },
            .audio_write => {
                const ext = self.ext orelse return .no_resource;
                const cb = ext.audio_write orelse return .no_resource;
                var blk = take(AudioWrite, caller, p1) orelse return .bad_pointer;
                const pcm = sliceBytes(caller, blk.buffer, blk.len) orelse return .bad_pointer;
                blk.written = 0;
                const st = cb(ext.ctx, caller, pcm, &blk.written);
                if (blk.written > blk.len) return .io_error;
                const put_st = put(AudioWrite, caller, p1, blk);
                return if (st != .ok) st else put_st;
            },
            .net_socket => {
                const ext = self.ext orelse return .no_resource;
                const cb = ext.net_socket orelse return .no_resource;
                if (!caller.owned.holdsFor(u32, p2)) return .bad_pointer;
                var handle: u32 = 0;
                const st = cb(ext.ctx, caller, @truncate(p1), &handle);
                if (st != .ok) return st;
                return put(u32, caller, p2, handle);
            },
            .net_connect => {
                const ext = self.ext orelse return .no_resource;
                const cb = ext.net_connect orelse return .no_resource;
                const conn = take(NetConnect, caller, p1) orelse return .bad_pointer;
                if (conn.port == 0) return .bad_argument;
                return cb(ext.ctx, caller, conn);
            },
            .net_send, .net_recv => {
                const ext = self.ext orelse return .no_resource;
                var blk = take(NetIo, caller, p1) orelse return .bad_pointer;
                const buf = sliceBytes(caller, blk.buffer, blk.len) orelse return .bad_pointer;
                blk.done = 0;
                const st = if (req == .net_send) blk_st: {
                    const cb = ext.net_send orelse return .no_resource;
                    break :blk_st cb(ext.ctx, caller, blk.socket_handle, buf, &blk.done);
                } else blk_st: {
                    const cb = ext.net_recv orelse return .no_resource;
                    break :blk_st cb(ext.ctx, caller, blk.socket_handle, buf, &blk.done);
                };
                if (blk.done > blk.len) return .io_error;
                const put_st = put(NetIo, caller, p1, blk);
                return if (st != .ok) st else put_st;
            },
            .net_close => {
                const ext = self.ext orelse return .no_resource;
                const cb = ext.net_close orelse return .no_resource;
                return cb(ext.ctx, caller, @truncate(p1));
            },
            .ipc_send, .ipc_recv => {
                const ext = self.ext orelse return .no_resource;
                var blk = take(IpcMsg, caller, p1) orelse return .bad_pointer;
                const buf = sliceBytes(caller, blk.buffer, blk.len) orelse return .bad_pointer;
                blk.done = 0;
                const st = if (req == .ipc_send) blk_st: {
                    const cb = ext.ipc_send orelse return .no_resource;
                    break :blk_st cb(ext.ctx, caller, blk.channel, buf, &blk.done);
                } else blk_st: {
                    const cb = ext.ipc_recv orelse return .no_resource;
                    break :blk_st cb(ext.ctx, caller, blk.channel, buf, &blk.done);
                };
                if (blk.done > blk.len) return .io_error;
                const put_st = put(IpcMsg, caller, p1, blk);
                return if (st != .ok) st else put_st;
            },
            .camera_grab => {
                const ext = self.ext orelse return .no_resource;
                const cb = ext.camera_grab orelse return .no_resource;
                var blk = take(CameraFrame, caller, p1) orelse return .bad_pointer;
                const buf = sliceBytes(caller, blk.buffer, blk.len) orelse return .bad_pointer;
                const st = cb(ext.ctx, caller, buf, &blk);
                if (st != .ok) return st;
                return put(CameraFrame, caller, p1, blk);
            },
            else => return .unknown_request,
        }
    }
};

fn take(comptime T: type, caller: *const CallerV3, address: Word) ?T {
    if (!caller.owned.holdsFor(T, address)) return null;
    const ptr: *const T = @ptrFromInt(address);
    return ptr.*;
}

fn put(comptime T: type, caller: *const CallerV3, address: Word, value: T) Status {
    if (!caller.owned.holdsFor(T, address)) return .bad_pointer;
    const ptr: *T = @ptrFromInt(address);
    ptr.* = value;
    return .ok;
}

fn sliceBytes(caller: *const CallerV3, address: Word, len: u32) ?[]u8 {
    if (!caller.owned.holds(address, len)) return null;
    const ptr: [*]u8 = @ptrFromInt(address);
    return ptr[0..len];
}

test "version skew matrix validates major/minor compatibility" {
    try std.testing.expectEqual(SkewVerdict.compatible, checkVersionSkew(AbiVersion.v1_0, AbiVersion.v3_0));
    try std.testing.expectEqual(SkewVerdict.compatible, checkVersionSkew(AbiVersion.v2_0, AbiVersion.v3_0));
    try std.testing.expectEqual(SkewVerdict.compatible, checkVersionSkew(AbiVersion.v3_0, AbiVersion.v3_0));
    try std.testing.expectEqual(SkewVerdict.major_too_new, checkVersionSkew(AbiVersion.v3_0, AbiVersion.v2_0));
    try std.testing.expectEqual(SkewVerdict.minor_too_new, checkVersionSkew(.{ .major = 3, .minor = 2 }, AbiVersion.v3_0));
    try std.testing.expectEqual(SkewVerdict.invalid_zero_version, checkVersionSkew(.{ .major = 0, .minor = 0 }, AbiVersion.v3_0));
    try std.testing.expect(!isSupportedOn(0, AbiVersion.v3_0));
    try std.testing.expect(isSupportedOn(13, AbiVersion.v2_0));
    try std.testing.expect(!isSupportedOn(14, AbiVersion.v2_0));
    try std.testing.expect(isSupportedOn(25, AbiVersion.v3_0));
}

const rt = @import("app_runtime.zig");
const api = rt.api;
const appimg_pack = rt.appimg_pack;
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

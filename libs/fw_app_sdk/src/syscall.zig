//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding typed syscall client for `.ra8app` SDK apps (`RA8FW-1807`).
//! Wraps both v1/v2 frozen syscalls (1..13) and v3 extended syscalls (14..25)
//! over a single pluggable trap function so apps run identically on Cortex-M85
//! (`SVC` / `_txm_module_application_request`) and in host test harnesses.

const std = @import("std");
const builtin = @import("builtin");
const rt = @import("app_runtime");

pub const abi = rt.api.abi;
pub const sabi = rt.syscall_compat;
pub const Word = abi.Word;
pub const Rect = abi.Rect;
pub const ScreenInfo = abi.ScreenInfo;
pub const TouchEvent = abi.TouchEvent;
pub const OpenFlag = abi.OpenFlag;
pub const AudioConfig = sabi.AudioConfig;
pub const NetConnect = sabi.NetConnect;
pub const CameraFrame = sabi.CameraFrame;

/// Signature of the low-level syscall trap entry point.
pub const EntryFn = *const fn (request: u32, p1: Word, p2: Word, p3: Word) callconv(.c) u32;

/// Typed errors mapped from syscall status words.
pub const Error = error{
    UnknownRequest,
    Denied,
    BadPointer,
    BadArgument,
    NotFound,
    IoError,
    NoResource,
    UnknownStatus,
};

/// Convert a status word into a Zig error (or void on `.ok`).
pub fn checkStatus(word: u32) Error!void {
    const st: abi.Status = @fromBackingInt(word);
    return switch (st) {
        .ok => {},
        .unknown_request => Error.UnknownRequest,
        .denied => Error.Denied,
        .bad_pointer => Error.BadPointer,
        .bad_argument => Error.BadArgument,
        .not_found => Error.NotFound,
        .io_error => Error.IoError,
        .no_resource => Error.NoResource,
        else => Error.UnknownStatus,
    };
}

/// ARMv8-M freestanding SVC trap entry (`svc #0` ABI: r0=request, r1=p1, r2=p2, r3=p3 -> r0=status).
/// On non-ARM hosts this returns `unknown_request` unless a host test entry is supplied.
pub fn targetTrap(request: u32, p1: Word, p2: Word, p3: Word) callconv(.c) u32 {
    if (comptime builtin.cpu.arch == .thumb and builtin.os.tag == .freestanding) {
        return asm volatile ("svc #0"
            : [ret] "={r0}" (-> u32),
            : [r0] "{r0}" (request),
              [r1] "{r1}" (p1),
              [r2] "{r2}" (p2),
              [r3] "{r3}" (p3),
            : .{ .memory = true });
    }
    return @backingInt(abi.Status.unknown_request);
}

/// Typed freestanding SDK client bound to `entry`.
pub fn Client(comptime entry: EntryFn) type {
    return struct {
        fn call(req: sabi.Request, p1: Word, p2: Word, p3: Word) u32 {
            return entry(@backingInt(req), p1, p2, p3);
        }

        fn addr(ptr: anytype) Word {
            return @intFromPtr(ptr);
        }

        pub fn apiVersion() u32 {
            return call(.api_version, 0, 0, 0);
        }

        pub fn exit(code: u32) Error!void {
            return checkStatus(call(.exit, code, 0, 0));
        }

        pub fn ticks() Error!u32 {
            var out: u32 = 0;
            try checkStatus(call(.ticks, addr(&out), 0, 0));
            return out;
        }

        pub fn sleep(ms: u32) Error!void {
            return checkStatus(call(.sleep, ms, 0, 0));
        }

        pub fn screenInfo() Error!ScreenInfo {
            var info: ScreenInfo = .{};
            try checkStatus(call(.screen_info, addr(&info), 0, 0));
            return info;
        }

        pub fn drawRect(rect: Rect, argb: u32) Error!void {
            return checkStatus(call(.draw_rect, addr(&rect), argb, 0));
        }

        pub fn drawImage(rect: Rect, pixels: []const u8) Error!void {
            return checkStatus(call(.draw_image, addr(&rect), addr(pixels.ptr), pixels.len));
        }

        pub fn fileOpen(path: []const u8, flags: u32) Error!u32 {
            var blk: abi.FileOpen = .{
                .path = addr(path.ptr),
                .path_len = @intCast(path.len),
                .flags = flags,
            };
            try checkStatus(call(.file_open, addr(&blk), 0, 0));
            return blk.handle;
        }

        pub fn fileRead(handle: u32, buf: []u8) Error!u32 {
            var blk: abi.FileIo = .{
                .handle = handle,
                .buffer = addr(buf.ptr),
                .len = @intCast(buf.len),
            };
            try checkStatus(call(.file_read, addr(&blk), 0, 0));
            return blk.done;
        }

        pub fn fileWrite(handle: u32, data: []const u8) Error!u32 {
            var blk: abi.FileIo = .{
                .handle = handle,
                .buffer = addr(data.ptr),
                .len = @intCast(data.len),
            };
            try checkStatus(call(.file_write, addr(&blk), 0, 0));
            return blk.done;
        }

        pub fn fileClose(handle: u32) Error!void {
            return checkStatus(call(.file_close, handle, 0, 0));
        }

        pub fn touchEvent() Error!?TouchEvent {
            var ev: TouchEvent = .{};
            const word = call(.touch_event, addr(&ev), 0, 0);
            if (word == @backingInt(abi.Status.no_event)) return null;
            try checkStatus(word);
            return ev;
        }

        pub fn ledSet(index: u32, on: bool) Error!void {
            return checkStatus(call(.led_set, index, @intFromBool(on), 0));
        }

        pub fn audioConfig(cfg: AudioConfig) Error!void {
            return checkStatus(call(.audio_config, addr(&cfg), 0, 0));
        }

        pub fn audioWrite(pcm: []const u8) Error!u32 {
            var blk: sabi.AudioWrite = .{
                .buffer = addr(pcm.ptr),
                .len = @intCast(pcm.len),
            };
            try checkStatus(call(.audio_write, addr(&blk), 0, 0));
            return blk.written;
        }

        pub fn netSocket(proto: u32) Error!u32 {
            var handle: u32 = 0;
            try checkStatus(call(.net_socket, proto, addr(&handle), 0));
            return handle;
        }

        pub fn netConnect(conn: NetConnect) Error!void {
            return checkStatus(call(.net_connect, addr(&conn), 0, 0));
        }

        pub fn netSend(handle: u32, data: []const u8) Error!u32 {
            var blk: sabi.NetIo = .{
                .socket_handle = handle,
                .buffer = addr(data.ptr),
                .len = @intCast(data.len),
            };
            try checkStatus(call(.net_send, addr(&blk), 0, 0));
            return blk.done;
        }

        pub fn netRecv(handle: u32, buf: []u8) Error!u32 {
            var blk: sabi.NetIo = .{
                .socket_handle = handle,
                .buffer = addr(buf.ptr),
                .len = @intCast(buf.len),
            };
            try checkStatus(call(.net_recv, addr(&blk), 0, 0));
            return blk.done;
        }

        pub fn netClose(handle: u32) Error!void {
            return checkStatus(call(.net_close, handle, 0, 0));
        }

        pub fn ipcSend(channel: u32, data: []const u8) Error!u32 {
            var blk: sabi.IpcMsg = .{
                .channel = channel,
                .buffer = addr(data.ptr),
                .len = @intCast(data.len),
            };
            try checkStatus(call(.ipc_send, addr(&blk), 0, 0));
            return blk.done;
        }

        pub fn ipcRecv(channel: u32, buf: []u8) Error!u32 {
            var blk: sabi.IpcMsg = .{
                .channel = channel,
                .buffer = addr(buf.ptr),
                .len = @intCast(buf.len),
            };
            try checkStatus(call(.ipc_recv, addr(&blk), 0, 0));
            return blk.done;
        }

        pub fn cameraGrab(buf: []u8) Error!CameraFrame {
            var blk: CameraFrame = .{
                .buffer = addr(buf.ptr),
                .len = @intCast(buf.len),
            };
            try checkStatus(call(.camera_grab, addr(&blk), 0, 0));
            return blk;
        }

        /// Permanently drop capabilities down to `new_mask`.
        pub fn capDrop(new_mask: u64) Error!void {
            const lo: Word = @truncate(new_mask & 0xFFFF_FFFF);
            const hi: Word = @truncate((new_mask >> 32) & 0xFFFF_FFFF);
            return checkStatus(call(.cap_drop, lo, hi, 0));
        }

        /// Notify the watchdog supervisor that this app is healthy.
        pub fn watchdogCheckin(seq: u32) Error!void {
            return checkStatus(call(.watchdog_checkin, seq, 0, 0));
        }
    };
}

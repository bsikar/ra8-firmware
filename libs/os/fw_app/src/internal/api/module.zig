//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The module's side of `fw_app_api_t`: a typed surface of thin shims, each
//! forwarding via the RMOD SVC #2 `app_request` syscall (or a fake request
//! handler injected in host tests). Nothing here runs kernel code or knows a
//! kernel address.

const std = @import("std");
const builtin = @import("builtin");

/// The ABI both sides agree on, exported for the modules that bind the
/// shims: the request numbers, the structs, the status codes (RA8FW-1023).
pub const abi = @import("types.zig");

const Status = abi.Status;
const Word = abi.Word;

pub const RequestFn = *const fn (request: u32, p1: Word, p2: Word, p3: Word) callconv(.c) u32;

const AppRequestFrame = extern struct {
    request: u32 = 0,
    arg0: u32 = 0,
    arg1: u32 = 0,
    arg2: u32 = 0,
};

const is_armv8m_target = builtin.target.cpu.arch == .thumb and builtin.target.os.tag == .freestanding;

fn moduleAppRequest(request: u32, p1: Word, p2: Word, p3: Word) callconv(.c) u32 {
    if (comptime is_armv8m_target) {
        const frame = AppRequestFrame{
            .request = request,
            .arg0 = @truncate(p1),
            .arg1 = @truncate(p2),
            .arg2 = @truncate(p3),
        };
        const rc = asm volatile ("svc #2"
            : [ret] "={r0}" (-> i32),
            : [k] "{r0}" (@as(u32, 12)), // SyscallKind.app_request
              [a0] "{r1}" (@intFromPtr(&frame)),
              [a1] "{r2}" (@as(u32, @sizeOf(AppRequestFrame))),
              [a2] "{r3}" (@as(u32, 0)),
            : .{ .memory = true, .r12 = true, .lr = true });
        return @bitCast(rc);
    }
    return 0;
}

/// The entry point a RMOD module binds: RMOD `SVC #2` `app_request`.
pub const target: RequestFn = &moduleAppRequest;

/// Errors a call can come back with, one per non-`ok` status.
pub const Error = error{
    UnknownRequest,
    Denied,
    BadPointer,
    BadArgument,
    NotFound,
    IoError,
    NoResource,
    Unexpected,
};

/// Map a status word onto `Error`. `no_event` is not an error and is handled
/// by `touchEvent` before this is reached.
pub fn check(word: u32) Error!void {
    return switch (@as(Status, @fromBackingInt(@intCast(word)))) {
        .ok => {},
        .unknown_request => Error.UnknownRequest,
        .denied => Error.Denied,
        .bad_pointer => Error.BadPointer,
        .bad_argument => Error.BadArgument,
        .not_found => Error.NotFound,
        .io_error => Error.IoError,
        .no_resource => Error.NoResource,
        else => Error.Unexpected,
    };
}

fn addr(pointer: anytype) Word {
    return @intFromPtr(pointer);
}

/// The API over one request entry point.
pub fn Api(comptime request: RequestFn) type {
    return struct {
        fn call(req: abi.Request, p1: Word, p2: Word, p3: Word) u32 {
            return request(@backingInt(req), p1, p2, p3);
        }

        pub fn apiVersion() u32 {
            return call(.api_version, 0, 0, 0);
        }

        pub fn exit(code: u32) Error!void {
            return check(call(.exit, code, 0, 0));
        }

        pub fn ticks() Error!u32 {
            var now: u32 = 0;
            try check(call(.ticks, addr(&now), 0, 0));
            return now;
        }

        pub fn sleep(ms: u32) Error!void {
            return check(call(.sleep, ms, 0, 0));
        }

        pub fn screenInfo() Error!abi.ScreenInfo {
            var info: abi.ScreenInfo = .{};
            try check(call(.screen_info, addr(&info), 0, 0));
            return info;
        }

        pub fn drawRect(rect: abi.Rect, argb: u32) Error!void {
            return check(call(.draw_rect, addr(&rect), argb, 0));
        }

        pub fn drawImage(rect: abi.Rect, pixels: []const u8) Error!void {
            return check(call(.draw_image, addr(&rect), addr(pixels.ptr), pixels.len));
        }

        pub fn fileOpen(path: []const u8, flags: u32) Error!u32 {
            var block: abi.FileOpen = .{ .path = addr(path.ptr), .path_len = @intCast(path.len), .flags = flags };
            try check(call(.file_open, addr(&block), 0, 0));
            return block.handle;
        }

        pub fn fileRead(handle: u32, buffer: []u8) Error!u32 {
            var block: abi.FileIo = .{ .handle = handle, .buffer = addr(buffer.ptr), .len = @intCast(buffer.len) };
            try check(call(.file_read, addr(&block), 0, 0));
            return block.done;
        }

        pub fn fileWrite(handle: u32, bytes: []const u8) Error!u32 {
            var block: abi.FileIo = .{ .handle = handle, .buffer = addr(bytes.ptr), .len = @intCast(bytes.len) };
            try check(call(.file_write, addr(&block), 0, 0));
            return block.done;
        }

        pub fn fileClose(handle: u32) Error!void {
            return check(call(.file_close, handle, 0, 0));
        }

        pub fn touchEvent() Error!?abi.TouchEvent {
            var event: abi.TouchEvent = .{};
            const word = call(.touch_event, addr(&event), 0, 0);
            if (word == @backingInt(Status.no_event)) return null;
            try check(word);
            return event;
        }

        pub fn ledSet(index: u32, on: bool) Error!void {
            return check(call(.led_set, index, @intFromBool(on), 0));
        }
    };
}

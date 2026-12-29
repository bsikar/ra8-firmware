//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_app_api_t`, the calls a loaded module makes into the resident image
//! (RA8FW-294). `abi` is what both sides agree on, `module` is the module's
//! typed shims, and `kernel` is the resident image's checked dispatch.

pub const abi = @import("api/types.zig");
pub const memory = @import("api/memory.zig");
pub const sandbox = @import("api/sandbox.zig");
pub const kernel = @import("api/kernel.zig");
pub const module = @import("api/module.zig");
pub const appimg = @import("appimg.zig");

test "the API generation is the one the .fwapp header admits against" {
    try std.testing.expectEqual(api.appimg.Format.api_version_current, abi.version);
    reset(Capability.none);
    try std.testing.expectEqual(abi.version, App.apiVersion());
}

const std = @import("std");
const api = @This();
const Capability = appimg.Capability;

const fake = struct {
    pub const Fake = struct {
        calls: u32 = 0,
        exited: ?u32 = null,
        slept: u32 = 0,
        filled: ?abi.Rect = null,
        colour: u32 = 0,
        blitted: usize = 0,
        opened: [64]u8 = undefined,
        opened_len: usize = 0,
        file: [32]u8 = @splat(0),
        file_len: usize = 0,
        open_handle: ?u32 = null,
        queued: ?abi.TouchEvent = null,
        led_index: ?u32 = null,
        led_on: bool = false,

        pub const handle: u32 = 7;
        pub const screen = abi.ScreenInfo{ .width = 32, .height = 16, .bytes_per_pixel = 4 };

        fn of(ctx: *anyopaque) *Fake {
            const self: *Fake = @ptrCast(@alignCast(ctx));
            self.calls += 1;
            return self;
        }

        fn exitFn(ctx: *anyopaque, _: *const kernel.Caller, code: u32) void {
            of(ctx).exited = code;
        }

        fn ticksFn(ctx: *anyopaque, _: *const kernel.Caller) u32 {
            _ = of(ctx);
            return 1234;
        }

        fn sleepFn(ctx: *anyopaque, _: *const kernel.Caller, ms: u32) void {
            of(ctx).slept = ms;
        }

        fn screenFn(ctx: *anyopaque, _: *const kernel.Caller) abi.ScreenInfo {
            // Asked by the kernel to bound a rectangle; not a call of its own.
            _ = ctx;
            return screen;
        }

        fn fillFn(ctx: *anyopaque, _: *const kernel.Caller, rect: abi.Rect, argb: u32) abi.Status {
            const self = of(ctx);
            self.filled = rect;
            self.colour = argb;
            return .ok;
        }

        fn blitFn(ctx: *anyopaque, _: *const kernel.Caller, _: abi.Rect, pixels: []const u8) abi.Status {
            of(ctx).blitted = pixels.len;
            return .ok;
        }

        fn openFn(ctx: *anyopaque, _: *const kernel.Caller, path: []const u8, _: u32, out: *u32) abi.Status {
            const self = of(ctx);
            @memcpy(self.opened[0..path.len], path);
            self.opened_len = path.len;
            self.open_handle = handle;
            out.* = handle;
            return .ok;
        }

        fn readFn(ctx: *anyopaque, _: *const kernel.Caller, h: u32, buffer: []u8, done: *u32) abi.Status {
            const self = of(ctx);
            if (self.open_handle != h) return .not_found;
            const n = @min(buffer.len, self.file_len);
            @memcpy(buffer[0..n], self.file[0..n]);
            done.* = @intCast(n);
            return .ok;
        }

        fn writeFn(ctx: *anyopaque, _: *const kernel.Caller, h: u32, bytes: []const u8, done: *u32) abi.Status {
            const self = of(ctx);
            if (self.open_handle != h) return .not_found;
            const n = @min(bytes.len, self.file.len);
            @memcpy(self.file[0..n], bytes[0..n]);
            self.file_len = n;
            done.* = @intCast(n);
            return .ok;
        }

        fn closeFn(ctx: *anyopaque, _: *const kernel.Caller, h: u32) abi.Status {
            const self = of(ctx);
            if (self.open_handle != h) return .not_found;
            self.open_handle = null;
            return .ok;
        }

        fn touchFn(ctx: *anyopaque, _: *const kernel.Caller, event: *abi.TouchEvent) abi.Status {
            const self = of(ctx);
            event.* = self.queued orelse return .no_event;
            self.queued = null;
            return .ok;
        }

        fn ledFn(ctx: *anyopaque, _: *const kernel.Caller, index: u32, on: bool) abi.Status {
            const self = of(ctx);
            if (index >= 3) return .bad_argument;
            self.led_index = index;
            self.led_on = on;
            return .ok;
        }

        pub fn backend(self: *Fake) kernel.Backend {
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

        pub fn openedPath(self: *const Fake) []const u8 {
            return self.opened[0..self.opened_len];
        }
    };

    /// Module memory for a test: a buffer the caller's data region covers
    /// exactly, so anything outside it is not the module's.
    pub const Arena = struct {
        bytes: [512]u8 align(16) = @splat(0),

        pub fn owned(self: *Arena) api.memory.Owned {
            const start = @intFromPtr(&self.bytes);
            return .{ .data = .{ .start = start, .end = start + self.bytes.len } };
        }

        /// A `T` at `offset` into the arena.
        pub fn at(self: *Arena, comptime T: type, offset: usize) *T {
            return @ptrCast(@alignCast(&self.bytes[offset]));
        }

        pub fn word(self: *Arena, offset: usize) abi.Word {
            return @intFromPtr(&self.bytes[offset]);
        }
    };

    pub const all = api.appimg.Capability.display | api.appimg.Capability.storage | api.appimg.Capability.led;

    pub fn caller(arena: *Arena, capabilities: u32) kernel.Caller {
        return .{ .app_id = "com.example.notes", .capabilities = capabilities, .owned = arena.owned() };
    }

    pub fn status(word: u32) abi.Status {
        return @fromBackingInt(@intCast(word));
    }
};

/// What the fake entry point dispatches to. The shims put their argument
/// blocks on the stack, so the module's region here is the whole address
/// space; the refusal tests pin the region down.
var live_backend: fake.Fake = .{};
var live_caps: u32 = fake.all;

fn entry(request: u32, p1: abi.Word, p2: abi.Word, p3: abi.Word) u32 {
    const caller: kernel.Caller = .{
        .app_id = "com.example.notes",
        .capabilities = live_caps,
        .owned = .{ .data = .{ .start = 1, .end = std.math.maxInt(abi.Word) } },
    };
    return kernel.dispatch(live_backend.backend(), &caller, request, p1, p2, p3);
}

const App = api.module.Api(&entry);

fn reset(caps: u32) void {
    live_backend = .{};
    live_caps = caps;
}

test "request numbers are append-only from one and never zero" {
    try std.testing.expectEqual(@as(u32, 1), @backingInt(abi.Request.api_version));
    try std.testing.expectEqual(@as(u32, 13), @backingInt(abi.Request.last));
    try std.testing.expect(!kernel.known(0));
    try std.testing.expect(kernel.known(@backingInt(abi.Request.last)));
}

test "the lifecycle shims reach the backend" {
    reset(Capability.none);
    try std.testing.expectEqual(@as(u32, 1234), try App.ticks());
    try App.sleep(25);
    try std.testing.expectEqual(@as(u32, 25), live_backend.slept);
    try App.exit(0);
    try std.testing.expectEqual(@as(?u32, 0), live_backend.exited);
}

test "a module draws into its region" {
    reset(Capability.display);
    const info = try App.screenInfo();
    try std.testing.expectEqual(fake.Fake.screen, info);

    try App.drawRect(.{ .x = 30, .y = 14, .w = 2, .h = 2 }, 0xff112233);
    try std.testing.expectEqual(abi.Rect{ .x = 30, .y = 14, .w = 2, .h = 2 }, live_backend.filled.?);
    try std.testing.expectEqual(@as(u32, 0xff112233), live_backend.colour);

    var pixels: [3 * 2 * 4]u8 = undefined;
    @memset(&pixels, 0xaa);
    try App.drawImage(.{ .x = 1, .y = 1, .w = 3, .h = 2 }, &pixels);
    try std.testing.expectEqual(pixels.len, live_backend.blitted);

    try std.testing.expectError(api.module.Error.BadArgument, App.drawRect(.{ .x = 31, .w = 2, .h = 1 }, 0));
}

test "a module's files live under its own directory and round-trip" {
    reset(Capability.storage);
    const handle = try App.fileOpen("notes/today.txt", abi.OpenFlag.write | abi.OpenFlag.create);
    try std.testing.expectEqual(fake.Fake.handle, handle);
    try std.testing.expectEqualStrings("/apps/com.example.notes/notes/today.txt", live_backend.openedPath());

    try std.testing.expectEqual(@as(u32, 5), try App.fileWrite(handle, "hello"));
    var back: [16]u8 = undefined;
    const got = try App.fileRead(handle, &back);
    try std.testing.expectEqualStrings("hello", back[0..got]);
    try App.fileClose(handle);
    try std.testing.expectError(api.module.Error.NotFound, App.fileClose(handle));

    try std.testing.expectError(api.module.Error.BadArgument, App.fileOpen("../escape", abi.OpenFlag.read));
}

test "a module without the capability gets Denied from the shim" {
    reset(Capability.display);
    try std.testing.expectError(api.module.Error.Denied, App.fileOpen("a", abi.OpenFlag.read));
    try std.testing.expectError(api.module.Error.Denied, App.ledSet(0, true));
    reset(Capability.storage);
    try std.testing.expectError(api.module.Error.Denied, App.screenInfo());
    try std.testing.expectError(api.module.Error.Denied, App.touchEvent());
    try std.testing.expectError(api.module.Error.Denied, App.ledSet(0, true));
}

test "a module with the led capability drives an LED" {
    reset(Capability.led);
    try App.ledSet(0, true);
    try std.testing.expectEqual(@as(?u32, 0), live_backend.led_index);
    try std.testing.expect(live_backend.led_on);

    try App.ledSet(0, false);
    try std.testing.expectEqual(@as(?u32, 0), live_backend.led_index);
    try std.testing.expect(!live_backend.led_on);

    try std.testing.expectError(api.module.Error.BadArgument, App.ledSet(3, true));
}

test "touch events come one at a time and an empty queue is not an error" {
    reset(Capability.display);
    try std.testing.expectEqual(@as(?abi.TouchEvent, null), try App.touchEvent());
    live_backend.queued = .{ .kind = .press, .x = 4, .y = 9 };
    const event = (try App.touchEvent()).?;
    try std.testing.expectEqual(abi.TouchEvent.Kind.press, event.kind);
    try std.testing.expectEqual(@as(u16, 9), event.y);
    try std.testing.expectEqual(@as(?abi.TouchEvent, null), try App.touchEvent());
}

test "the sandbox joins only a checked app id and path" {
    var out: [api.sandbox.joined_max]u8 = undefined;
    try std.testing.expectEqualStrings("/apps/notes/a/b.txt", try api.sandbox.join(&out, "notes", "a/b.txt"));
    try std.testing.expectError(api.sandbox.Error.BadPath, api.sandbox.join(&out, "../x", "a"));
    try std.testing.expectError(api.sandbox.Error.BadPath, api.sandbox.join(&out, "a/b", "a"));
    try std.testing.expectError(api.sandbox.Error.BadPath, api.sandbox.join(&out, "", "a"));
    const longest: [api.sandbox.app_id_max]u8 = @splat('x');
    const path: [abi.path_max]u8 = @splat('y');
    try std.testing.expectEqual(api.sandbox.joined_max, (try api.sandbox.join(&out, &longest, &path)).len);
}

fn req(r: abi.Request) u32 {
    return @backingInt(r);
}

fn refused(backend: *fake.Fake, want: abi.Status, word: u32) !void {
    try std.testing.expectEqual(want, fake.status(word));
    try std.testing.expectEqual(@as(u32, 0), backend.calls);
}

test "a request number this generation does not serve is refused" {
    var arena: fake.Arena = .{};
    var backend: fake.Fake = .{};
    const caller = fake.caller(&arena, fake.all);
    for ([_]u32{ 0, req(abi.Request.last) + 1, 0xffff, 0xffff_ffff }) |number| {
        try refused(&backend, .unknown_request, kernel.dispatch(backend.backend(), &caller, number, 0, 0, 0));
    }
}

test "a call whose capability the manifest does not hold is denied before its pointers are read" {
    var arena: fake.Arena = .{};
    var backend: fake.Fake = .{};
    const display_only = fake.caller(&arena, Capability.display);
    const storage_only = fake.caller(&arena, Capability.storage);
    const nothing = fake.caller(&arena, Capability.none);
    // Pointer words of zero: a capability refusal must come first.
    for ([_]abi.Request{ .file_open, .file_read, .file_write, .file_close }) |r| {
        try refused(&backend, .denied, kernel.dispatch(backend.backend(), &display_only, req(r), 0, 0, 0));
        try refused(&backend, .denied, kernel.dispatch(backend.backend(), &nothing, req(r), 0, 0, 0));
    }
    for ([_]abi.Request{ .screen_info, .draw_rect, .draw_image, .touch_event }) |r| {
        try refused(&backend, .denied, kernel.dispatch(backend.backend(), &storage_only, req(r), 0, 0, 0));
        try refused(&backend, .denied, kernel.dispatch(backend.backend(), &nothing, req(r), 0, 0, 0));
    }
    try refused(&backend, .denied, kernel.dispatch(backend.backend(), &display_only, req(.led_set), 0, 1, 0));
    try refused(&backend, .denied, kernel.dispatch(backend.backend(), &storage_only, req(.led_set), 0, 1, 0));
    try refused(&backend, .denied, kernel.dispatch(backend.backend(), &nothing, req(.led_set), 0, 1, 0));
}

test "the lifecycle calls need no capability" {
    var arena: fake.Arena = .{};
    var backend: fake.Fake = .{};
    const nothing = fake.caller(&arena, Capability.none);
    try std.testing.expectEqual(abi.version, kernel.dispatch(backend.backend(), &nothing, req(.api_version), 0, 0, 0));
    try std.testing.expectEqual(abi.Status.ok, fake.status(kernel.dispatch(backend.backend(), &nothing, req(.sleep), 5, 0, 0)));
    try std.testing.expectEqual(abi.Status.ok, fake.status(kernel.dispatch(backend.backend(), &nothing, req(.ticks), arena.word(0), 0, 0)));
    try std.testing.expectEqual(abi.Status.ok, fake.status(kernel.dispatch(backend.backend(), &nothing, req(.exit), 3, 0, 0)));
    try std.testing.expectEqual(@as(?u32, 3), backend.exited);
}

test "a pointer outside the module, straddling its end, null, wrapping or misaligned is refused" {
    var arena: fake.Arena = .{};
    var outside: fake.Arena = .{};
    var backend: fake.Fake = .{};
    const caller = fake.caller(&arena, fake.all);
    const end = arena.word(0) + arena.bytes.len;
    const words = [_]abi.Word{
        0, // null
        outside.word(0), // another buffer entirely
        end - 4, // the last 4 bytes: an 8-byte Rect runs past the end
        end, // one past the end
        std.math.maxInt(abi.Word) - 3, // the range wraps
        arena.word(1), // not aligned for the struct
    };
    for (words) |w| {
        try refused(&backend, .bad_pointer, kernel.dispatch(backend.backend(), &caller, req(.draw_rect), w, 0, 0));
        try refused(&backend, .bad_pointer, kernel.dispatch(backend.backend(), &caller, req(.screen_info), w, 0, 0));
        try refused(&backend, .bad_pointer, kernel.dispatch(backend.backend(), &caller, req(.file_open), w, 0, 0));
    }
    // A 4-byte out word: its last legal home is `end - 4`, so straddle at `end - 2`.
    for ([_]abi.Word{ 0, outside.word(0), end - 2, end, arena.word(2) }) |w| {
        try refused(&backend, .bad_pointer, kernel.dispatch(backend.backend(), &caller, req(.ticks), w, 0, 0));
    }
}

test "a buffer an argument block names outside the module is refused" {
    var arena: fake.Arena = .{};
    var outside: fake.Arena = .{};
    var backend: fake.Fake = .{};
    const caller = fake.caller(&arena, fake.all);

    arena.at(abi.FileIo, 0).* = .{ .handle = fake.Fake.handle, .buffer = outside.word(0), .len = 8 };
    try refused(&backend, .bad_pointer, kernel.dispatch(backend.backend(), &caller, req(.file_read), arena.word(0), 0, 0));
    try refused(&backend, .bad_pointer, kernel.dispatch(backend.backend(), &caller, req(.file_write), arena.word(0), 0, 0));

    // In range at the start, past the end by one byte.
    arena.at(abi.FileIo, 0).* = .{ .handle = fake.Fake.handle, .buffer = arena.word(500), .len = 13 };
    try refused(&backend, .bad_pointer, kernel.dispatch(backend.backend(), &caller, req(.file_read), arena.word(0), 0, 0));

    arena.at(abi.FileOpen, 0).* = .{ .path = outside.word(0), .path_len = 4, .flags = abi.OpenFlag.read };
    try refused(&backend, .bad_pointer, kernel.dispatch(backend.backend(), &caller, req(.file_open), arena.word(0), 0, 0));

    arena.at(abi.Rect, 0).* = .{ .w = 1, .h = 1 };
    try refused(&backend, .bad_pointer, kernel.dispatch(backend.backend(), &caller, req(.draw_image), arena.word(0), outside.word(0), 4));
}

test "a rectangle off the region, an empty one, or pixels of the wrong size are refused" {
    var arena: fake.Arena = .{};
    var backend: fake.Fake = .{};
    const caller = fake.caller(&arena, fake.all);
    const rects = [_]abi.Rect{
        .{ .x = 0, .y = 0, .w = 33, .h = 1 },
        .{ .x = 31, .y = 0, .w = 2, .h = 1 },
        .{ .x = 0, .y = 15, .w = 1, .h = 2 },
        .{ .x = 0xffff, .y = 0, .w = 0xffff, .h = 1 },
        .{ .x = 0, .y = 0, .w = 0, .h = 4 },
    };
    for (rects) |rect| {
        arena.at(abi.Rect, 0).* = rect;
        try refused(&backend, .bad_argument, kernel.dispatch(backend.backend(), &caller, req(.draw_rect), arena.word(0), 0xff00ff00, 0));
    }
    arena.at(abi.Rect, 0).* = .{ .w = 2, .h = 2 };
    // 2 x 2 at 4 bytes a pixel is 16 bytes; 12 and 20 are refused.
    for ([_]abi.Word{ 12, 20 }) |len| {
        try refused(&backend, .bad_argument, kernel.dispatch(backend.backend(), &caller, req(.draw_image), arena.word(0), arena.word(64), len));
    }
}

test "open flags, path lengths and paths that leave the module's directory are refused" {
    var arena: fake.Arena = .{};
    var backend: fake.Fake = .{};
    const caller = fake.caller(&arena, fake.all);
    const paths = [_][]const u8{ "../other/x", "/etc/passwd", "a//b", "./a", "a/", "a\\b", "c:x", "a b", "notes/..", "" };
    for (paths) |path| {
        @memcpy(arena.bytes[128..][0..path.len], path);
        arena.at(abi.FileOpen, 0).* = .{ .path = arena.word(128), .path_len = @intCast(path.len), .flags = abi.OpenFlag.read };
        try refused(&backend, .bad_argument, kernel.dispatch(backend.backend(), &caller, req(.file_open), arena.word(0), 0, 0));
    }
    @memcpy(arena.bytes[128..][0..5], "a.txt");
    for ([_]u32{ 0, abi.OpenFlag.create, 0x8 | abi.OpenFlag.read }) |flags| {
        arena.at(abi.FileOpen, 0).* = .{ .path = arena.word(128), .path_len = 5, .flags = flags };
        try refused(&backend, .bad_argument, kernel.dispatch(backend.backend(), &caller, req(.file_open), arena.word(0), 0, 0));
    }
    arena.at(abi.FileOpen, 0).* = .{ .path = arena.word(128), .path_len = abi.path_max + 1, .flags = abi.OpenFlag.read };
    try refused(&backend, .bad_argument, kernel.dispatch(backend.backend(), &caller, req(.file_open), arena.word(0), 0, 0));
}

test "a word too wide for its argument is refused" {
    if (@sizeOf(abi.Word) <= 4) return error.SkipZigTest;
    var arena: fake.Arena = .{};
    var backend: fake.Fake = .{};
    const caller = fake.caller(&arena, fake.all);
    const wide: abi.Word = @as(abi.Word, std.math.maxInt(u32)) + 1;
    try refused(&backend, .bad_argument, kernel.dispatch(backend.backend(), &caller, req(.exit), wide, 0, 0));
    try refused(&backend, .bad_argument, kernel.dispatch(backend.backend(), &caller, req(.sleep), wide, 0, 0));
    try refused(&backend, .bad_argument, kernel.dispatch(backend.backend(), &caller, req(.file_close), wide, 0, 0));
    try refused(&backend, .bad_argument, kernel.dispatch(backend.backend(), &caller, req(.led_set), wide, 1, 0));
    try refused(&backend, .bad_argument, kernel.dispatch(backend.backend(), &caller, req(.led_set), 0, wide, 0));
    try refused(&backend, .bad_argument, kernel.dispatch(backend.backend(), &caller, req(.led_set), 0, 2, 0));
}

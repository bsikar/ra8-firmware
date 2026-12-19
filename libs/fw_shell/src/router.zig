//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded zero-heap screen router with history stack and passcode lock guard.

const std = @import("std");
const input_mod = @import("input.zig");

pub const ActionKind = input_mod.ActionKind;

pub const ScreenOutcome = struct {
    kind: ActionKind = .ignored,
    target: ?ScreenId = null,

    pub const ignored: ScreenOutcome = .{ .kind = .ignored };
    pub const redraw: ScreenOutcome = .{ .kind = .redraw };
    pub const pop: ScreenOutcome = .{ .kind = .pop };
    pub const lock_req: ScreenOutcome = .{ .kind = .lock_requested };
    pub const unlocked: ScreenOutcome = .{ .kind = .unlock_succeeded };

    pub fn navigate(screen: ScreenId) ScreenOutcome {
        return .{ .kind = .navigate, .target = screen };
    }
};

pub const ScreenId = enum(u8) {
    home,
    library,
    file_browser,
    reader,
    audio,
    settings,
    sync,
    ota,
    passcode_lock,

    pub fn title(self: ScreenId) []const u8 {
        return switch (self) {
            .home => "RA8 Shell",
            .library => "Library Shelf",
            .file_browser => "File Browser",
            .reader => "Reader",
            .audio => "Audio Player",
            .settings => "Settings",
            .sync => "Wi-Fi & OPDS Sync",
            .ota => "OTA Update",
            .passcode_lock => "Passcode Lock",
        };
    }
};

pub const Router = struct {
    pub const max_depth: usize = 16;

    stack: [max_depth]ScreenId = @splat(.home),
    depth: usize = 1,
    locked: bool = false,
    transitions: u32 = 0,

    pub fn init(initial: ScreenId) Router {
        var r = Router{};
        r.stack[0] = initial;
        r.depth = 1;
        return r;
    }

    pub fn active(self: *const Router) ScreenId {
        if (self.locked) return .passcode_lock;
        return self.stack[self.depth - 1];
    }

    pub fn underlying(self: *const Router) ScreenId {
        return self.stack[self.depth - 1];
    }

    pub fn push(self: *Router, screen: ScreenId) void {
        if (screen == .passcode_lock) {
            self.lock();
            return;
        }
        if (self.stack[self.depth - 1] == screen) return;
        if (self.depth < max_depth) {
            self.stack[self.depth] = screen;
            self.depth += 1;
        } else {
            // Shift oldest entries left while keeping root home at index 0.
            var i: usize = 1;
            while (i + 1 < max_depth) : (i += 1) {
                self.stack[i] = self.stack[i + 1];
            }
            self.stack[max_depth - 1] = screen;
        }
        self.transitions += 1;
    }

    pub fn pop(self: *Router) bool {
        if (self.locked or self.depth <= 1) return false;
        self.depth -= 1;
        self.transitions += 1;
        return true;
    }

    pub fn replace(self: *Router, screen: ScreenId) void {
        if (screen == .passcode_lock) {
            self.lock();
            return;
        }
        self.stack[self.depth - 1] = screen;
        self.transitions += 1;
    }

    pub fn resetHome(self: *Router) void {
        self.stack[0] = .home;
        self.depth = 1;
        self.transitions += 1;
    }

    pub fn lock(self: *Router) void {
        if (!self.locked) {
            self.locked = true;
            self.transitions += 1;
        }
    }

    pub fn unlock(self: *Router) void {
        if (self.locked) {
            self.locked = false;
            self.transitions += 1;
        }
    }
};

// --- tests ---

test "router manages push/pop stack and lock overlay restoration" {
    var r = Router.init(.home);
    try std.testing.expectEqual(ScreenId.home, r.active());
    r.push(.library);
    r.push(.reader);
    try std.testing.expectEqual(ScreenId.reader, r.active());
    try std.testing.expectEqual(@as(usize, 3), r.depth);

    r.lock();
    try std.testing.expectEqual(ScreenId.passcode_lock, r.active());
    try std.testing.expect(!r.pop());

    r.unlock();
    try std.testing.expectEqual(ScreenId.reader, r.active());
    try std.testing.expect(r.pop());
    try std.testing.expectEqual(ScreenId.library, r.active());
    r.resetHome();
    try std.testing.expectEqual(ScreenId.home, r.active());
    try std.testing.expectEqual(@as(usize, 1), r.depth);
}

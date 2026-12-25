//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Sample `.fwapp` #4: Hex Viewer (`RA8FW-1807`).
//! Freestanding, zero-heap sandboxed file inspector displaying offset,
//! 8-byte hex rows, printable ASCII gutter, swipe/button scrolling, and
//! a byte/u16/u32 little-endian cursor inspector.

const std = @import("std");
const manifest_mod = @import("../manifest.zig");
const sys = @import("../syscall.zig");
const gfx = @import("../gfx.zig");
const input = @import("../input.zig");
const storage = @import("../storage.zig");

pub const manifest: manifest_mod.AppManifest = .{
    .app_id = "com.ra8.sdk.hexviewer",
    .display_name = "Hex Viewer",
    .version_major = 1,
    .version_minor = 0,
    .version_patch = 0,
    .capabilities = manifest_mod.Cap.display | manifest_mod.Cap.fs,
    .stack_size = 4096,
    .ram_cap_bytes = 24 * 1024,
    .flash_cap_bytes = 36 * 1024,
};

comptime {
    manifest.validateComptime();
}

pub const max_view_bytes: usize = 1024;
pub const bytes_per_row: usize = 8;

/// Decoded little-endian values at the active cursor offset.
pub const CursorValues = struct {
    offset: usize,
    u8_val: u8,
    u16_le: ?u16,
    u32_le: ?u32,
};

/// Pure freestanding Hex Viewer app.
pub const HexViewer = struct {
    data: [max_view_bytes]u8 = @splat(0),
    len: usize = 0,
    top_row: usize = 0,
    visible_rows: usize = 8,
    cursor: usize = 0,
    gestures: input.GestureDetector = .{ .swipe_threshold_px = 18 },
    dirty: bool = true,

    /// Load up to `max_view_bytes` from a sandboxed file.
    pub fn loadFile(self: *HexViewer, comptime Host: type, path: []const u8) sys.Error!usize {
        const slice = try storage.Store(Host).readAll(path, &self.data);
        self.len = slice.len;
        self.top_row = 0;
        self.cursor = 0;
        self.dirty = true;
        return slice.len;
    }

    pub fn loadSlice(self: *HexViewer, bytes: []const u8) void {
        const n = @min(bytes.len, max_view_bytes);
        @memcpy(self.data[0..n], bytes[0..n]);
        self.len = n;
        self.top_row = 0;
        self.cursor = 0;
        self.dirty = true;
    }

    pub fn totalRows(self: *const HexViewer) usize {
        if (self.len == 0) return 0;
        return (self.len + bytes_per_row - 1) / bytes_per_row;
    }

    pub fn scrollBy(self: *HexViewer, delta_rows: i32) void {
        const total = self.totalRows();
        const max_top = total -| self.visible_rows;
        if (delta_rows < 0) {
            const sub: usize = @intCast(@abs(delta_rows));
            self.top_row = self.top_row -| sub;
        } else {
            const add: usize = @intCast(delta_rows);
            self.top_row = @min(self.top_row +| add, max_top);
        }
        const min_cursor = self.top_row *| bytes_per_row;
        if (self.cursor < min_cursor and self.len > 0) {
            self.cursor = @min(min_cursor, self.len - 1);
        }
        self.dirty = true;
    }

    pub fn moveCursor(self: *HexViewer, delta: i32) void {
        if (self.len == 0) return;
        if (delta < 0) {
            const sub: usize = @intCast(@abs(delta));
            self.cursor = self.cursor -| sub;
        } else {
            const add: usize = @intCast(delta);
            self.cursor = @min(self.cursor +| add, self.len - 1);
        }
        const cur_row = self.cursor / bytes_per_row;
        const vis = @max(self.visible_rows, 1);
        if (cur_row < self.top_row) {
            self.top_row = cur_row;
        } else if (cur_row >= self.top_row +| vis) {
            self.top_row = cur_row + 1 -| vis;
        }
        self.dirty = true;
    }

    pub fn inspectCursor(self: *const HexViewer) ?CursorValues {
        if (self.len == 0 or self.cursor >= self.len) return null;
        const off = self.cursor;
        const v16: ?u16 = if (off + 2 <= self.len)
            std.mem.readInt(u16, self.data[off..][0..2], .little)
        else
            null;
        const v32: ?u32 = if (off + 4 <= self.len)
            std.mem.readInt(u32, self.data[off..][0..4], .little)
        else
            null;
        return .{
            .offset = off,
            .u8_val = self.data[off],
            .u16_le = v16,
            .u32_le = v32,
        };
    }

    /// Format one 8-byte hex+ASCII row into `out`.
    pub fn formatRow(self: *const HexViewer, row: usize, out: *[48]u8) []const u8 {
        const start = std.math.mul(usize, row, bytes_per_row) catch return "";
        if (start >= self.len) return "";
        var pos: usize = 0;
        const prefix = std.fmt.bufPrint(out[pos..], "{X:0>4}:", .{start}) catch return "";
        pos += prefix.len;

        for (0..bytes_per_row) |i| {
            const idx = start + i;
            if (idx < self.len) {
                const hex = std.fmt.bufPrint(out[pos..], " {X:0>2}", .{self.data[idx]}) catch break;
                pos += hex.len;
            } else if (pos + 3 <= out.len) {
                @memcpy(out[pos..][0..3], "   ");
                pos += 3;
            }
        }
        if (pos + 1 <= out.len) {
            out[pos] = ' ';
            pos += 1;
        }
        for (0..bytes_per_row) |i| {
            const idx = start + i;
            if (idx >= self.len or pos >= out.len) break;
            const b = self.data[idx];
            out[pos] = if (b >= 0x20 and b <= 0x7E) b else '.';
            pos += 1;
        }
        return out[0..pos];
    }

    pub fn render(self: *HexViewer, comptime Host: type) sys.Error!void {
        const canvas = try gfx.Canvas(Host).query();
        try canvas.clear(gfx.Color.bg_dark);

        var hdr_buf: [32]u8 = undefined;
        const hdr = if (self.inspectCursor()) |cur|
            std.fmt.bufPrint(&hdr_buf, "HEX @{X:0>4} ={X:0>2}", .{ cur.offset, cur.u8_val }) catch "HEX"
        else
            "HEX EMPTY";
        try canvas.drawText(4, 4, hdr, 1, gfx.Color.accent_warm);

        var row_buf: [48]u8 = undefined;
        var r: usize = 0;
        while (r < self.visible_rows) : (r += 1) {
            const abs_row = self.top_row + r;
            if (abs_row * bytes_per_row >= self.len) break;
            const y: u16 = @intCast(18 + r * 12);
            if (y + 10 >= canvas.height) break;
            const line = self.formatRow(abs_row, &row_buf);
            const is_cur = (self.cursor / bytes_per_row) == abs_row;
            if (is_cur) {
                try canvas.fillRect(.{ .x = 2, .y = y -| 1, .w = canvas.width -| 4, .h = 10 }, gfx.Color.panel);
            }
            try canvas.drawText(4, y, line, 1, if (is_cur) gfx.Color.white else gfx.Color.text_muted);
        }
        self.dirty = false;
    }

    pub fn step(self: *HexViewer, comptime Host: type) sys.Error!void {
        while (try Host.touchEvent()) |ev| {
            if (self.gestures.feed(ev)) |g| {
                switch (g) {
                    .swipe => |dir| switch (dir) {
                        .up => self.scrollBy(1),
                        .down => self.scrollBy(-1),
                        .left => self.moveCursor(1),
                        .right => self.moveCursor(-1),
                    },
                    .button_down => |btn| switch (btn) {
                        0 => self.scrollBy(-@as(i32, @intCast(self.visible_rows))),
                        1 => self.scrollBy(@intCast(self.visible_rows)),
                        else => {},
                    },
                    else => {},
                }
            }
        }
        if (self.dirty) try self.render(Host);
    }
};

test "HexViewer clamps cursor, formats rows, and decodes little-endian values" {
    var hv: HexViewer = .{};
    try std.testing.expectEqual(@as(usize, 0), hv.totalRows());
    try std.testing.expectEqual(@as(?CursorValues, null), hv.inspectCursor());

    hv.loadSlice(&.{ 0x78, 0x56, 0x34, 0x12, 'A', 'B', 0x00, 0xFF, 0xAA });
    try std.testing.expectEqual(@as(usize, 2), hv.totalRows());
    const v0 = hv.inspectCursor() orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u8, 0x78), v0.u8_val);
    try std.testing.expectEqual(@as(?u16, 0x5678), v0.u16_le);
    try std.testing.expectEqual(@as(?u32, 0x1234_5678), v0.u32_le);

    hv.moveCursor(100);
    try std.testing.expectEqual(@as(usize, 8), hv.cursor);
    const tail = hv.inspectCursor() orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(?u16, null), tail.u16_le);
    try std.testing.expectEqual(@as(?u32, null), tail.u32_le);

    var row_buf: [48]u8 = undefined;
    const line = hv.formatRow(0, &row_buf);
    try std.testing.expect(std.mem.startsWith(u8, line, "0000:"));
}

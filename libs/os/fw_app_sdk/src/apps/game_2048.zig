//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Sample `.fwapp` #2: 2048 (`RA8FW-1807`).
//! Freestanding, zero-heap 4x4 sliding tile puzzle with authentic single-merge
//! rules, touch swipe recognition, deterministic xorshift32 spawner, win/loss
//! detection, and sandboxed CRC32C high-score persistence.

const std = @import("std");
const manifest_mod = @import("../manifest.zig");
const sys = @import("../syscall.zig");
const gfx = @import("../gfx.zig");
const input = @import("../input.zig");
const storage = @import("../storage.zig");

pub const manifest: manifest_mod.AppManifest = .{
    .app_id = "com.ra8.sdk.game2048",
    .display_name = "2048",
    .version_major = 1,
    .version_minor = 0,
    .version_patch = 0,
    .capabilities = manifest_mod.Cap.display | manifest_mod.Cap.fs,
    .stack_size = 4096,
    .ram_cap_bytes = 24 * 1024,
    .flash_cap_bytes = 40 * 1024,
};

comptime {
    manifest.validateComptime();
}

const score_magic: u32 = 0x3230_3438;
const score_file = "best2048.bin";

const HighScoreRecord = extern struct {
    best_score: u32 = 0,
    games_played: u32 = 0,
};

/// Pure freestanding 2048 game engine + renderer.
pub const Game2048 = struct {
    grid: [4][4]u16 = .{ .{ 0, 0, 0, 0 }, .{ 0, 0, 0, 0 }, .{ 0, 0, 0, 0 }, .{ 0, 0, 0, 0 } },
    score: u32 = 0,
    best_score: u32 = 0,
    games_played: u32 = 0,
    won: bool = false,
    game_over: bool = false,
    rng_state: u32 = 0x2048_1337,
    gestures: input.GestureDetector = .{ .swipe_threshold_px = 20 },
    dirty: bool = true,

    pub fn initWithSeed(seed: u32) Game2048 {
        var g: Game2048 = .{ .rng_state = if (seed == 0) 0x2048_1337 else seed };
        g.newGame();
        return g;
    }

    pub fn loadBest(self: *Game2048, comptime Host: type) void {
        if (storage.Store(Host).loadRecord(HighScoreRecord, score_file, score_magic)) |rec| {
            self.best_score = rec.best_score;
            self.games_played = rec.games_played;
        }
    }

    pub fn saveBest(self: *const Game2048, comptime Host: type) void {
        storage.Store(Host).saveRecord(HighScoreRecord, score_file, score_magic, .{
            .best_score = self.best_score,
            .games_played = self.games_played,
        }) catch {};
    }

    pub fn newGame(self: *Game2048) void {
        self.grid = .{ .{ 0, 0, 0, 0 }, .{ 0, 0, 0, 0 }, .{ 0, 0, 0, 0 }, .{ 0, 0, 0, 0 } };
        self.score = 0;
        self.won = false;
        self.game_over = false;
        self.games_played +|= 1;
        _ = self.spawnTile();
        _ = self.spawnTile();
        self.dirty = true;
    }

    fn nextRand(self: *Game2048) u32 {
        var x = self.rng_state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.rng_state = if (x == 0) 0xA5A5_5A5A else x;
        return self.rng_state;
    }

    pub fn spawnTile(self: *Game2048) bool {
        var empties: [16]struct { r: usize, c: usize } = undefined;
        var n: usize = 0;
        for (0..4) |r| {
            for (0..4) |c| {
                if (self.grid[r][c] == 0) {
                    empties[n] = .{ .r = r, .c = c };
                    n += 1;
                }
            }
        }
        if (n == 0) return false;
        const pick = empties[self.nextRand() % n];
        self.grid[pick.r][pick.c] = if ((self.nextRand() % 10) == 0) 4 else 2;
        return true;
    }

    /// Slide and merge a single 4-element line toward index 0.
    fn slideLine(line: *[4]u16) struct { moved: bool, points: u32, hit_2048: bool } {
        var compact: [4]u16 = .{ 0, 0, 0, 0 };
        var idx: usize = 0;
        for (line.*) |v| {
            if (v != 0) {
                compact[idx] = v;
                idx += 1;
            }
        }

        var out: [4]u16 = .{ 0, 0, 0, 0 };
        var dst: usize = 0;
        var src: usize = 0;
        var pts: u32 = 0;
        var hit = false;
        while (src < 4) {
            if (compact[src] == 0) break;
            if (src + 1 < 4 and compact[src] == compact[src + 1]) {
                const merged = compact[src] *| 2;
                out[dst] = merged;
                pts += merged;
                if (merged >= 2048) hit = true;
                dst += 1;
                src += 2;
            } else {
                out[dst] = compact[src];
                dst += 1;
                src += 1;
            }
        }

        const moved = !std.mem.eql(u16, line, &out);
        line.* = out;
        return .{ .moved = moved, .points = pts, .hit_2048 = hit };
    }

    /// Execute a cardinal move. Returns true if any tile moved or merged.
    pub fn move(self: *Game2048, dir: input.Direction) bool {
        if (self.game_over) return false;
        var any_moved = false;
        var gained: u32 = 0;

        for (0..4) |i| {
            var line: [4]u16 = undefined;
            for (0..4) |j| {
                line[j] = switch (dir) {
                    .left => self.grid[i][j],
                    .right => self.grid[i][3 - j],
                    .up => self.grid[j][i],
                    .down => self.grid[3 - j][i],
                };
            }
            const res = slideLine(&line);
            if (res.moved) any_moved = true;
            gained += res.points;
            if (res.hit_2048) self.won = true;
            for (0..4) |j| {
                switch (dir) {
                    .left => self.grid[i][j] = line[j],
                    .right => self.grid[i][3 - j] = line[j],
                    .up => self.grid[j][i] = line[j],
                    .down => self.grid[3 - j][i] = line[j],
                }
            }
        }

        if (any_moved) {
            self.score +|= gained;
            if (self.score > self.best_score) self.best_score = self.score;
            _ = self.spawnTile();
            self.game_over = !self.hasMoves();
            self.dirty = true;
        }
        return any_moved;
    }

    pub fn hasMoves(self: *const Game2048) bool {
        for (0..4) |r| {
            for (0..4) |c| {
                const v = self.grid[r][c];
                if (v == 0) return true;
                if (r + 1 < 4 and self.grid[r + 1][c] == v) return true;
                if (c + 1 < 4 and self.grid[r][c + 1] == v) return true;
            }
        }
        return false;
    }

    fn tileColor(v: u16) u32 {
        return switch (v) {
            0 => 0xFF283040,
            2 => 0xFFEEE4DA,
            4 => 0xFFEDE0C8,
            8 => 0xFFF2B179,
            16 => 0xFFF59563,
            32 => 0xFFF67C5F,
            64 => 0xFFF65E3B,
            128 => 0xFFEDCF72,
            256 => 0xFFEDCC61,
            512 => 0xFFEDC850,
            1024 => 0xFFEDC53F,
            else => 0xFFEDC22E,
        };
    }

    pub fn render(self: *Game2048, comptime Host: type) sys.Error!void {
        const canvas = try gfx.Canvas(Host).query();
        try canvas.clear(gfx.Color.bg_dark);

        var hdr_buf: [32]u8 = undefined;
        const hdr = std.fmt.bufPrint(&hdr_buf, "2048 S:{d} B:{d}", .{ self.score, self.best_score }) catch "2048";
        try canvas.drawText(6, 6, hdr, 1, gfx.Color.white);

        const top: u16 = 24;
        const side = @min(canvas.width -| 8, canvas.height -| (top + 4));
        const cell: u16 = @max(1, side / 4);
        const start_x: u16 = (canvas.width -| (cell * 4)) / 2;

        for (0..4) |r| {
            for (0..4) |c| {
                const v = self.grid[r][c];
                const rect: sys.Rect = .{
                    .x = start_x + @as(u16, @intCast(c)) * cell + 2,
                    .y = top + @as(u16, @intCast(r)) * cell + 2,
                    .w = cell -| 4,
                    .h = cell -| 4,
                };
                try canvas.fillRect(rect, tileColor(v));
                if (v != 0) {
                    var tbuf: [8]u8 = undefined;
                    const label = std.fmt.bufPrint(&tbuf, "{d}", .{v}) catch "";
                    const fg = if (v <= 4) gfx.Color.black else gfx.Color.white;
                    try canvas.drawText(rect.x + 4, rect.y + 4, label, 1, fg);
                }
            }
        }
        self.dirty = false;
    }

    pub fn step(self: *Game2048, comptime Host: type) sys.Error!void {
        const prev_best = self.best_score;
        while (try Host.touchEvent()) |ev| {
            if (self.gestures.feed(ev)) |g| {
                switch (g) {
                    .swipe => |dir| _ = self.move(dir),
                    .button_down => |btn| if (btn == 0) self.newGame(),
                    else => {},
                }
            }
        }
        if (self.best_score > prev_best) self.saveBest(Host);
        if (self.dirty) try self.render(Host);
    }
};

test "Game2048 merges adjacent equal tiles once per move and detects stalemate" {
    var g = Game2048.initWithSeed(1);
    g.grid = .{
        .{ 2, 2, 2, 2 },
        .{ 0, 0, 0, 0 },
        .{ 0, 0, 0, 0 },
        .{ 0, 0, 0, 0 },
    };
    g.score = 0;
    try std.testing.expect(g.move(.left));
    try std.testing.expectEqual(@as(u16, 4), g.grid[0][0]);
    try std.testing.expectEqual(@as(u16, 4), g.grid[0][1]);
    try std.testing.expectEqual(@as(u32, 8), g.score);

    g.grid = .{
        .{ 2, 4, 8, 16 },
        .{ 32, 64, 128, 256 },
        .{ 2, 4, 8, 16 },
        .{ 32, 64, 128, 256 },
    };
    try std.testing.expect(!g.hasMoves());
}

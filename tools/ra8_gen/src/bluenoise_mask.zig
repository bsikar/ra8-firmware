//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ulichney void-and-cluster blue-noise threshold mask generator (RA8FW-1579).
//! Port of `scripts/gen/gen_bluenoise_mask.py` with exact CPython MT19937 seeding
//! and integer Gaussian energy splatting so output is byte-identical.

const std = @import("std");
const fs_util = @import("fs_util.zig");

const dim: usize = 64;
const cell_count: usize = dim * dim;
const seed_val: u32 = 0x5747_4E42;
const sigma: f64 = 1.9;
const radius: isize = 6;
const kernel_scale: f64 = 4096.0;
const init_fraction: usize = 10;
const byte_levels: usize = 256;
const row_bytes: usize = 16;
const out_rel = "libs/os/fw_gfx/src/internal/dither_mask.zig";

const KernelTap = struct {
    dx: isize,
    dy: isize,
    weight: i64,
};

/// Exact CPython `_randommodule.c` MT19937 (`Random(int)` + `_randbelow` + `sample`).
const PyMt19937 = struct {
    const n: usize = 624;
    const m: usize = 397;
    const matrix_a: u32 = 0x9908_B0DF;
    const upper_mask: u32 = 0x8000_0000;
    const lower_mask: u32 = 0x7FFF_FFFF;

    mt: [n]u32,
    index: usize,

    fn initU32(seed: u32) PyMt19937 {
        var self: PyMt19937 = .{ .mt = @splat(0), .index = 0 };
        self.initGenrand(19650218);
        var i: usize = 1;
        // Single-word key `{seed}` (matching Python 3 int seed path).
        var k: usize = n;
        while (k > 0) : (k -= 1) {
            const prev = self.mt[i - 1];
            self.mt[i] = (self.mt[i] ^ ((prev ^ (prev >> 30)) *% 1664525)) +% seed;
            i += 1;
            if (i >= n) {
                self.mt[0] = self.mt[n - 1];
                i = 1;
            }
        }
        k = n - 1;
        while (k > 0) : (k -= 1) {
            const prev = self.mt[i - 1];
            self.mt[i] = (self.mt[i] ^ ((prev ^ (prev >> 30)) *% 1566083941)) -% @as(u32, @intCast(i));
            i += 1;
            if (i >= n) {
                self.mt[0] = self.mt[n - 1];
                i = 1;
            }
        }
        self.mt[0] = 0x8000_0000;
        return self;
    }

    fn initGenrand(self: *PyMt19937, s: u32) void {
        self.mt[0] = s;
        self.index = 1;
        while (self.index < n) : (self.index += 1) {
            const prev = self.mt[self.index - 1];
            self.mt[self.index] = 1812433253 *% (prev ^ (prev >> 30)) +% @as(u32, @intCast(self.index));
        }
    }

    fn nextU32(self: *PyMt19937) u32 {
        const mag01 = [2]u32{ 0, matrix_a };
        if (self.index >= n) {
            var kk: usize = 0;
            while (kk < n - m) : (kk += 1) {
                const y = (self.mt[kk] & upper_mask) | (self.mt[kk + 1] & lower_mask);
                self.mt[kk] = self.mt[kk + m] ^ (y >> 1) ^ mag01[y & 1];
            }
            while (kk < n - 1) : (kk += 1) {
                const y = (self.mt[kk] & upper_mask) | (self.mt[kk + 1] & lower_mask);
                self.mt[kk] = self.mt[kk - (n - m)] ^ (y >> 1) ^ mag01[y & 1];
            }
            const y = (self.mt[n - 1] & upper_mask) | (self.mt[0] & lower_mask);
            self.mt[n - 1] = self.mt[m - 1] ^ (y >> 1) ^ mag01[y & 1];
            self.index = 0;
        }
        var y = self.mt[self.index];
        self.index += 1;
        y ^= (y >> 11);
        y ^= (y << 7) & 0x9D2C_5680;
        y ^= (y << 15) & 0xEFC6_0000;
        y ^= (y >> 18);
        return y;
    }

    fn randBelow(self: *PyMt19937, bound: usize) usize {
        std.debug.assert(bound > 0);
        const bits: u5 = @intCast(32 - @clz(@as(u32, @intCast(bound))));
        while (true) {
            const r = self.nextU32() >> @intCast(32 - @as(u6, bits));
            if (r < bound) return r;
        }
    }
};

fn wrapCoord(v: isize) usize {
    const m = @mod(v, @as(isize, @intCast(dim)));
    return @intCast(m);
}

fn roundBankers(x: f64) i64 {
    const fl = @floor(x);
    const frac = x - fl;
    if (frac > 0.5) return @intFromFloat(fl + 1.0);
    if (frac < 0.5) return @intFromFloat(fl);
    const n: i64 = @intFromFloat(fl);
    return if (@mod(n, 2) == 0) n else n + 1;
}

fn buildKernel(alloc: std.mem.Allocator) ![]KernelTap {
    var list: std.ArrayList(KernelTap) = .empty;
    errdefer list.deinit(alloc);
    const denom = 2.0 * sigma * sigma;
    var dy: isize = -radius;
    while (dy <= radius) : (dy += 1) {
        var dx: isize = -radius;
        while (dx <= radius) : (dx += 1) {
            const d2: f64 = @floatFromInt(dx * dx + dy * dy);
            const w = roundBankers(kernel_scale * @exp(-d2 / denom));
            if (w > 0) {
                try list.append(alloc, .{ .dx = dx, .dy = dy, .weight = w });
            }
        }
    }
    return list.toOwnedSlice(alloc);
}

fn toggle(energy: *[cell_count]i64, kernel: []const KernelTap, pos: usize, sign: i64) void {
    const px: isize = @intCast(pos % dim);
    const py: isize = @intCast(pos / dim);
    for (kernel) |tap| {
        const qx = wrapCoord(px + tap.dx);
        const qy = wrapCoord(py + tap.dy);
        energy[(qy * dim) + qx] += sign * tap.weight;
    }
}

fn tightestCluster(energy: *const [cell_count]i64, pattern: *const [cell_count]bool) usize {
    var best: ?usize = null;
    var best_energy: i64 = 0;
    for (0..cell_count) |pos| {
        if (pattern[pos] and (best == null or energy[pos] > best_energy)) {
            best = pos;
            best_energy = energy[pos];
        }
    }
    return best.?;
}

fn largestVoid(energy: *const [cell_count]i64, pattern: *const [cell_count]bool) usize {
    var best: ?usize = null;
    var best_energy: i64 = 0;
    for (0..cell_count) |pos| {
        if (!pattern[pos] and (best == null or energy[pos] < best_energy)) {
            best = pos;
            best_energy = energy[pos];
        }
    }
    return best.?;
}

pub fn generateTexture(alloc: std.mem.Allocator) ![cell_count]u8 {
    const kernel = try buildKernel(alloc);
    defer alloc.free(kernel);

    var rng = PyMt19937.initU32(seed_val);
    const ones = cell_count / init_fraction;
    var pool: [cell_count]usize = undefined;
    for (0..cell_count) |i| pool[i] = i;

    var proto_pattern: [cell_count]bool = @splat(false);
    var proto_energy: [cell_count]i64 = @splat(0);
    for (0..ones) |i| {
        const j = rng.randBelow(cell_count - i);
        const picked = pool[j];
        pool[j] = pool[cell_count - i - 1];
        proto_pattern[picked] = true;
        toggle(&proto_energy, kernel, picked, 1);
    }

    for (0..cell_count) |_| {
        const cluster = tightestCluster(&proto_energy, &proto_pattern);
        proto_pattern[cluster] = false;
        toggle(&proto_energy, kernel, cluster, -1);
        const void_idx = largestVoid(&proto_energy, &proto_pattern);
        proto_pattern[void_idx] = true;
        toggle(&proto_energy, kernel, void_idx, 1);
        if (void_idx == cluster) break;
    }

    var ranks: [cell_count]usize = @splat(0);
    var pattern = proto_pattern;
    var energy = proto_energy;
    var idx: usize = ones;
    while (idx > 0) {
        idx -= 1;
        const cluster = tightestCluster(&energy, &pattern);
        ranks[cluster] = idx;
        pattern[cluster] = false;
        toggle(&energy, kernel, cluster, -1);
    }

    pattern = proto_pattern;
    energy = proto_energy;
    for (ones..cell_count) |rank| {
        const void_idx = largestVoid(&energy, &pattern);
        ranks[void_idx] = rank;
        pattern[void_idx] = true;
        toggle(&energy, kernel, void_idx, 1);
    }

    var texture: [cell_count]u8 = undefined;
    for (0..cell_count) |i| {
        const level = (((2 * ranks[i]) + 1) * byte_levels) / (2 * cell_count);
        texture[i] = @intCast(@min(level, byte_levels - 1));
    }
    return texture;
}

fn renderTable(alloc: std.mem.Allocator) ![]u8 {
    const texture = try generateTexture(alloc);
    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(alloc);

    try buf.appendSlice(alloc,
        \\//! SPDX-License-Identifier: MIT
        \\//! Copyright (c) 2026 Brighton Sikarskie
        \\//!
        \\//! Void-and-cluster blue-noise threshold mask for the e-ink dither.
        \\//!
        \\//! GENERATED by scripts/gen/gen_bluenoise_mask.py (just tools::bluenoise_update);
        \\//! do not hand-edit. Each byte is a threshold in [0, 255], blue-noise
        \\//! distributed so the level set {mask < t} is a high-frequency dot pattern for
        \\//! every t, which is what gives smooth grain-only dithering with no Bayer
        \\//! cross-hatch. Indexed toroidally at absolute panel coordinates, so abutting
        \\//! tiles share one continuous mask phase and never seam.
        \\
        \\/// 64x64 row-major blue-noise threshold texture, 4096 bytes of rodata.
        \\pub const mask = [_]u8{
        \\
    );

    var start: usize = 0;
    while (start < cell_count) : (start += row_bytes) {
        try buf.appendSlice(alloc, "   ");
        for (texture[start .. start + row_bytes]) |val| {
            var tmp: [8]u8 = undefined;
            const cell = try std.fmt.bufPrint(&tmp, " 0x{X:0>2},", .{val});
            try buf.appendSlice(alloc, cell);
        }
        try buf.append(alloc, '\n');
    }

    try buf.appendSlice(alloc, "};\n");
    return buf.toOwnedSlice(alloc);
}

pub fn run(alloc: std.mem.Allocator, io: std.Io, args: []const []const u8, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var check_only = false;
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--check")) {
            check_only = true;
        } else {
            try err_out.print("usage: ra8_gen bluenoise-mask [--check]\n", .{});
            return 2;
        }
    }

    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const root = try fs_util.findRepoRoot(a, io);
    const out_path = try fs_util.joinRel(a, root, out_rel);
    const fresh = try renderTable(a);

    if (check_only) {
        const current = fs_util.readFileAlloc(a, io, out_path, 4 * 1024 * 1024) catch {
            try err_out.print("bluenoise-mask: {s} is missing.\n", .{out_rel});
            return 1;
        };
        if (!std.mem.eql(u8, current, fresh)) {
            try err_out.print("bluenoise-mask: committed mask is stale. Run `just tools::bluenoise_update` and commit the result.\n", .{});
            return 1;
        }
        try out.print("bluenoise-mask: committed mask matches a fresh regenerate.\n", .{});
        return 0;
    }

    try fs_util.writeFile(io, out_path, fresh);
    try out.print("bluenoise-mask: wrote {s}\n", .{out_rel});
    return 0;
}

test "bluenoise_mask generates deterministic full-range 8-bit texture" {
    const testing = std.testing;
    const t1 = try generateTexture(testing.allocator);
    const t2 = try generateTexture(testing.allocator);
    try testing.expectEqualSlices(u8, &t1, &t2);
    var min_v: u8 = 255;
    var max_v: u8 = 0;
    for (t1) |v| {
        if (v < min_v) min_v = v;
        if (v > max_v) max_v = v;
    }
    try testing.expectEqual(@as(u8, 0), min_v);
    try testing.expectEqual(@as(u8, 255), max_v);
}

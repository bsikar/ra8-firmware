//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Packed 2-bit nav icon atlas generator from `libs/os/fw_widget/src/icons/*.svg` (`RA8FW-1579`).
//! Port of `scripts/gen/widget_icons.py`.

const std = @import("std");
const fs_util = @import("fs_util.zig");

const source_rel = "libs/os/fw_widget/src/icons";
const output_rel = "libs/os/fw_widget/src/icons_atlas.bin";
const icon_names = [_][]const u8{
    "back", "chevron_right", "play", "pause", "home", "library", "music", "settings", "search",
};
const size: usize = 16;
const scale: usize = 4;
const hi: usize = size * scale;

fn getAttr(tag: []const u8, attr: []const u8) ?[]const u8 {
    var pos: usize = 0;
    while (pos < tag.len) {
        while (pos < tag.len and (tag[pos] == ' ' or tag[pos] == '\t' or tag[pos] == '\n' or tag[pos] == '\r')) : (pos += 1) {}
        const ks = pos;
        while (pos < tag.len and tag[pos] != '=' and tag[pos] != '>' and tag[pos] != '/' and tag[pos] != ' ') : (pos += 1) {}
        const key = tag[ks..pos];
        if (pos >= tag.len or tag[pos] != '=') {
            pos += 1;
            continue;
        }
        pos += 1;
        if (pos >= tag.len) break;
        const q = tag[pos];
        if (q != '"' and q != '\'') continue;
        pos += 1;
        const vs = pos;
        while (pos < tag.len and tag[pos] != q) : (pos += 1) {}
        const val = tag[vs..pos];
        if (pos < tag.len) pos += 1;
        if (std.mem.eql(u8, key, attr)) return val;
    }
    return null;
}

fn parseFloatList(alloc: std.mem.Allocator, raw: []const u8) ![]f64 {
    var out: std.ArrayList(f64) = .empty;
    var it = std.mem.tokenizeAny(u8, raw, " \t\r\n,");
    while (it.next()) |tok| {
        try out.append(alloc, try std.fmt.parseFloat(f64, tok));
    }
    return out.toOwnedSlice(alloc);
}

fn isWhiteFill(fill_opt: ?[]const u8) bool {
    const f = fill_opt orelse return false;
    return std.ascii.eqlIgnoreCase(f, "none") or std.ascii.eqlIgnoreCase(f, "white") or
        std.ascii.eqlIgnoreCase(f, "#fff") or std.ascii.eqlIgnoreCase(f, "#ffffff");
}

fn fillPolygon(buf: *[hi * hi]u8, pts_xy: []const f64, sx: f64, sy: f64, color: u8) void {
    const n = pts_xy.len / 2;
    if (n < 3) return;
    for (0..hi) |py| {
        const y = @as(f64, @floatFromInt(py)) + 0.5;
        var xs_buf: [64]f64 = undefined;
        var hits: usize = 0;
        var j = n - 1;
        for (0..n) |i| {
            const x1 = pts_xy[2 * i] * sx;
            const y1 = pts_xy[2 * i + 1] * sy;
            const x2 = pts_xy[2 * j] * sx;
            const y2 = pts_xy[2 * j + 1] * sy;
            if ((y1 > y) != (y2 > y)) {
                const ix = x1 + (y - y1) * (x2 - x1) / (y2 - y1);
                if (std.math.isFinite(ix) and hits < xs_buf.len) {
                    xs_buf[hits] = ix;
                    hits += 1;
                }
            }
            j = i;
        }
        std.mem.sort(f64, xs_buf[0..hits], {}, std.sort.asc(f64));
        var k: usize = 0;
        while (k + 1 < hits) : (k += 2) {
            const x_start = clampFloatToUsize(@ceil(xs_buf[k] - 0.5), 0, hi);
            const x_end = clampFloatToUsize(@floor(xs_buf[k + 1] + 0.5), 0, hi);
            if (x_start < x_end) {
                for (x_start..x_end) |px| buf[py * hi + px] = color;
            }
        }
    }
}

fn clampFloatToUsize(val: f64, lo: usize, hi_lim: usize) usize {
    if (!std.math.isFinite(val)) return lo;
    const lo_f: f64 = @floatFromInt(lo);
    const hi_f: f64 = @floatFromInt(hi_lim);
    if (val <= lo_f) return lo;
    if (val >= hi_f) return hi_lim;
    return @intFromFloat(val);
}

fn clampFloatToIsize(val: f64, lo: isize, hi_lim: isize) isize {
    if (!std.math.isFinite(val)) return lo;
    const lo_f: f64 = @floatFromInt(lo);
    const hi_f: f64 = @floatFromInt(hi_lim);
    if (val <= lo_f) return lo;
    if (val >= hi_f) return hi_lim;
    return @intFromFloat(val);
}

fn sinc(x: f64) f64 {
    if (@abs(x) < 1e-9) return 1.0;
    const px = std.math.pi * x;
    return @sin(px) / px;
}

fn lanczos3(x: f64) f64 {
    const ax = @abs(x);
    if (ax >= 3.0) return 0.0;
    return sinc(x) * sinc(x / 3.0);
}

fn renderIcon(alloc: std.mem.Allocator, io: std.Io, svg_path: []const u8) ![64]u8 {
    const svg = try fs_util.readFileAlloc(alloc, io, svg_path, 512 * 1024);
    var img: [hi * hi]u8 = @splat(255);

    var vw: f64 = 16.0;
    var vh: f64 = 16.0;
    var pos: usize = 0;
    while (std.mem.indexOfScalarPos(u8, svg, pos, '<')) |lt| {
        const gt = std.mem.indexOfScalarPos(u8, svg, lt + 1, '>') orelse break;
        pos = gt + 1;
        const inner = std.mem.trim(u8, svg[lt + 1 .. gt], " \t\r\n");
        if (inner.len == 0 or inner[0] == '/' or inner[0] == '?' or inner[0] == '!') continue;
        const name_end = std.mem.indexOfAny(u8, inner, " \t\r\n/") orelse inner.len;
        const tag_name = inner[0..name_end];
        const attrs = inner[name_end..];

        if (std.mem.eql(u8, tag_name, "svg")) {
            if (getAttr(attrs, "viewBox")) |vb| {
                const nums = try parseFloatList(alloc, vb);
                if (nums.len >= 4) {
                    if (!std.math.isFinite(nums[2]) or !std.math.isFinite(nums[3]) or nums[2] <= 0.0 or nums[3] <= 0.0) {
                        return error.InvalidSvg;
                    }
                    vw = nums[2];
                    vh = nums[3];
                }
            }
            continue;
        }
        const sx = @as(f64, @floatFromInt(hi)) / vw;
        const sy = @as(f64, @floatFromInt(hi)) / vh;
        const color: u8 = if (isWhiteFill(getAttr(attrs, "fill"))) 255 else 0;

        if (std.mem.eql(u8, tag_name, "polygon")) {
            const pts_raw = getAttr(attrs, "points") orelse return error.InvalidSvg;
            const pts = try parseFloatList(alloc, pts_raw);
            fillPolygon(&img, pts, sx, sy, color);
        } else if (std.mem.eql(u8, tag_name, "rect")) {
            const x = if (getAttr(attrs, "x")) |s| try std.fmt.parseFloat(f64, s) else 0.0;
            const y = if (getAttr(attrs, "y")) |s| try std.fmt.parseFloat(f64, s) else 0.0;
            const w = try std.fmt.parseFloat(f64, getAttr(attrs, "width") orelse return error.InvalidSvg);
            const h = try std.fmt.parseFloat(f64, getAttr(attrs, "height") orelse return error.InvalidSvg);
            if (!std.math.isFinite(x) or !std.math.isFinite(y) or !std.math.isFinite(w) or !std.math.isFinite(h) or w < 0.0 or h < 0.0) {
                return error.InvalidSvg;
            }
            const x0 = clampFloatToUsize(@round(x * sx), 0, hi);
            const y0 = clampFloatToUsize(@round(y * sy), 0, hi);
            const x1 = clampFloatToUsize(@round((x + w) * sx), 0, hi);
            const y1 = clampFloatToUsize(@round((y + h) * sy), 0, hi);
            if (x0 < x1 and y0 < y1) {
                for (y0..y1) |py| @memset(img[py * hi + x0 .. py * hi + x1], color);
            }
        } else if (std.mem.eql(u8, tag_name, "circle")) {
            const cx = (try std.fmt.parseFloat(f64, getAttr(attrs, "cx") orelse return error.InvalidSvg)) * sx;
            const cy = (try std.fmt.parseFloat(f64, getAttr(attrs, "cy") orelse return error.InvalidSvg)) * sy;
            const rx = (try std.fmt.parseFloat(f64, getAttr(attrs, "r") orelse return error.InvalidSvg)) * sx;
            const ry = rx * (sy / sx);
            if (!std.math.isFinite(cx) or !std.math.isFinite(cy) or !std.math.isFinite(rx) or !std.math.isFinite(ry) or rx <= 0.0 or ry <= 0.0) {
                continue;
            }
            for (0..hi) |py| {
                const dy = (@as(f64, @floatFromInt(py)) + 0.5 - cy) / ry;
                for (0..hi) |px| {
                    const dx = (@as(f64, @floatFromInt(px)) + 0.5 - cx) / rx;
                    if (dx * dx + dy * dy <= 1.0) img[py * hi + px] = color;
                }
            }
        }
    }

    // Separable Lanczos-3 64x64 -> 16x16 downsample (support 3.0 * scale = 12)
    const ratio: f64 = @floatFromInt(scale);
    const support = 3.0 * ratio;
    var horiz: [hi * size]f64 = undefined;
    for (0..hi) |py| {
        for (0..size) |dx| {
            const center = (@as(f64, @floatFromInt(dx)) + 0.5) * ratio;
            var sum_w: f64 = 0.0;
            var acc: f64 = 0.0;
            const x_lo = clampFloatToIsize(@floor(center - support), -@as(isize, hi), @as(isize, hi) * 2);
            const x_hi = clampFloatToIsize(@ceil(center + support), -@as(isize, hi), @as(isize, hi) * 2);
            var sx_i = x_lo;
            while (sx_i <= x_hi) : (sx_i += 1) {
                const cx_i: usize = @intCast(std.math.clamp(sx_i, 0, @as(isize, hi - 1)));
                const w = lanczos3((@as(f64, @floatFromInt(sx_i)) + 0.5 - center) / ratio);
                acc += @as(f64, @floatFromInt(img[py * hi + cx_i])) * w;
                sum_w += w;
            }
            horiz[py * size + dx] = if (sum_w != 0.0 and std.math.isFinite(sum_w)) acc / sum_w else 255.0;
        }
    }

    var levels: [size * size]u8 = undefined;
    for (0..size) |dy| {
        const center = (@as(f64, @floatFromInt(dy)) + 0.5) * ratio;
        const y_lo = clampFloatToIsize(@floor(center - support), -@as(isize, hi), @as(isize, hi) * 2);
        const y_hi = clampFloatToIsize(@ceil(center + support), -@as(isize, hi), @as(isize, hi) * 2);
        for (0..size) |dx| {
            var sum_w: f64 = 0.0;
            var acc: f64 = 0.0;
            var sy_i = y_lo;
            while (sy_i <= y_hi) : (sy_i += 1) {
                const cy_i: usize = @intCast(std.math.clamp(sy_i, 0, @as(isize, hi - 1)));
                const w = lanczos3((@as(f64, @floatFromInt(sy_i)) + 0.5 - center) / ratio);
                acc += horiz[cy_i * size + dx] * w;
                sum_w += w;
            }
            const sample = if (sum_w != 0.0 and std.math.isFinite(sum_w)) @round(acc / sum_w) else 255.0;
            const pix: u32 = @intCast(clampFloatToUsize(sample, 0, 255));
            levels[dy * size + dx] = @intCast(@min(3, ((255 - pix) * 3) / 255));
        }
    }

    var packed_out: [64]u8 = undefined;
    var off: usize = 0;
    while (off < levels.len) : (off += 4) {
        packed_out[off / 4] = (levels[off] << 6) | (levels[off + 1] << 4) | (levels[off + 2] << 2) | levels[off + 3];
    }
    return packed_out;
}

pub fn generateAtlas(alloc: std.mem.Allocator, io: std.Io, root: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(alloc, "R8IA");
    try out.append(alloc, 1);
    try out.append(alloc, icon_names.len);
    var sz_le: [2]u8 = undefined;
    std.mem.writeInt(u16, &sz_le, @intCast(size), .little);
    try out.appendSlice(alloc, &sz_le);
    for (icon_names) |name| {
        const rel = try std.fmt.allocPrint(alloc, "{s}/{s}.svg", .{ source_rel, name });
        const full = try fs_util.joinRel(alloc, root, rel);
        const rec = try renderIcon(alloc, io, full);
        try out.appendSlice(alloc, &rec);
    }
    return out.toOwnedSlice(alloc);
}

pub fn run(alloc: std.mem.Allocator, io: std.Io, args: []const []const u8, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var check_only = false;
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--check")) {
            check_only = true;
        } else {
            try err_out.print("usage: ra8_gen widget-icons [--check]\n", .{});
            return 2;
        }
    }

    const root = try fs_util.findRepoRoot(a, io);
    const data = try generateAtlas(a, io, root);
    const out_full = try fs_util.joinRel(a, root, output_rel);
    if (check_only) {
        const cur = fs_util.readFileAlloc(a, io, out_full, 1024 * 1024) catch {
            try err_out.print("stale widget icon atlas: {s}\n", .{output_rel});
            return 1;
        };
        if (!std.mem.eql(u8, cur, data)) {
            try err_out.print("stale widget icon atlas: {s}\n", .{output_rel});
            return 1;
        }
        try out.print("{d} icons current ({d} bytes)\n", .{ icon_names.len, data.len });
        return 0;
    }
    try fs_util.writeFile(io, out_full, data);
    try out.print("wrote {s} ({d} bytes)\n", .{ output_rel, data.len });
    return 0;
}

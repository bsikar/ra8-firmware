//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig STACK_BYTES budget gate: parses GCC `.su` files and Clang
//! `-fstack-size-section` ELF32 `.stack_sizes` objects (`RA8FW-1494`).

const std = @import("std");

pub const critical_frame_limit: u32 = 256;
pub const default_frame_limit: u32 = 2048;
pub const default_min_functions: usize = 5000;

pub const critical_modules = [_][]const u8{
    "ra8_isr",
    "ra8_check",
    "ra8_err",
    "ra8_mpu",
    "ra8_cgc",
    "ra8_pfs",
};

pub const third_party_fragments = [_][]const u8{
    "/libs/third_party/",
    "libs/third_party/",
    "/apps/shared_libs/third_party/",
    "apps/shared_libs/third_party/",
    "/zig-pkg/",
    "zig-pkg/",
};

pub const StackEntry = struct {
    app: []const u8,
    tu: []const u8,
    func: []const u8,
    bytes: u32,
    is_dynamic: bool,
};

fn isFirstParty(tu_path: []const u8) bool {
    for (third_party_fragments) |frag| {
        if (std.mem.indexOf(u8, tu_path, frag) != null) return false;
    }
    return true;
}

fn isCritical(entry: StackEntry) bool {
    for (critical_modules) |m| {
        if (std.mem.indexOf(u8, entry.tu, m) != null or std.mem.indexOf(u8, entry.func, m) != null) {
            return true;
        }
    }
    return false;
}

pub fn parseSuLine(allocator: std.mem.Allocator, raw_line: []const u8, app: []const u8) ?StackEntry {
    const line = std.mem.trim(u8, raw_line, " \t\r");
    if (line.len == 0) return null;
    // Format: <path>:<line>:<col>:<func>\t<bytes>\t<qual>
    const last_tab = std.mem.lastIndexOfAny(u8, line, "\t ") orelse return null;
    const qual = std.mem.trim(u8, line[last_tab + 1 ..], " \t");
    const before_qual = std.mem.trimEnd(u8, line[0..last_tab], " \t");
    const prev_tab = std.mem.lastIndexOfAny(u8, before_qual, "\t ") orelse return null;
    const bytes_str = std.mem.trim(u8, before_qual[prev_tab + 1 ..], " \t");
    const nbytes = std.fmt.parseInt(u32, bytes_str, 10) catch return null;
    const head = std.mem.trimEnd(u8, before_qual[0..prev_tab], " \t");
    const c3 = std.mem.lastIndexOfScalar(u8, head, ':') orelse return null;
    const func = head[c3 + 1 ..];
    const h2 = head[0..c3];
    const c2 = std.mem.lastIndexOfScalar(u8, h2, ':') orelse return null;
    const h1 = h2[0..c2];
    const c1 = std.mem.lastIndexOfScalar(u8, h1, ':') orelse return null;
    const tu = h1[0..c1];
    if (func.len == 0 or tu.len == 0) return null;

    var is_dyn = false;
    var q_it = std.mem.splitScalar(u8, qual, ',');
    while (q_it.next()) |tok| {
        if (std.mem.eql(u8, tok, "dynamic")) is_dyn = true;
    }
    return .{
        .app = allocator.dupe(u8, app) catch return null,
        .tu = allocator.dupe(u8, tu) catch return null,
        .func = allocator.dupe(u8, func) catch return null,
        .bytes = nbytes,
        .is_dynamic = is_dyn,
    };
}

fn readU16(b: []const u8, off: usize) u16 {
    return std.mem.readInt(u16, b[off..][0..2], .little);
}
fn readU32(b: []const u8, off: usize) u32 {
    return std.mem.readInt(u32, b[off..][0..4], .little);
}
fn cstr(tab: []const u8, off: usize) []const u8 {
    if (off >= tab.len) return "";
    const rest = tab[off..];
    const end = std.mem.indexOfScalar(u8, rest, 0) orelse rest.len;
    return rest[0..end];
}

pub fn parseElfStackSizes(
    allocator: std.mem.Allocator,
    data: []const u8,
    app: []const u8,
    fallback_tu: []const u8,
) ![]StackEntry {
    if (data.len < 52 or !std.mem.eql(u8, data[0..4], "\x7fELF") or data[4] != 1 or data[5] != 1) {
        return &.{};
    }
    const e_shoff = readU32(data, 32);
    const e_shentsize = readU16(data, 46);
    const e_shnum = readU16(data, 48);
    const e_shstrndx = readU16(data, 50);
    if (e_shoff == 0 or e_shentsize < 40 or e_shstrndx >= e_shnum) return &.{};
    if (e_shoff + @as(u32, e_shentsize) * e_shnum > data.len) return &.{};

    const shstr_off = readU32(data, e_shoff + @as(usize, e_shentsize) * e_shstrndx + 16);
    const shstr_sz = readU32(data, e_shoff + @as(usize, e_shentsize) * e_shstrndx + 20);
    if (shstr_off + shstr_sz > data.len) return &.{};
    const shstrtab = data[shstr_off .. shstr_off + shstr_sz];

    var tu_name: []const u8 = "";
    const FnKey = struct { shndx: u16, addr: u32 };
    var fn_map = std.AutoHashMap(FnKey, []const u8).init(allocator);
    defer fn_map.deinit();

    for (0..e_shnum) |i| {
        const sh_off = e_shoff + @as(usize, e_shentsize) * i;
        if (readU32(data, sh_off + 4) != 2) continue;
        const sym_off = readU32(data, sh_off + 16);
        const sym_sz = readU32(data, sh_off + 20);
        const str_idx = readU32(data, sh_off + 24);
        const entsize = @max(readU32(data, sh_off + 36), 16);
        if (str_idx >= e_shnum) continue;
        const str_sh = e_shoff + @as(usize, e_shentsize) * str_idx;
        const str_off = readU32(data, str_sh + 16);
        const str_sz = readU32(data, str_sh + 20);
        if (sym_off + sym_sz > data.len or str_off + str_sz > data.len) continue;
        const strtab = data[str_off .. str_off + str_sz];
        var pos: usize = sym_off;
        while (pos + 16 <= sym_off + sym_sz) : (pos += entsize) {
            const st_name = readU32(data, pos);
            const st_val = readU32(data, pos + 4);
            const st_info = data[pos + 12];
            const st_shndx = readU16(data, pos + 14);
            const stype = st_info & 0xF;
            const nm = cstr(strtab, st_name);
            if (stype == 4 and nm.len > 0 and tu_name.len == 0) {
                tu_name = nm;
            } else if (stype == 2 and nm.len > 0) {
                try fn_map.put(.{ .shndx = st_shndx, .addr = st_val & ~@as(u32, 1) }, nm);
            }
        }
    }

    const tu = if (tu_name.len > 0) tu_name else fallback_tu;
    var out: std.ArrayList(StackEntry) = .empty;
    for (0..e_shnum) |i| {
        const sh_off = e_shoff + @as(usize, e_shentsize) * i;
        const sh_name_idx = readU32(data, sh_off);
        const sh_type = readU32(data, sh_off + 4);
        const sec_off = readU32(data, sh_off + 16);
        const sec_sz = readU32(data, sh_off + 20);
        const sh_link = readU32(data, sh_off + 24);
        const sec_name = cstr(shstrtab, sh_name_idx);
        if (sh_type != 1 or !std.mem.startsWith(u8, sec_name, ".stack_sizes")) continue;
        if (sec_off + sec_sz > data.len) continue;
        const blob = data[sec_off .. sec_off + sec_sz];
        var pos: usize = 0;
        while (pos + 4 < blob.len) {
            const addend = readU32(blob, pos);
            pos += 4;
            var nbytes: u32 = 0;
            var shift: u5 = 0;
            while (pos < blob.len) {
                const b = blob[pos];
                pos += 1;
                nbytes |= @as(u32, b & 0x7F) << shift;
                if ((b & 0x80) == 0) break;
                if (shift < 25) shift += 7;
            }
            const tsec: u16 = @intCast(@min(sh_link, std.math.maxInt(u16)));
            const fn_name = fn_map.get(.{ .shndx = tsec, .addr = addend & ~@as(u32, 1) }) orelse
                fn_map.get(.{ .shndx = tsec, .addr = 0 }) orelse "unknown_fn";
            try out.append(allocator, .{
                .app = try allocator.dupe(u8, app),
                .tu = try allocator.dupe(u8, tu),
                .func = try allocator.dupe(u8, fn_name),
                .bytes = nbytes,
                .is_dynamic = false,
            });
        }
    }
    return out.toOwnedSlice(allocator);
}

pub const Verdict = struct {
    exit_code: u8,
    total_funcs: usize,
    critical_violations: usize,
    dynamic_violations: usize,
    strict_first_party_violations: usize,
};

pub fn evaluate(
    entries: []const StackEntry,
    file_count: usize,
    frame_limit: u32,
    min_functions: usize,
    strict: bool,
    allow_empty: bool,
    err: *std.Io.Writer,
) !Verdict {
    if (file_count == 0) {
        if (allow_empty) return .{ .exit_code = 0, .total_funcs = 0, .critical_violations = 0, .dynamic_violations = 0, .strict_first_party_violations = 0 };
        try err.print("stack-usage: FAIL -- no .su or .stack_sizes files found\n", .{});
        return .{ .exit_code = 2, .total_funcs = 0, .critical_violations = 0, .dynamic_violations = 0, .strict_first_party_violations = 0 };
    }
    if (entries.len == 0 or (!allow_empty and entries.len < min_functions)) {
        try err.print("stack-usage: FAIL -- parsed {d} function(s) from {d} file(s) (floor {d})\n", .{ entries.len, file_count, min_functions });
        return .{ .exit_code = 2, .total_funcs = entries.len, .critical_violations = 0, .dynamic_violations = 0, .strict_first_party_violations = 0 };
    }

    var crit: usize = 0;
    var dyn: usize = 0;
    var fp_soft: usize = 0;
    for (entries) |e| {
        if (e.is_dynamic) dyn += 1;
        if (isCritical(e)) {
            if (e.bytes > critical_frame_limit or e.is_dynamic) {
                crit += 1;
                try err.print("CRITICAL [{s}] {s} ({s}): {d} B\n", .{ e.app, e.func, e.tu, e.bytes });
            }
        } else if (e.bytes > frame_limit or e.is_dynamic) {
            if (isFirstParty(e.tu)) {
                fp_soft += 1;
                if (strict) try err.print("STRICT [{s}] {s} ({s}): {d} B\n", .{ e.app, e.func, e.tu, e.bytes });
            }
        }
    }
    const fail = (crit > 0) or (dyn > 0) or (strict and fp_soft > 0);
    return .{
        .exit_code = if (fail) 1 else 0,
        .total_funcs = entries.len,
        .critical_violations = crit,
        .dynamic_violations = dyn,
        .strict_first_party_violations = fp_soft,
    };
}

pub fn runRepo(
    allocator: std.mem.Allocator,
    io: std.Io,
    root: std.Io.Dir,
    strict: bool,
    allow_empty: bool,
    min_functions: usize,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !u8 {
    var walker = try root.walk(allocator);
    defer walker.deinit();

    var entries: std.ArrayList(StackEntry) = .empty;
    var file_count: usize = 0;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        if (std.mem.endsWith(u8, entry.path, ".su") and (std.mem.startsWith(u8, entry.path, "examples/") or std.mem.startsWith(u8, entry.path, "build/shared_libs/"))) {
            file_count += 1;
            const c = root.readFileAlloc(io, entry.path, allocator, .limited(2 * 1024 * 1024)) catch continue;
            var lines = std.mem.splitScalar(u8, c, '\n');
            while (lines.next()) |raw| {
                if (parseSuLine(allocator, raw, "arm")) |se| try entries.append(allocator, se);
            }
        }
    }
    const v = try evaluate(entries.items, file_count, default_frame_limit, min_functions, strict, allow_empty, err);
    try out.print("stack-usage: parsed {d} function(s) from {d} file(s) (crit={d}, dyn={d}, fp={d})\n", .{
        v.total_funcs, file_count, v.critical_violations, v.dynamic_violations, v.strict_first_party_violations,
    });
    return v.exit_code;
}

test "stack_usage filters first-party critical frames and parses .su lines" {
    const testing = std.testing;
    try testing.expect(isFirstParty("libs/hal/ra8_hal/src/isr.zig"));
    try testing.expect(!isFirstParty("/tmp/zig-pkg/dep/foo.zig"));
    const crit: StackEntry = .{ .app = "a", .tu = "libs/hal/ra8_mpu/src/ra8_mpu.zig", .func = "configure", .bytes = 64, .is_dynamic = false };
    try testing.expect(isCritical(crit));
    const entry = parseSuLine(testing.allocator, "src/main.zig:12:1:main\t128\tstatic", "demo").?;
    defer {
        testing.allocator.free(entry.app);
        testing.allocator.free(entry.tu);
        testing.allocator.free(entry.func);
    }
    try testing.expectEqual(@as(u32, 128), entry.bytes);
    try testing.expect(!entry.is_dynamic);
    try testing.expectEqualStrings("main", entry.func);
}

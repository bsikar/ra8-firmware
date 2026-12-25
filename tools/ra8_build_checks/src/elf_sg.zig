//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native ELF32 SG-veneer offset/slot verifier (no external nm dependency).

const std = @import("std");

pub const base_symbol = "g_ra8_ls_sgstubs_start";
pub const end_symbol = "g_ra8_ls_sgstubs_end";
pub const acle_prefix = "__acle_se_";
pub const sg_stub_bytes: i64 = 8;
pub const sg_region_align: i64 = 32;
pub const symbol_floor: usize = 140;

pub const PinnedExpect = struct {
    name: []const u8,
    offset: i64,
};

pub const tz_nsc_cgc_usb_pinned = [_]PinnedExpect{
    .{ .name = "ra8_nsc_cgc_init", .offset = 0 },
    .{ .name = "ra8_nsc_cgc_get_clock_hz", .offset = 8 },
    .{ .name = "ra8_nsc_cgc_deinit", .offset = 16 },
};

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

pub fn readElf32DefinedSymbols(
    allocator: std.mem.Allocator,
    data: []const u8,
) !std.StringHashMap(u32) {
    var map = std.StringHashMap(u32).init(allocator);
    errdefer map.deinit();
    if (data.len < 52 or !std.mem.eql(u8, data[0..4], "\x7fELF") or data[4] != 1 or data[5] != 1) {
        return error.InvalidElf32;
    }
    const e_shoff = readU32(data, 32);
    const e_shentsize = readU16(data, 46);
    const e_shnum = readU16(data, 48);
    const sh_table_end: u64 = @as(u64, e_shoff) + @as(u64, e_shentsize) * @as(u64, e_shnum);
    if (e_shoff == 0 or e_shentsize < 40 or sh_table_end > data.len) {
        return error.InvalidElf32;
    }
    for (0..e_shnum) |i| {
        const sh_off: usize = @as(usize, e_shoff) + @as(usize, e_shentsize) * i;
        const sh_type = readU32(data, sh_off + 4);
        if (sh_type != 2) continue;
        const sym_off = readU32(data, sh_off + 16);
        const sym_size = readU32(data, sh_off + 20);
        const str_idx = readU32(data, sh_off + 24);
        const entsize: usize = @max(readU32(data, sh_off + 36), 16);
        if (str_idx >= e_shnum) continue;
        const str_sh: usize = @as(usize, e_shoff) + @as(usize, e_shentsize) * @as(usize, str_idx);
        const str_off = readU32(data, str_sh + 16);
        const str_size = readU32(data, str_sh + 20);
        const sym_end_u64 = @as(u64, sym_off) + @as(u64, sym_size);
        const str_end_u64 = @as(u64, str_off) + @as(u64, str_size);
        if (sym_end_u64 > data.len or str_end_u64 > data.len) return error.InvalidElf32;
        const sym_end: usize = @intCast(sym_end_u64);
        const strtab = data[str_off..@intCast(str_end_u64)];
        var pos: usize = sym_off;
        while (pos <= sym_end and sym_end - pos >= 16) : (pos += entsize) {
            const st_name = readU32(data, pos);
            const st_value = readU32(data, pos + 4);
            const st_info = data[pos + 12];
            const st_shndx = readU16(data, pos + 14);
            const bind = st_info >> 4;
            const stype = st_info & 0xF;
            if (st_shndx == 0) continue;
            if (stype == 3 or stype == 4) continue;
            if (bind != 1 and bind != 2) continue;
            const name = cstr(strtab, st_name);
            if (name.len > 0) try map.put(name, st_value);
        }
    }
    return map;
}

pub fn checkSymbols(
    allocator: std.mem.Allocator,
    syms: *const std.StringHashMap(u32),
    err: *std.Io.Writer,
) !u8 {
    if (syms.count() < symbol_floor) {
        try err.print("sg-offsets: symbol count {d} below floor {d}\n", .{ syms.count(), symbol_floor });
        return 2;
    }
    const base_raw = syms.get(base_symbol) orelse return 0;
    const end_raw = syms.get(end_symbol) orelse {
        try err.print("sg-offsets: missing {s}\n", .{end_symbol});
        return 1;
    };

    var veneers = std.StringHashMap(u32).init(allocator);
    defer veneers.deinit();
    var it = syms.iterator();
    while (it.next()) |e| {
        if (std.mem.startsWith(u8, e.key_ptr.*, acle_prefix)) {
            const vname = e.key_ptr.*[acle_prefix.len..];
            if (syms.get(vname)) |vaddr| try veneers.put(vname, vaddr);
        }
    }
    if (veneers.count() == 0) {
        try err.print("sg-offsets: NSC region defined but 0 veneers present\n", .{});
        return 1;
    }

    const base: i64 = @intCast(base_raw);
    const size: i64 = @as(i64, @intCast(end_raw)) - base;
    var slots = std.AutoHashMap(i64, []const u8).init(allocator);
    defer slots.deinit();

    var bad: usize = 0;
    var vit = veneers.iterator();
    while (vit.next()) |v| {
        const addr: i64 = @intCast(v.value_ptr.* & ~@as(u32, 1));
        const off = addr - base;
        if (off < 0 or off >= size or @mod(off, sg_stub_bytes) != 0) {
            try err.print("sg-offsets: {s} misaligned or out-of-range at +{d} (size {d})\n", .{ v.key_ptr.*, off, size });
            bad += 1;
        } else if (slots.get(off)) |prev| {
            try err.print("sg-offsets: {s} collides with {s} at +{d}\n", .{ v.key_ptr.*, prev, off });
            bad += 1;
        } else {
            try slots.put(off, v.key_ptr.*);
        }
    }

    const want = @as(i64, @intCast(veneers.count())) * sg_stub_bytes;
    if (size < want or size - want >= sg_region_align) {
        try err.print("sg-offsets: region {d} B invalid for {d} veneers (need {d}..{d} B)\n", .{ size, veneers.count(), want, want + sg_region_align - 1 });
        bad += 1;
    }

    if (veneers.count() == tz_nsc_cgc_usb_pinned.len) {
        var matches_set = true;
        for (tz_nsc_cgc_usb_pinned) |p| {
            if (!veneers.contains(p.name)) matches_set = false;
        }
        if (matches_set) {
            for (tz_nsc_cgc_usb_pinned) |p| {
                const got: i64 = @as(i64, @intCast(veneers.get(p.name).? & ~@as(u32, 1))) - base;
                if (got != p.offset) {
                    try err.print("sg-offsets: {s} at +{d} (expected +{d})\n", .{ p.name, got, p.offset });
                    bad += 1;
                }
            }
        }
    }
    return if (bad == 0) 0 else 1;
}

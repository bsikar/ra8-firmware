//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig ELF32 section-bucket size reporter matching scripts/report/app_sizes.py
//! (`RA8FW-1495`, zero external arm-none-eabi-size required).

const std = @import("std");

pub const text_prefixes = [_][]const u8{
    ".text",      ".vectors",   ".rodata",     ".init",       ".fini",          ".gnu.sgstubs",
    ".ARM.exidx", ".ARM.extab", ".init_array", ".fini_array", ".preinit_array",
};
pub const data_prefixes = [_][]const u8{ ".data", ".sdata", ".tdata" };
pub const bss_prefixes = [_][]const u8{ ".bss", ".sbss", ".tbss", ".stack_canary", ".heap", ".stack", ".noinit" };
pub const drop_prefixes = [_][]const u8{ ".debug_", ".ARM.attributes", ".comment", ".symtab", ".strtab", ".shstrtab", ".option_setting_" };

pub const Bucket = enum { text, data, bss, ignore };

pub fn classifySection(name: []const u8) Bucket {
    for (drop_prefixes) |p| if (std.mem.startsWith(u8, name, p)) return .ignore;
    for (text_prefixes) |p| if (std.mem.startsWith(u8, name, p)) return .text;
    for (data_prefixes) |p| if (std.mem.startsWith(u8, name, p)) return .data;
    for (bss_prefixes) |p| if (std.mem.startsWith(u8, name, p)) return .bss;
    return .ignore;
}

pub const ElfSize = struct {
    name: []const u8,
    text: u64 = 0,
    data: u64 = 0,
    bss: u64 = 0,

    pub fn total(self: ElfSize) u64 {
        return self.text + self.data + self.bss;
    }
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

pub fn measureElf32(name: []const u8, data: []const u8) !ElfSize {
    if (data.len < 52 or !std.mem.eql(u8, data[0..4], "\x7fELF") or data[4] != 1 or data[5] != 1) {
        return error.InvalidElf32;
    }
    const e_shoff = readU32(data, 32);
    const e_shentsize = readU16(data, 46);
    const e_shnum = readU16(data, 48);
    const e_shstrndx = readU16(data, 50);
    if (e_shoff == 0 or e_shentsize < 40 or e_shstrndx >= e_shnum or e_shoff + @as(u32, e_shentsize) * e_shnum > data.len) {
        return error.InvalidElf32;
    }
    const shstr_off = readU32(data, e_shoff + @as(usize, e_shentsize) * e_shstrndx + 16);
    const shstr_sz = readU32(data, e_shoff + @as(usize, e_shentsize) * e_shstrndx + 20);
    if (shstr_off + shstr_sz > data.len) return error.InvalidElf32;
    const shstrtab = data[shstr_off .. shstr_off + shstr_sz];

    var out = ElfSize{ .name = name };
    for (0..e_shnum) |i| {
        const sh_off = e_shoff + @as(usize, e_shentsize) * i;
        const sh_name = readU32(data, sh_off);
        const sh_type = readU32(data, sh_off + 4);
        const sh_flags = readU32(data, sh_off + 8);
        const sh_size = readU32(data, sh_off + 20);
        if (sh_type == 0 or (sh_flags & 0x2) == 0) continue; // SHT_NULL or non-SHF_ALLOC
        const sec_name = cstr(shstrtab, sh_name);
        switch (classifySection(sec_name)) {
            .text => out.text += sh_size,
            .data => out.data += sh_size,
            .bss => out.bss += sh_size,
            .ignore => {},
        }
    }
    return out;
}

pub fn runRepo(
    allocator: std.mem.Allocator,
    io: std.Io,
    root: std.Io.Dir,
    allow_empty: bool,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !u8 {
    var list: std.ArrayList(ElfSize) = .empty;
    if (root.openDir(io, "zig-out/arm", .{ .iterate = true })) |arm_dir_val| {
        var arm_dir = arm_dir_val;
        defer arm_dir.close(io);
        var it = arm_dir.iterate();
        while (try it.next(io)) |entry| {
            if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".elf")) continue;
            const data = arm_dir.readFileAlloc(io, entry.name, allocator, .limited(32 * 1024 * 1024)) catch continue;
            defer allocator.free(data);
            const stem = entry.name[0 .. entry.name.len - 4];
            if (measureElf32(try allocator.dupe(u8, stem), data)) |s| {
                try list.append(allocator, s);
            } else |_| {}
        }
    } else |_| {}

    if (list.items.len == 0) {
        if (allow_empty) {
            try out.print("app-sizes: 0 ELF(s) in zig-out/arm (allowed under --allow-empty)\n", .{});
            return 0;
        }
        try err.print("app-sizes: FAIL -- no *.elf found under zig-out/arm; run `zig build arm` first\n", .{});
        return 1;
    }

    std.mem.sort(ElfSize, list.items, {}, struct {
        fn less(_: void, a: ElfSize, b: ElfSize) bool {
            return a.total() > b.total();
        }
    }.less);

    try out.print("| App | text (B) | data (B) | bss (B) | total (B) |\n| --- | ---: | ---: | ---: | ---: |\n", .{});
    for (list.items) |r| {
        try out.print("| {s} | {d} | {d} | {d} | {d} |\n", .{ r.name, r.text, r.data, r.bss, r.total() });
    }
    return 0;
}

test "app_sizes classifies ELF sections and rejects invalid headers" {
    const testing = std.testing;
    try testing.expectEqual(Bucket.text, classifySection(".text.main"));
    try testing.expectEqual(Bucket.data, classifySection(".data.state"));
    try testing.expectEqual(Bucket.bss, classifySection(".bss.pool"));
    try testing.expectEqual(Bucket.ignore, classifySection(".debug_info"));
    const sz: ElfSize = .{ .name = "demo", .text = 100, .data = 20, .bss = 30 };
    try testing.expectEqual(@as(u64, 150), sz.total());
    try testing.expectError(error.InvalidElf32, measureElf32("bad", "not-an-elf"));
}

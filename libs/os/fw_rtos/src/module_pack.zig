//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host build tool `module_pack`: convert a linked 32-bit ARM module ELF
//! (`-Wl,--emit-relocs`, linked with `ld/rtos_module.ld`) into a relocatable
//! `RMOD` binary image (`RA8FW-1621`).
//!
//! Usage:
//! module_pack <module.elf> <out.rmod> [--stack=<bytes>] [--use-fp] [--caps=<hex>] [--priority=<prio>] [--leave-out=<idx>]

const std = @import("std");
const elf = std.elf;
const rtos = @import("fw_rtos");

const max_elf_bytes = 16 * 1024 * 1024;

const ElfSec = struct {
    name: []const u8,
    kind: u32,
    flags: u32,
    addr: u32,
    bytes: []const u8,
    link: u32,
    info: u32,
};

fn readU16(b: []const u8, off: usize) u16 {
    return std.mem.readInt(u16, b[off..][0..2], .little);
}

fn readU32(b: []const u8, off: usize) u32 {
    return std.mem.readInt(u32, b[off..][0..4], .little);
}

fn cStr(table: []const u8, off: u32) ![]const u8 {
    if (off >= table.len) return error.Truncated;
    const tail = table[off..];
    const nul = std.mem.indexOfScalar(u8, tail, 0) orelse return error.Truncated;
    return tail[0..nul];
}

const ElfView = struct {
    bytes: []const u8,
    e_entry: u32,
    shoff: u32,
    shentsize: u16,
    shnum: u16,
    shstrndx: u16,

    fn init(bytes: []const u8) !ElfView {
        if (bytes.len < @sizeOf(elf.Elf32_Ehdr)) return error.InvalidElf;
        if (!std.mem.eql(u8, bytes[0..4], elf.MAGIC)) return error.InvalidElf;
        if (bytes[elf.EI_CLASS] != elf.ELFCLASS32 or bytes[elf.EI_DATA] != elf.ELFDATA2LSB) {
            return error.InvalidElf;
        }
        const shoff = readU32(bytes, @offsetOf(elf.Elf32_Ehdr, "e_shoff"));
        const shentsize = readU16(bytes, @offsetOf(elf.Elf32_Ehdr, "e_shentsize"));
        const shnum = readU16(bytes, @offsetOf(elf.Elf32_Ehdr, "e_shnum"));
        const shstrndx = readU16(bytes, @offsetOf(elf.Elf32_Ehdr, "e_shstrndx"));
        if (shentsize != @sizeOf(elf.Elf32_Shdr)) return error.InvalidElf;
        if (@as(u64, shoff) + @as(u64, shnum) * shentsize > bytes.len) return error.Truncated;
        return .{
            .bytes = bytes,
            .e_entry = readU32(bytes, @offsetOf(elf.Elf32_Ehdr, "e_entry")),
            .shoff = shoff,
            .shentsize = shentsize,
            .shnum = shnum,
            .shstrndx = shstrndx,
        };
    }

    fn rawSec(self: ElfView, idx: u32) !struct { sec: ElfSec, name_off: u32 } {
        if (idx >= self.shnum) return error.Truncated;
        const off = @as(usize, self.shoff) + @as(usize, idx) * self.shentsize;
        const sh = self.bytes[off .. off + @sizeOf(elf.Elf32_Shdr)];
        const sh_type = readU32(sh, @offsetOf(elf.Elf32_Shdr, "sh_type"));
        const sh_offset = readU32(sh, @offsetOf(elf.Elf32_Shdr, "sh_offset"));
        const sh_size = readU32(sh, @offsetOf(elf.Elf32_Shdr, "sh_size"));
        const sec_bytes: []const u8 = if (sh_type == elf.SHT_NOBITS)
            &.{}
        else blk: {
            if (@as(u64, sh_offset) + sh_size > self.bytes.len) return error.Truncated;
            break :blk self.bytes[sh_offset .. sh_offset + sh_size];
        };
        return .{
            .name_off = readU32(sh, @offsetOf(elf.Elf32_Shdr, "sh_name")),
            .sec = .{
                .name = &.{},
                .kind = sh_type,
                .flags = readU32(sh, @offsetOf(elf.Elf32_Shdr, "sh_flags")),
                .addr = readU32(sh, @offsetOf(elf.Elf32_Shdr, "sh_addr")),
                .bytes = sec_bytes,
                .link = readU32(sh, @offsetOf(elf.Elf32_Shdr, "sh_link")),
                .info = readU32(sh, @offsetOf(elf.Elf32_Shdr, "sh_info")),
            },
        };
    }

    fn section(self: ElfView, idx: u32) !ElfSec {
        var r = try self.rawSec(idx);
        const strtab = try self.rawSec(self.shstrndx);
        r.sec.name = try cStr(strtab.sec.bytes, r.name_off);
        return r.sec;
    }

    fn symbolNamed(self: ElfView, target_name: []const u8) !?u32 {
        for (0..self.shnum) |i| {
            const symtab = try self.section(@intCast(i));
            if (symtab.kind != elf.SHT_SYMTAB) continue;
            const strtab = try self.section(symtab.link);
            const count = symtab.bytes.len / @sizeOf(elf.Elf32_Sym);
            for (0..count) |s_idx| {
                const ent = symtab.bytes[s_idx * @sizeOf(elf.Elf32_Sym) ..][0..@sizeOf(elf.Elf32_Sym)];
                const name = try cStr(strtab.bytes, readU32(ent, @offsetOf(elf.Elf32_Sym, "st_name")));
                if (std.mem.eql(u8, name, target_name)) {
                    return readU32(ent, @offsetOf(elf.Elf32_Sym, "st_value"));
                }
            }
        }
        return null;
    }
};

fn armKindMovesWithModule(kind: u8) bool {
    return switch (kind) {
        0, 3, 9, 24, 25, 26, 42, 96 => true,
        else => false,
    };
}

pub fn main(init: std.process.Init) u8 {
    const io = init.io;
    const alloc = init.arena.allocator();
    const args = init.minimal.args.toSlice(alloc) catch return 2;
    if (args.len < 3) {
        std.Io.File.stderr().writeStreamingAll(
            io,
            "usage: module_pack <module.elf> <out.rmod> [--stack=N] [--use-fp] [--caps=HEX] [--priority=N] [--leave-out=N]\n",
        ) catch {};
        return 2;
    }

    var stack_size: u32 = 2048;
    var flags: u16 = 0;
    var caps_word: u32 = @bitCast(rtos.grant.Capabilities.all_standard);
    var priority: rtos.Priority = rtos.config.prio_normal;
    var leave_out: ?usize = null;

    for (args[3..]) |arg| {
        if (std.mem.eql(u8, arg, "--use-fp")) {
            flags |= rtos.module_loader.flag_use_fp;
        } else if (std.mem.startsWith(u8, arg, "--stack=")) {
            stack_size = std.fmt.parseInt(u32, arg["--stack=".len..], 10) catch return 2;
        } else if (std.mem.startsWith(u8, arg, "--caps=")) {
            caps_word = std.fmt.parseInt(u32, arg["--caps=".len..], 0) catch return 2;
        } else if (std.mem.startsWith(u8, arg, "--priority=")) {
            priority = std.fmt.parseInt(rtos.Priority, arg["--priority=".len..], 10) catch return 2;
        } else if (std.mem.startsWith(u8, arg, "--leave-out=")) {
            leave_out = std.fmt.parseInt(usize, arg["--leave-out=".len..], 10) catch return 2;
        } else {
            std.Io.File.stderr().writeStreamingAll(io, "unknown flag\n") catch {};
            return 2;
        }
    }

    const cwd = std.Io.Dir.cwd();
    const elf_bytes = cwd.readFileAlloc(io, args[1], alloc, .limited(max_elf_bytes)) catch |e| {
        std.debug.print("module_pack: read {s}: {t}\n", .{ args[1], e });
        return 2;
    };

    const view = ElfView.init(elf_bytes) catch |e| {
        std.debug.print("module_pack: bad elf {s}: {t}\n", .{ args[1], e });
        return 2;
    };

    const flash_start = (view.symbolNamed("__FLASH_segment_start__") catch return 2) orelse 0x0003_0000;
    const rodata_end = (view.symbolNamed("__rodata_end__") catch return 2) orelse return 2;
    const ram_start = (view.symbolNamed("__RAM_segment_start__") catch return 2) orelse 0x1000_0000;
    const data_end = (view.symbolNamed("__data_end__") catch return 2) orelse ram_start;
    const bss_end = (view.symbolNamed("__bss_end__") catch return 2) orelse data_end;
    const sgot = (view.symbolNamed("_sgot") catch return 2) orelse ram_start;
    const egot = (view.symbolNamed("_egot") catch return 2) orelse sgot;

    if (rodata_end <= flash_start or data_end < ram_start or bss_end < data_end) return 2;
    const code_len: usize = rodata_end - flash_start;
    const data_len: usize = data_end - ram_start;
    const bss_len: u32 = bss_end - data_end;

    const code_buf = alloc.alloc(u8, code_len) catch return 2;
    @memset(code_buf, 0);
    const data_buf = alloc.alloc(u8, data_len) catch return 2;
    @memset(data_buf, 0);

    for (0..view.shnum) |i| {
        const sec = view.section(@intCast(i)) catch return 2;
        if ((sec.flags & elf.SHF_ALLOC) == 0 or sec.kind == elf.SHT_NOBITS or sec.bytes.len == 0) continue;
        if (sec.addr >= flash_start and sec.addr + sec.bytes.len <= rodata_end) {
            const off = sec.addr - flash_start;
            @memcpy(code_buf[off .. off + sec.bytes.len], sec.bytes);
        } else if (sec.addr >= ram_start and sec.addr + sec.bytes.len <= data_end) {
            const off = sec.addr - ram_start;
            @memcpy(data_buf[off .. off + sec.bytes.len], sec.bytes);
        }
    }

    var sites: std.ArrayList(u32) = .empty;
    var got_vma = sgot;
    while (got_vma + 4 <= egot) : (got_vma += 4) {
        const off = got_vma - ram_start;
        if (readU32(data_buf, off) != 0) sites.append(alloc, off) catch return 2;
    }

    for (0..view.shnum) |i| {
        const rels = view.section(@intCast(i)) catch return 2;
        const rec_size: usize = switch (rels.kind) {
            elf.SHT_REL => @sizeOf(elf.Elf32_Rel),
            elf.SHT_RELA => @sizeOf(elf.Elf32_Rela),
            else => continue,
        };
        const target_sec = view.section(rels.info) catch return 2;
        if ((target_sec.flags & elf.SHF_ALLOC) == 0 or (target_sec.flags & elf.SHF_EXECINSTR) != 0) continue;
        if (target_sec.addr < ram_start or target_sec.addr >= data_end) continue;
        if (rels.bytes.len % rec_size != 0) return 2;
        var idx: usize = 0;
        while (idx < rels.bytes.len / rec_size) : (idx += 1) {
            const rec = rels.bytes[idx * rec_size ..][0..rec_size];
            const info = readU32(rec, @offsetOf(elf.Elf32_Rel, "r_info"));
            const kind: u8 = @truncate(info);
            if (armKindMovesWithModule(kind)) continue;
            if (kind != 2 and kind != 38) {
                std.debug.print("module_pack: unsupported reloc kind {d} in {s}\n", .{ kind, target_sec.name });
                return 1;
            }
            const site_vma = readU32(rec, @offsetOf(elf.Elf32_Rel, "r_offset"));
            if (site_vma < ram_start or site_vma > data_end or data_end - site_vma < 4 or (site_vma % 4) != 0) return 1;
            sites.append(alloc, site_vma - ram_start) catch return 2;
        }
    }

    std.mem.sort(u32, sites.items, {}, std.sort.asc(u32));
    var unique_sites: std.ArrayList(rtos.module.RelocEntry) = .empty;
    var prev_off: ?u32 = null;
    for (sites.items) |off| {
        if (prev_off != null and prev_off.? == off) continue;
        prev_off = off;
        unique_sites.append(alloc, .{ .offset_in_data = off }) catch return 2;
    }

    if (leave_out) |drop_idx| {
        if (drop_idx < unique_sites.items.len) _ = unique_sites.orderedRemove(drop_idx);
    }

    for (unique_sites.items) |rel| {
        const off = rel.offset_in_data;
        const val = readU32(data_buf, off);
        const encoded: u32 = if (val >= flash_start and val < rodata_end)
            val - flash_start
        else if (val >= ram_start and val <= bss_end)
            0x8000_0000 | (val - ram_start)
        else {
            std.debug.print("module_pack: out-of-module pointer 0x{x:0>8} at data+0x{x}\n", .{ val, off });
            return 1;
        };
        std.mem.writeInt(u32, data_buf[off..][0..4], encoded, .little);
    }

    const entry_off = (view.e_entry & ~@as(u32, 1)) - flash_start;
    const max_out = @sizeOf(rtos.module.ModuleHeader) +
        unique_sites.items.len * @sizeOf(rtos.module.RelocEntry) +
        code_buf.len + data_buf.len + 64;
    const out_buf = alloc.alloc(u8, max_out) catch return 2;

    const packed_slice = rtos.module.packImage(out_buf, .{
        .flags = flags,
        .code = code_buf,
        .data = data_buf,
        .bss_size = bss_len,
        .entry_offset = entry_off,
        .stack_size = stack_size,
        .relocs = unique_sites.items,
        .requested_caps = @bitCast(caps_word),
        .priority = priority,
    }) catch |e| {
        std.debug.print("module_pack: packImage failed: {t}\n", .{e});
        return 1;
    };

    cwd.writeFile(io, .{ .sub_path = args[2], .data = packed_slice }) catch |e| {
        std.debug.print("module_pack: write {s}: {t}\n", .{ args[2], e });
        return 2;
    };
    return 0;
}

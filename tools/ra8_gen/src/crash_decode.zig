//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host post-mortem crashdump decoder & ELF/DWARF symbolizer (`RA8FW-1815`):
//! `ra8_gen crash-decode <dump.bin> [--elf <firmware.elf>] [--json]`
//! `ra8_gen crash-decode --selftest`
//!
//! Decodes `RA8C` v1 binary crashdumps emitted by `libs/core/fw_log/src/crashdump.zig`,
//! validates the trailing IEEE 802.3 CRC-32, decodes Armv8-M `CFSR`/`HFSR`
//! fault bits, and optionally resolves `PC`, `LR`, and stack return-address
//! candidates against an ELF32/ELF64 `.symtab` and DWARF `.debug_info`/`.debug_line`.

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const magic: [4]u8 = .{ 'R', 'A', '8', 'C' };
pub const format_version: u16 = 1;
pub const max_task_name_len: usize = 16;
pub const max_stack_bytes: usize = 512;
pub const header_bytes: usize = 176;
pub const crc_bytes: usize = 4;

pub const DecodeError = error{
    Truncated,
    InvalidMagic,
    UnsupportedVersion,
    InvalidHeader,
    ChecksumMismatch,
};

pub const FaultKind = enum(u8) {
    unknown = 0,
    hard_fault = 1,
    mem_manage = 2,
    bus_fault = 3,
    usage_fault = 4,
    secure_fault = 5,
    watchdog = 6,
    panic = 7,
    nmi = 8,

    pub fn fromU8(v: u8) FaultKind {
        return switch (v) {
            1 => .hard_fault,
            2 => .mem_manage,
            3 => .bus_fault,
            4 => .usage_fault,
            5 => .secure_fault,
            6 => .watchdog,
            7 => .panic,
            8 => .nmi,
            else => .unknown,
        };
    }

    pub fn name(self: FaultKind) []const u8 {
        return @tagName(self);
    }
};

pub const CrashDump = struct {
    boot_count: u32 = 0,
    uptime_us: u64 = 0,
    active_task_id: u16 = 0,
    active_task_name_len: u8 = 0,
    active_task_name: [max_task_name_len]u8 = @splat(0),
    exc_number: u32 = 0,
    fault_kind: FaultKind = .unknown,
    r: [13]u32 = @splat(0),
    sp: u32 = 0,
    lr: u32 = 0,
    pc: u32 = 0,
    xpsr: u32 = 0,
    msp: u32 = 0,
    psp: u32 = 0,
    primask: u32 = 0,
    control: u32 = 0,
    exc_return: u32 = 0,
    cfsr: u32 = 0,
    hfsr: u32 = 0,
    dfsr: u32 = 0,
    mmfar: u32 = 0,
    bfar: u32 = 0,
    afsr: u32 = 0,
    sfsr: u32 = 0,
    sfar: u32 = 0,
    stack_base_addr: u32 = 0,
    stack_len: u16 = 0,
    stack_bytes: [max_stack_bytes]u8 = @splat(0),
    crc32: u32 = 0,

    pub fn taskName(self: *const CrashDump) []const u8 {
        const n: usize = @min(@as(usize, self.active_task_name_len), max_task_name_len);
        return self.active_task_name[0..n];
    }

    pub fn stackSlice(self: *const CrashDump) []const u8 {
        const n: usize = @min(@as(usize, self.stack_len), max_stack_bytes);
        return self.stack_bytes[0..n];
    }
};

pub fn decodeBinary(bytes: []const u8) DecodeError!CrashDump {
    if (bytes.len < header_bytes + crc_bytes) return error.Truncated;
    if (!std.mem.eql(u8, bytes[0..4], &magic)) return error.InvalidMagic;
    const ver = std.mem.readInt(u16, bytes[4..6], .little);
    if (ver != format_version) return error.UnsupportedVersion;
    const hdr_len = std.mem.readInt(u16, bytes[6..8], .little);
    if (hdr_len != header_bytes) return error.InvalidHeader;

    const total = std.mem.readInt(u32, bytes[8..12], .little);
    const stack_len = std.mem.readInt(u16, bytes[172..174], .little);
    if (stack_len > max_stack_bytes) return error.InvalidHeader;
    if (total != header_bytes + @as(u32, stack_len) + crc_bytes) return error.InvalidHeader;
    if (bytes.len < total) return error.Truncated;

    const payload_end = header_bytes + @as(usize, stack_len);
    const stored_crc = std.mem.readInt(u32, bytes[payload_end..][0..4], .little);
    if (std.hash.Crc32.hash(bytes[0..payload_end]) != stored_crc) return error.ChecksumMismatch;

    const name_len: usize = bytes[27];
    if (name_len > max_task_name_len) return error.InvalidHeader;

    var dump = CrashDump{
        .boot_count = std.mem.readInt(u32, bytes[12..16], .little),
        .uptime_us = std.mem.readInt(u64, bytes[16..24], .little),
        .active_task_id = std.mem.readInt(u16, bytes[24..26], .little),
        .fault_kind = FaultKind.fromU8(bytes[26]),
        .active_task_name_len = @intCast(name_len),
        .exc_number = std.mem.readInt(u32, bytes[28..32], .little),
        .stack_base_addr = std.mem.readInt(u32, bytes[168..172], .little),
        .stack_len = stack_len,
        .crc32 = stored_crc,
    };
    @memcpy(dump.active_task_name[0..name_len], bytes[32 .. 32 + name_len]);

    var off: usize = 48;
    for (&dump.r) |*reg| {
        reg.* = std.mem.readInt(u32, bytes[off..][0..4], .little);
        off += 4;
    }
    dump.sp = std.mem.readInt(u32, bytes[100..104], .little);
    dump.lr = std.mem.readInt(u32, bytes[104..108], .little);
    dump.pc = std.mem.readInt(u32, bytes[108..112], .little);
    dump.xpsr = std.mem.readInt(u32, bytes[112..116], .little);
    dump.msp = std.mem.readInt(u32, bytes[116..120], .little);
    dump.psp = std.mem.readInt(u32, bytes[120..124], .little);
    dump.primask = std.mem.readInt(u32, bytes[124..128], .little);
    dump.control = std.mem.readInt(u32, bytes[128..132], .little);
    dump.exc_return = std.mem.readInt(u32, bytes[132..136], .little);

    dump.cfsr = std.mem.readInt(u32, bytes[136..140], .little);
    dump.hfsr = std.mem.readInt(u32, bytes[140..144], .little);
    dump.dfsr = std.mem.readInt(u32, bytes[144..148], .little);
    dump.mmfar = std.mem.readInt(u32, bytes[148..152], .little);
    dump.bfar = std.mem.readInt(u32, bytes[152..156], .little);
    dump.afsr = std.mem.readInt(u32, bytes[156..160], .little);
    dump.sfsr = std.mem.readInt(u32, bytes[160..164], .little);
    dump.sfar = std.mem.readInt(u32, bytes[164..168], .little);

    @memcpy(dump.stack_bytes[0..stack_len], bytes[header_bytes..payload_end]);
    return dump;
}

pub const ElfSymbol = struct {
    addr: u64,
    size: u64,
    name: []const u8,
};

pub const ResolvedLocation = struct {
    symbol: ?[]const u8 = null,
    offset: u64 = 0,
    file_name: ?[]const u8 = null,
    line: u64 = 0,
    column: u64 = 0,
};

pub const Symbolizer = struct {
    alloc: std.mem.Allocator,
    elf_bytes: []const u8,
    is_arm: bool = false,
    symbols: []ElfSymbol = &.{},
    dwarf: ?std.debug.Dwarf = null,

    pub fn load(alloc: std.mem.Allocator, elf_bytes: []const u8) !Symbolizer {
        if (elf_bytes.len < 52 or !std.mem.eql(u8, elf_bytes[0..4], "\x7FELF")) {
            return error.InvalidElf;
        }
        const class = elf_bytes[4];
        const data_enc = elf_bytes[5];
        if (data_enc != 1) return error.UnsupportedElfEndian;

        var self = Symbolizer{
            .alloc = alloc,
            .elf_bytes = elf_bytes,
        };
        if (class == 1) {
            try self.parseElf32();
        } else if (class == 2) {
            try self.parseElf64();
        } else {
            return error.UnsupportedElfClass;
        }
        return self;
    }

    pub fn deinit(self: *Symbolizer) void {
        if (self.dwarf) |*d| d.deinit(self.alloc);
        if (self.symbols.len > 0) self.alloc.free(self.symbols);
    }

    fn parseElf32(self: *Symbolizer) !void {
        const b = self.elf_bytes;
        const machine = std.mem.readInt(u16, b[18..20], .little);
        self.is_arm = (machine == @backingInt(std.elf.EM.ARM));
        const shoff: usize = std.mem.readInt(u32, b[32..36], .little);
        const shentsize: usize = std.mem.readInt(u16, b[46..48], .little);
        const shnum: usize = std.mem.readInt(u16, b[48..50], .little);
        const shstrndx: usize = std.mem.readInt(u16, b[50..52], .little);
        if (shoff == 0 or shentsize < 40 or shnum == 0) return;
        const sh_bytes = std.math.mul(usize, shentsize, shnum) catch return error.TruncatedElf;
        if (shoff > b.len or sh_bytes > b.len - shoff) return error.TruncatedElf;

        const shstr = readSecSlice32(b, shoff, shentsize, shnum, shstrndx) orelse &.{};
        var dwarf = std.debug.Dwarf{};
        var has_dwarf_info = false;
        var has_dwarf_abbrev = false;

        var symtab_slice: ?[]const u8 = null;
        var symtab_entsize: usize = 16;
        var strtab_slice: ?[]const u8 = null;

        for (0..shnum) |idx| {
            const off = shoff + idx * shentsize;
            const sh_name = std.mem.readInt(u32, b[off..][0..4], .little);
            const sh_type = std.mem.readInt(u32, b[off + 4 ..][0..4], .little);
            const sec_off: usize = std.mem.readInt(u32, b[off + 16 ..][0..4], .little);
            const sec_size: usize = std.mem.readInt(u32, b[off + 20 ..][0..4], .little);
            const sh_link: usize = std.mem.readInt(u32, b[off + 24 ..][0..4], .little);
            const sh_entsize: usize = std.mem.readInt(u32, b[off + 36 ..][0..4], .little);

            if (sh_type == std.elf.SHT_NOBITS or sec_off > b.len or sec_size > b.len - sec_off) continue;
            const sec_data = b[sec_off .. sec_off + sec_size];
            const sec_name = cStrAt(shstr, sh_name);

            if (sh_type == std.elf.SHT_SYMTAB) {
                symtab_slice = sec_data;
                if (sh_entsize >= 16) symtab_entsize = sh_entsize;
                strtab_slice = readSecSlice32(b, shoff, shentsize, shnum, sh_link);
            }
            if (attachDwarfSection(&dwarf, sec_name, sec_data)) |id| {
                if (id == .debug_info) has_dwarf_info = true;
                if (id == .debug_abbrev) has_dwarf_abbrev = true;
            }
        }

        if (symtab_slice) |st| {
            if (strtab_slice) |strs| {
                try self.loadSymtab32(st, symtab_entsize, strs);
            }
        }
        if (has_dwarf_info and has_dwarf_abbrev) {
            if (dwarf.open(self.alloc, .little)) |_| {
                self.dwarf = dwarf;
            } else |_| {
                dwarf.deinit(self.alloc);
            }
        }
    }

    fn parseElf64(self: *Symbolizer) !void {
        const b = self.elf_bytes;
        if (b.len < 64) return error.TruncatedElf;
        const machine = std.mem.readInt(u16, b[18..20], .little);
        self.is_arm = (machine == @backingInt(std.elf.EM.ARM));
        const shoff = std.math.cast(usize, std.mem.readInt(u64, b[40..48], .little)) orelse return error.TruncatedElf;
        const shentsize: usize = std.mem.readInt(u16, b[58..60], .little);
        const shnum: usize = std.mem.readInt(u16, b[60..62], .little);
        const shstrndx: usize = std.mem.readInt(u16, b[62..64], .little);
        if (shoff == 0 or shentsize < 64 or shnum == 0) return;
        const sh_bytes = std.math.mul(usize, shentsize, shnum) catch return error.TruncatedElf;
        if (shoff > b.len or sh_bytes > b.len - shoff) return error.TruncatedElf;

        const shstr = readSecSlice64(b, shoff, shentsize, shnum, shstrndx) orelse &.{};
        var dwarf = std.debug.Dwarf{};
        var has_dwarf_info = false;
        var has_dwarf_abbrev = false;

        var symtab_slice: ?[]const u8 = null;
        var symtab_entsize: usize = 24;
        var strtab_slice: ?[]const u8 = null;

        for (0..shnum) |idx| {
            const off = shoff + idx * shentsize;
            const sh_name = std.mem.readInt(u32, b[off..][0..4], .little);
            const sh_type = std.mem.readInt(u32, b[off + 4 ..][0..4], .little);
            const sec_off = std.math.cast(usize, std.mem.readInt(u64, b[off + 24 ..][0..8], .little)) orelse continue;
            const sec_size = std.math.cast(usize, std.mem.readInt(u64, b[off + 32 ..][0..8], .little)) orelse continue;
            const sh_link: usize = std.mem.readInt(u32, b[off + 40 ..][0..4], .little);
            const sh_entsize = std.math.cast(usize, std.mem.readInt(u64, b[off + 56 ..][0..8], .little)) orelse continue;

            if (sh_type == std.elf.SHT_NOBITS or sec_off > b.len or sec_size > b.len - sec_off) continue;
            const sec_data = b[sec_off .. sec_off + sec_size];
            const sec_name = cStrAt(shstr, sh_name);

            if (sh_type == std.elf.SHT_SYMTAB) {
                symtab_slice = sec_data;
                if (sh_entsize >= 24) symtab_entsize = sh_entsize;
                strtab_slice = readSecSlice64(b, shoff, shentsize, shnum, sh_link);
            }
            if (attachDwarfSection(&dwarf, sec_name, sec_data)) |id| {
                if (id == .debug_info) has_dwarf_info = true;
                if (id == .debug_abbrev) has_dwarf_abbrev = true;
            }
        }

        if (symtab_slice) |st| {
            if (strtab_slice) |strs| {
                try self.loadSymtab64(st, symtab_entsize, strs);
            }
        }
        if (has_dwarf_info and has_dwarf_abbrev) {
            if (dwarf.open(self.alloc, .little)) |_| {
                self.dwarf = dwarf;
            } else |_| {
                dwarf.deinit(self.alloc);
            }
        }
    }

    fn loadSymtab32(self: *Symbolizer, symtab: []const u8, entsize: usize, strtab: []const u8) !void {
        if (entsize < 16) return;
        var list = std.ArrayList(ElfSymbol).empty;
        errdefer list.deinit(self.alloc);
        var off: usize = 0;
        while (symtab.len - off >= entsize) : (off += entsize) {
            const st_name = std.mem.readInt(u32, symtab[off..][0..4], .little);
            const raw_val: u64 = std.mem.readInt(u32, symtab[off + 4 ..][0..4], .little);
            const st_size: u64 = std.mem.readInt(u32, symtab[off + 8 ..][0..4], .little);
            const st_info = symtab[off + 12];
            const sym_type = st_info & 0x0F;
            if (sym_type != std.elf.STT_FUNC and sym_type != std.elf.STT_NOTYPE) continue;
            const name = cStrAt(strtab, st_name);
            if (name.len == 0 or raw_val == 0) continue;
            const addr = if (self.is_arm) raw_val & ~@as(u64, 1) else raw_val;
            try list.append(self.alloc, .{ .addr = addr, .size = st_size, .name = name });
        }
        std.mem.sort(ElfSymbol, list.items, {}, symbolLess);
        self.symbols = try list.toOwnedSlice(self.alloc);
    }

    fn loadSymtab64(self: *Symbolizer, symtab: []const u8, entsize: usize, strtab: []const u8) !void {
        if (entsize < 24) return;
        var list = std.ArrayList(ElfSymbol).empty;
        errdefer list.deinit(self.alloc);
        var off: usize = 0;
        while (symtab.len - off >= entsize) : (off += entsize) {
            const st_name = std.mem.readInt(u32, symtab[off..][0..4], .little);
            const st_info = symtab[off + 4];
            const raw_val = std.mem.readInt(u64, symtab[off + 8 ..][0..8], .little);
            const st_size = std.mem.readInt(u64, symtab[off + 16 ..][0..8], .little);
            const sym_type = st_info & 0x0F;
            if (sym_type != std.elf.STT_FUNC and sym_type != std.elf.STT_NOTYPE) continue;
            const name = cStrAt(strtab, st_name);
            if (name.len == 0 or raw_val == 0) continue;
            const addr = if (self.is_arm) raw_val & ~@as(u64, 1) else raw_val;
            try list.append(self.alloc, .{ .addr = addr, .size = st_size, .name = name });
        }
        std.mem.sort(ElfSymbol, list.items, {}, symbolLess);
        self.symbols = try list.toOwnedSlice(self.alloc);
    }

    pub fn resolve(self: *Symbolizer, text_arena: std.mem.Allocator, raw_addr: u32) ResolvedLocation {
        const addr: u64 = if (self.is_arm) (@as(u64, raw_addr) & ~@as(u64, 1)) else @as(u64, raw_addr);
        var loc = ResolvedLocation{};

        if (self.lookupSymtab(addr)) |hit| {
            loc.symbol = hit.name;
            loc.offset = addr - hit.addr;
        }
        if (self.dwarf) |*d| {
            if (loc.symbol == null) {
                if (d.getSymbolName(addr)) |n| {
                    loc.symbol = n;
                    loc.offset = 0;
                }
            }
            if (d.findCompileUnit(.little, addr)) |cu| {
                if (d.getLineNumberInfo(self.alloc, text_arena, .little, cu, addr)) |src| {
                    loc.file_name = src.file_name;
                    loc.line = src.line;
                    loc.column = src.column;
                } else |_| {}
            } else |_| {}
        }
        return loc;
    }

    fn lookupSymtab(self: *const Symbolizer, addr: u64) ?ElfSymbol {
        var best: ?ElfSymbol = null;
        for (self.symbols) |sym| {
            if (sym.addr > addr) break;
            if (sym.size > 0 and addr - sym.addr < sym.size) {
                return sym;
            }
            if (sym.size == 0 and addr - sym.addr < 0x1000) {
                best = sym;
            }
        }
        return best;
    }
};

fn symbolLess(_: void, a: ElfSymbol, b: ElfSymbol) bool {
    return a.addr < b.addr;
}

fn readSecSlice32(b: []const u8, shoff: usize, shentsize: usize, shnum: usize, idx: usize) ?[]const u8 {
    if (idx >= shnum) return null;
    const off = shoff + idx * shentsize;
    const sec_off: usize = std.mem.readInt(u32, b[off + 16 ..][0..4], .little);
    const sec_size: usize = std.mem.readInt(u32, b[off + 20 ..][0..4], .little);
    if (sec_off > b.len or sec_size > b.len - sec_off) return null;
    return b[sec_off .. sec_off + sec_size];
}

fn readSecSlice64(b: []const u8, shoff: usize, shentsize: usize, shnum: usize, idx: usize) ?[]const u8 {
    if (idx >= shnum) return null;
    const off = shoff + idx * shentsize;
    const sec_off = std.math.cast(usize, std.mem.readInt(u64, b[off + 24 ..][0..8], .little)) orelse return null;
    const sec_size = std.math.cast(usize, std.mem.readInt(u64, b[off + 32 ..][0..8], .little)) orelse return null;
    if (sec_off > b.len or sec_size > b.len - sec_off) return null;
    return b[sec_off .. sec_off + sec_size];
}

fn cStrAt(table: []const u8, offset: u32) []const u8 {
    const start: usize = offset;
    if (start >= table.len) return "";
    const end = std.mem.indexOfScalarPos(u8, table, start, 0) orelse table.len;
    return table[start..end];
}

fn attachDwarfSection(dwarf: *std.debug.Dwarf, name: []const u8, data: []const u8) ?std.debug.Dwarf.Section.Id {
    const id: std.debug.Dwarf.Section.Id = if (std.mem.eql(u8, name, ".debug_info"))
        .debug_info
    else if (std.mem.eql(u8, name, ".debug_abbrev"))
        .debug_abbrev
    else if (std.mem.eql(u8, name, ".debug_str"))
        .debug_str
    else if (std.mem.eql(u8, name, ".debug_str_offsets"))
        .debug_str_offsets
    else if (std.mem.eql(u8, name, ".debug_line"))
        .debug_line
    else if (std.mem.eql(u8, name, ".debug_line_str"))
        .debug_line_str
    else if (std.mem.eql(u8, name, ".debug_ranges"))
        .debug_ranges
    else if (std.mem.eql(u8, name, ".debug_loclists"))
        .debug_loclists
    else if (std.mem.eql(u8, name, ".debug_rnglists"))
        .debug_rnglists
    else if (std.mem.eql(u8, name, ".debug_addr"))
        .debug_addr
    else if (std.mem.eql(u8, name, ".debug_names"))
        .debug_names
    else
        return null;

    dwarf.sections[@backingInt(id)] = .{ .data = data, .owned = false };
    return id;
}

pub fn formatCfsrFlags(cfsr: u32, buf: []u8) []const u8 {
    const Flag = struct { bit: u5, label: []const u8 };
    const flags = [_]Flag{
        .{ .bit = 0, .label = "IACCVIOL" },
        .{ .bit = 1, .label = "DACCVIOL" },
        .{ .bit = 3, .label = "MUNSTKERR" },
        .{ .bit = 4, .label = "MSTKERR" },
        .{ .bit = 5, .label = "MLSPERR" },
        .{ .bit = 7, .label = "MMARVALID" },
        .{ .bit = 8, .label = "IBUSERR" },
        .{ .bit = 9, .label = "PRECISERR" },
        .{ .bit = 10, .label = "IMPRECISERR" },
        .{ .bit = 11, .label = "UNSTKERR" },
        .{ .bit = 12, .label = "STKERR" },
        .{ .bit = 13, .label = "LSPERR" },
        .{ .bit = 15, .label = "BFARVALID" },
        .{ .bit = 16, .label = "UNDEFINSTR" },
        .{ .bit = 17, .label = "INVSTATE" },
        .{ .bit = 18, .label = "INVPC" },
        .{ .bit = 19, .label = "NOCP" },
        .{ .bit = 20, .label = "STKOF" },
        .{ .bit = 24, .label = "UNALIGNED" },
        .{ .bit = 25, .label = "DIVBYZERO" },
    };
    return formatFlagBits(cfsr, &flags, buf);
}

pub fn formatHfsrFlags(hfsr: u32, buf: []u8) []const u8 {
    const Flag = struct { bit: u5, label: []const u8 };
    const flags = [_]Flag{
        .{ .bit = 1, .label = "VECTTBL" },
        .{ .bit = 30, .label = "FORCED" },
        .{ .bit = 31, .label = "DEBUGEVT" },
    };
    return formatFlagBits(hfsr, &flags, buf);
}

fn formatFlagBits(value: u32, flags: anytype, buf: []u8) []const u8 {
    var pos: usize = 0;
    for (flags) |f| {
        if ((value & (@as(u32, 1) << f.bit)) == 0) continue;
        if (pos > 0) {
            if (pos + 1 >= buf.len) break;
            buf[pos] = '|';
            pos += 1;
        }
        if (pos + f.label.len > buf.len) break;
        @memcpy(buf[pos .. pos + f.label.len], f.label);
        pos += f.label.len;
    }
    if (pos == 0) {
        const none = "NONE";
        const n: usize = @min(none.len, buf.len);
        @memcpy(buf[0..n], none[0..n]);
        return buf[0..n];
    }
    return buf[0..pos];
}

pub fn renderTextReport(
    text_arena: std.mem.Allocator,
    dump: *const CrashDump,
    sym: ?*Symbolizer,
    out: *std.Io.Writer,
) !void {
    var cfsr_buf: [192]u8 = undefined;
    var hfsr_buf: [64]u8 = undefined;
    const cfsr_str = formatCfsrFlags(dump.cfsr, &cfsr_buf);
    const hfsr_str = formatHfsrFlags(dump.hfsr, &hfsr_buf);

    try out.print("RA8 Crashdump Report (RA8C v{d}, CRC32=0x{x:0>8})\n", .{ format_version, dump.crc32 });
    try out.print("  Fault:  {s} (exc #{d})\n", .{ dump.fault_kind.name(), dump.exc_number });
    try out.print("  Boot:   #{d}  Uptime: {d} us\n", .{ dump.boot_count, dump.uptime_us });
    try out.print("  Task:   id={d} name=\"{s}\"\n", .{ dump.active_task_id, dump.taskName() });
    try out.print("  SCB:    CFSR=0x{x:0>8} ({s})\n", .{ dump.cfsr, cfsr_str });
    try out.print("          HFSR=0x{x:0>8} ({s}) DFSR=0x{x:0>8}\n", .{ dump.hfsr, hfsr_str, dump.dfsr });
    try out.print("          MMFAR=0x{x:0>8} BFAR=0x{x:0>8} SFSR=0x{x:0>8} SFAR=0x{x:0>8}\n", .{
        dump.mmfar, dump.bfar, dump.sfsr, dump.sfar,
    });
    try out.print("  Regs:   R0=0x{x:0>8} R1=0x{x:0>8} R2=0x{x:0>8} R3=0x{x:0>8}\n", .{
        dump.r[0], dump.r[1], dump.r[2], dump.r[3],
    });
    try out.print("          R4=0x{x:0>8} R5=0x{x:0>8} R6=0x{x:0>8} R7=0x{x:0>8}\n", .{
        dump.r[4], dump.r[5], dump.r[6], dump.r[7],
    });
    try out.print("          R8=0x{x:0>8} R9=0x{x:0>8} R10=0x{x:0>8} R11=0x{x:0>8} R12=0x{x:0>8}\n", .{
        dump.r[8], dump.r[9], dump.r[10], dump.r[11], dump.r[12],
    });
    try out.print("          SP=0x{x:0>8} LR=0x{x:0>8} PC=0x{x:0>8} xPSR=0x{x:0>8}\n", .{
        dump.sp, dump.lr, dump.pc, dump.xpsr,
    });
    try out.print("          MSP=0x{x:0>8} PSP=0x{x:0>8} EXC_RETURN=0x{x:0>8}\n", .{
        dump.msp, dump.psp, dump.exc_return,
    });

    try out.writeAll("  Backtrace:\n");
    try writeFrameLine(text_arena, out, 0, "PC", dump.pc, sym);
    if (dump.lr != 0 and (dump.lr & 0xF000_0000) != 0xF000_0000) {
        try writeFrameLine(text_arena, out, 1, "LR", dump.lr, sym);
    }

    if (sym) |s| {
        const stack = dump.stackSlice();
        var frame_idx: usize = 2;
        var off: usize = 0;
        while (off + 4 <= stack.len and frame_idx < 16) : (off += 4) {
            const word = std.mem.readInt(u32, stack[off..][0..4], .little);
            if (word == 0 or (word & 0xF000_0000) == 0xF000_0000) continue;
            if (s.is_arm and (word & 1) == 0) continue;
            const loc = s.resolve(text_arena, word);
            if (loc.symbol != null or loc.file_name != null) {
                try writeFrameLine(text_arena, out, frame_idx, "STK", word, s);
                frame_idx += 1;
            }
        }
    }

    try out.print("  Stack slice: base=0x{x:0>8} len={d} bytes\n", .{ dump.stack_base_addr, dump.stack_len });
}

fn writeFrameLine(
    text_arena: std.mem.Allocator,
    out: *std.Io.Writer,
    idx: usize,
    tag: []const u8,
    addr: u32,
    sym: ?*Symbolizer,
) !void {
    try out.print("    #{d} [{s}] 0x{x:0>8}", .{ idx, tag, addr });
    if (sym) |s| {
        const loc = s.resolve(text_arena, addr);
        if (loc.symbol) |name| {
            try out.print(" {s}+0x{x}", .{ name, loc.offset });
        }
        if (loc.file_name) |fname| {
            try out.print(" at {s}:{d}:{d}", .{ fname, loc.line, loc.column });
        }
    }
    try out.writeByte('\n');
}

pub fn renderJsonReport(
    text_arena: std.mem.Allocator,
    dump: *const CrashDump,
    sym: ?*Symbolizer,
    out: *std.Io.Writer,
) !void {
    var cfsr_buf: [192]u8 = undefined;
    var hfsr_buf: [64]u8 = undefined;
    const pc_loc = if (sym) |s| s.resolve(text_arena, dump.pc) else ResolvedLocation{};
    const lr_loc = if (sym) |s| s.resolve(text_arena, dump.lr) else ResolvedLocation{};

    try out.print(
        "{{\"version\":{d},\"crc32\":\"0x{x:0>8}\",\"fault_kind\":\"{s}\",\"exc_number\":{d}," ++
            "\"boot_count\":{d},\"uptime_us\":{d},\"task_id\":{d},\"task_name\":\"{s}\"," ++
            "\"pc\":\"0x{x:0>8}\",\"lr\":\"0x{x:0>8}\",\"sp\":\"0x{x:0>8}\"," ++
            "\"cfsr\":\"0x{x:0>8}\",\"cfsr_flags\":\"{s}\",\"hfsr\":\"0x{x:0>8}\",\"hfsr_flags\":\"{s}\"," ++
            "\"mmfar\":\"0x{x:0>8}\",\"bfar\":\"0x{x:0>8}\",\"stack_len\":{d},\"pc_symbol\":",
        .{
            format_version,
            dump.crc32,
            dump.fault_kind.name(),
            dump.exc_number,
            dump.boot_count,
            dump.uptime_us,
            dump.active_task_id,
            dump.taskName(),
            dump.pc,
            dump.lr,
            dump.sp,
            dump.cfsr,
            formatCfsrFlags(dump.cfsr, &cfsr_buf),
            dump.hfsr,
            formatHfsrFlags(dump.hfsr, &hfsr_buf),
            dump.mmfar,
            dump.bfar,
            dump.stack_len,
        },
    );
    if (pc_loc.symbol) |n| {
        try out.print("\"{s}+0x{x}\"", .{ n, pc_loc.offset });
    } else {
        try out.writeAll("null");
    }
    try out.writeAll(",\"lr_symbol\":");
    if (lr_loc.symbol) |n| {
        try out.print("\"{s}+0x{x}\"", .{ n, lr_loc.offset });
    } else {
        try out.writeAll("null");
    }
    try out.writeAll("}\n");
}

pub fn run(
    alloc: std.mem.Allocator,
    io: std.Io,
    args: []const []const u8,
    out: *std.Io.Writer,
    err_out: *std.Io.Writer,
) !u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();

    var dump_path: ?[]const u8 = null;
    var elf_path: ?[]const u8 = null;
    var json_mode = false;
    var selftest = false;

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--selftest")) {
            selftest = true;
        } else if (std.mem.eql(u8, arg, "--json")) {
            json_mode = true;
        } else if (std.mem.eql(u8, arg, "--elf")) {
            i += 1;
            if (i >= args.len) {
                try err_out.writeAll("crash-decode: --elf requires a path\n");
                return 2;
            }
            elf_path = args[i];
        } else if (std.mem.eql(u8, arg, "-h") or std.mem.eql(u8, arg, "--help")) {
            try out.writeAll("usage: ra8_gen crash-decode <dump.bin> [--elf <fw.elf>] [--json]\n       ra8_gen crash-decode --selftest\n");
            return 0;
        } else if (dump_path == null and !std.mem.startsWith(u8, arg, "-")) {
            dump_path = arg;
        } else {
            try err_out.print("crash-decode: unexpected argument '{s}'\n", .{arg});
            return 2;
        }
    }

    if (selftest) {
        const passed = try runSelftest(a);
        try out.print("crash-decode selftest: {d} checks passed.\n", .{passed});
        return 0;
    }

    const dpath = dump_path orelse {
        try err_out.writeAll("usage: ra8_gen crash-decode <dump.bin> [--elf <fw.elf>] [--json]\n");
        return 2;
    };

    const dump_bytes = fs_util.readFileAlloc(a, io, dpath, 1024 * 1024) catch |err| {
        try err_out.print("crash-decode: cannot read '{s}': {s}\n", .{ dpath, @errorName(err) });
        return 1;
    };
    const dump = decodeBinary(dump_bytes) catch |err| {
        try err_out.print("crash-decode: invalid dump '{s}': {s}\n", .{ dpath, @errorName(err) });
        return 1;
    };

    var symbolizer: ?Symbolizer = null;
    defer if (symbolizer) |*s| s.deinit();
    if (elf_path) |ep| {
        const elf_bytes = fs_util.readFileAlloc(a, io, ep, 64 * 1024 * 1024) catch |err| {
            try err_out.print("crash-decode: cannot read ELF '{s}': {s}\n", .{ ep, @errorName(err) });
            return 1;
        };
        symbolizer = Symbolizer.load(a, elf_bytes) catch |err| {
            try err_out.print("crash-decode: invalid ELF '{s}': {s}\n", .{ ep, @errorName(err) });
            return 1;
        };
    }

    const sym_ptr: ?*Symbolizer = if (symbolizer) |*s| s else null;
    if (json_mode) {
        try renderJsonReport(a, &dump, sym_ptr, out);
    } else {
        try renderTextReport(a, &dump, sym_ptr, out);
    }
    return 0;
}

pub fn runSelftest(alloc: std.mem.Allocator) !usize {
    const dump_blob = buildSampleCrashBlob();
    const decoded = try decodeBinary(&dump_blob);
    if (decoded.active_task_id != 9 or decoded.pc != 0x0200_1014) return error.SelftestFailed;

    const elf_bytes = try buildSyntheticArmElf32(alloc);
    defer alloc.free(elf_bytes);
    var sym = try Symbolizer.load(alloc, elf_bytes);
    defer sym.deinit();

    const pc_loc = sym.resolve(alloc, decoded.pc);
    const pc_sym = pc_loc.symbol orelse return error.SelftestFailed;
    if (!std.mem.eql(u8, pc_sym, "fault_trigger")) return error.SelftestFailed;
    const lr_loc = sym.resolve(alloc, decoded.lr);
    const lr_sym = lr_loc.symbol orelse return error.SelftestFailed;
    if (!std.mem.eql(u8, lr_sym, "net_rx_loop")) return error.SelftestFailed;

    var bad64: [64]u8 = @splat(0);
    @memcpy(bad64[0..4], "\x7fELF");
    bad64[4] = 2;
    bad64[5] = 1;
    std.mem.writeInt(u64, bad64[40..48], std.math.maxInt(u64) - 8, .little);
    std.mem.writeInt(u16, bad64[58..60], 64, .little);
    std.mem.writeInt(u16, bad64[60..62], 2, .little);
    if (Symbolizer.load(alloc, &bad64)) |ok_s| {
        var tmp_s = ok_s;
        tmp_s.deinit();
        return error.SelftestFailed;
    } else |err| {
        if (err != error.TruncatedElf) return error.SelftestFailed;
    }
    var hi_syms = [_]ElfSymbol{.{ .addr = std.math.maxInt(u64) - 16, .size = 64, .name = "high_sym" }};
    const hi_sym = Symbolizer{ .alloc = alloc, .elf_bytes = &.{}, .symbols = &hi_syms };
    const found_hi = hi_sym.lookupSymtab(std.math.maxInt(u64) - 4) orelse return error.SelftestFailed;
    if (!std.mem.eql(u8, found_hi.name, "high_sym")) return error.SelftestFailed;
    return 4;
}

fn buildSampleCrashBlob() [header_bytes + 8 + crc_bytes]u8 {
    var raw: [header_bytes + 8 + crc_bytes]u8 = @splat(0);
    @memcpy(raw[0..4], &magic);
    std.mem.writeInt(u16, raw[4..6], format_version, .little);
    std.mem.writeInt(u16, raw[6..8], header_bytes, .little);
    std.mem.writeInt(u32, raw[8..12], raw.len, .little);
    std.mem.writeInt(u32, raw[12..16], 3, .little);
    std.mem.writeInt(u64, raw[16..24], 55_000, .little);
    std.mem.writeInt(u16, raw[24..26], 9, .little);
    raw[26] = @backingInt(FaultKind.bus_fault);
    const tname = "net_rx";
    raw[27] = tname.len;
    std.mem.writeInt(u32, raw[28..32], 5, .little);
    @memcpy(raw[32 .. 32 + tname.len], tname);
    std.mem.writeInt(u32, raw[100..104], 0x2200_4000, .little); // SP
    std.mem.writeInt(u32, raw[104..108], 0x0200_1125, .little); // LR (Thumb odd)
    std.mem.writeInt(u32, raw[108..112], 0x0200_1014, .little); // PC
    std.mem.writeInt(u32, raw[136..140], (1 << 9) | (1 << 15), .little); // CFSR
    std.mem.writeInt(u32, raw[140..144], 1 << 30, .little); // HFSR
    std.mem.writeInt(u32, raw[152..156], 0x6000_0008, .little); // BFAR
    std.mem.writeInt(u32, raw[168..172], 0x2200_4000, .little); // stack_base
    std.mem.writeInt(u16, raw[172..174], 8, .little); // stack_len
    std.mem.writeInt(u32, raw[header_bytes..][0..4], 0x0200_1209, .little); // main+8 Thumb return addr
    std.mem.writeInt(u32, raw[header_bytes + 4 ..][0..4], 0x2200_4020, .little); // non-code stack word
    const crc = std.hash.Crc32.hash(raw[0 .. header_bytes + 8]);
    std.mem.writeInt(u32, raw[header_bytes + 8 ..][0..4], crc, .little);
    return raw;
}

fn buildSyntheticArmElf32(alloc: std.mem.Allocator) ![]u8 {
    // Sections: 0=NULL, 1=.shstrtab, 2=.strtab, 3=.symtab
    const shstrtab = "\x00.shstrtab\x00.strtab\x00.symtab\x00";
    const strtab = "\x00fault_trigger\x00net_rx_loop\x00main\x00";
    const num_syms: usize = 4; // NULL + 3 funcs
    const symtab_size: usize = num_syms * 16;

    const ehdr_size: usize = 52;
    const shstr_off: usize = ehdr_size;
    const strtab_off: usize = shstr_off + shstrtab.len;
    const symtab_off: usize = (strtab_off + strtab.len + 3) & ~@as(usize, 3);
    const shdr_off: usize = symtab_off + symtab_size;
    const total_size: usize = shdr_off + 4 * 40;

    const buf = try alloc.alloc(u8, total_size);
    @memset(buf, 0);

    // ELF32 little-endian ARM header
    @memcpy(buf[0..4], "\x7FELF");
    buf[4] = 1; // ELFCLASS32
    buf[5] = 1; // ELFDATA2LSB
    buf[6] = 1; // EV_CURRENT
    std.mem.writeInt(u16, buf[16..18], 2, .little); // ET_EXEC
    std.mem.writeInt(u16, buf[18..20], @backingInt(std.elf.EM.ARM), .little);
    std.mem.writeInt(u32, buf[20..24], 1, .little);
    std.mem.writeInt(u32, buf[32..36], @intCast(shdr_off), .little);
    std.mem.writeInt(u16, buf[40..42], ehdr_size, .little);
    std.mem.writeInt(u16, buf[46..48], 40, .little);
    std.mem.writeInt(u16, buf[48..50], 4, .little);
    std.mem.writeInt(u16, buf[50..52], 1, .little); // shstrndx = 1

    @memcpy(buf[shstr_off .. shstr_off + shstrtab.len], shstrtab);
    @memcpy(buf[strtab_off .. strtab_off + strtab.len], strtab);

    // Sym 1: fault_trigger @ 0x02001001 (Thumb), size 0x40
    writeSym32(buf[symtab_off + 16 ..][0..16], 1, 0x0200_1001, 0x40, std.elf.STT_FUNC);
    // Sym 2: net_rx_loop @ 0x02001101 (Thumb), size 0x80
    writeSym32(buf[symtab_off + 32 ..][0..16], 15, 0x0200_1101, 0x80, std.elf.STT_FUNC);
    // Sym 3: main @ 0x02001201 (Thumb), size 0x60
    writeSym32(buf[symtab_off + 48 ..][0..16], 27, 0x0200_1201, 0x60, std.elf.STT_FUNC);

    // Section 1: .shstrtab
    writeShdr32(buf[shdr_off + 40 ..][0..40], 1, std.elf.SHT_STRTAB, shstr_off, shstrtab.len, 0, 0);
    // Section 2: .strtab
    writeShdr32(buf[shdr_off + 80 ..][0..40], 11, std.elf.SHT_STRTAB, strtab_off, strtab.len, 0, 0);
    // Section 3: .symtab (sh_link = 2)
    writeShdr32(buf[shdr_off + 120 ..][0..40], 19, std.elf.SHT_SYMTAB, symtab_off, symtab_size, 2, 16);

    return buf;
}

fn writeSym32(dst: *[16]u8, name_off: u32, value: u32, size: u32, sym_type: u8) void {
    std.mem.writeInt(u32, dst[0..4], name_off, .little);
    std.mem.writeInt(u32, dst[4..8], value, .little);
    std.mem.writeInt(u32, dst[8..12], size, .little);
    dst[12] = (1 << 4) | sym_type; // STB_GLOBAL | type
    std.mem.writeInt(u16, dst[14..16], 1, .little);
}

fn writeShdr32(dst: *[40]u8, name_off: u32, sh_type: u32, offset: usize, size: usize, link: u32, entsize: u32) void {
    std.mem.writeInt(u32, dst[0..4], name_off, .little);
    std.mem.writeInt(u32, dst[4..8], sh_type, .little);
    std.mem.writeInt(u32, dst[16..20], @intCast(offset), .little);
    std.mem.writeInt(u32, dst[20..24], @intCast(size), .little);
    std.mem.writeInt(u32, dst[24..28], link, .little);
    std.mem.writeInt(u32, dst[36..40], entsize, .little);
}

test "decodeBinary validates CRC and rejects corrupted crashdump" {
    var blob = buildSampleCrashBlob();
    const dump = try decodeBinary(&blob);
    try std.testing.expectEqual(FaultKind.bus_fault, dump.fault_kind);
    try std.testing.expectEqual(@as(u16, 9), dump.active_task_id);
    try std.testing.expectEqualStrings("net_rx", dump.taskName());
    try std.testing.expectEqual(@as(u32, 0x0200_1014), dump.pc);
    try std.testing.expectEqual(@as(u32, 0x6000_0008), dump.bfar);

    blob[50] ^= 0x04;
    try std.testing.expectError(error.ChecksumMismatch, decodeBinary(&blob));
}

test "ELF32 ARM symbolizer resolves PC, LR, and stack return candidates" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const blob = buildSampleCrashBlob();
    const dump = try decodeBinary(&blob);
    const elf_bytes = try buildSyntheticArmElf32(a);
    var sym = try Symbolizer.load(a, elf_bytes);
    defer sym.deinit();

    var text_out: std.Io.Writer.Allocating = .init(a);
    try renderTextReport(a, &dump, &sym, &text_out.writer);
    const report = text_out.written();
    try std.testing.expect(std.mem.indexOf(u8, report, "fault_trigger+0x14") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "net_rx_loop+0x24") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "main+0x8") != null);
    try std.testing.expect(std.mem.indexOf(u8, report, "PRECISERR|BFARVALID") != null);

    var json_out: std.Io.Writer.Allocating = .init(a);
    try renderJsonReport(a, &dump, &sym, &json_out.writer);
    try std.testing.expect(std.mem.indexOf(u8, json_out.written(), "\"pc_symbol\":\"fault_trigger+0x14\"") != null);
}

test "runSelftest succeeds" {
    try std.testing.expectEqual(@as(usize, 4), try runSelftest(std.testing.allocator));
}

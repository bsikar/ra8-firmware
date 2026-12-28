//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Self-contained Zig ELF32 host utility replacing GNU `arm-none-eabi-objcopy`
//! and `arm-none-eabi-size` when `-Dtoolchain=zigcc` is selected (RA8FW-1510).
//!
//! Subcommands:
//!   elf_tool bin [--remove-section=<pat>] <in.elf> <out.bin>
//!   elf_tool ihex [--remove-section=<pat>] <in.elf> <out.hex>
//!   elf_tool size <in.elf>...
//!   elf_tool pack --section=<name> <in.bin> <out.o>
//!   elf_tool strip [--remove-section=<name>]... <in.o> <out.o>
//!   elf_tool strip-empty-opt <in.elf> <out.elf>

const std = @import("std");
const elf = std.elf;

const max_input_bytes = 256 * 1024 * 1024;

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const allocator = init.arena.allocator();
    const args = try init.minimal.args.toSlice(allocator);

    var stdout_buf: [4096]u8 = undefined;
    var stderr_buf: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(io, &stdout_buf);
    var stderr = std.Io.File.stderr().writer(io, &stderr_buf);
    defer stdout.interface.flush() catch {};
    defer stderr.interface.flush() catch {};

    return run(allocator, io, std.Io.Dir.cwd(), args, &stdout.interface, &stderr.interface);
}

pub fn run(
    allocator: std.mem.Allocator,
    io: std.Io,
    cwd: std.Io.Dir,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) u8 {
    if (args.len < 2) {
        stderr.writeAll("usage: elf_tool <bin|ihex|size|pack|strip> ...\n") catch {};
        return 2;
    }
    const sub = args[1];
    if (std.mem.eql(u8, sub, "bin")) {
        return runConvert(allocator, io, cwd, args[2..], .bin, stderr);
    } else if (std.mem.eql(u8, sub, "ihex")) {
        return runConvert(allocator, io, cwd, args[2..], .ihex, stderr);
    } else if (std.mem.eql(u8, sub, "size")) {
        return runSize(allocator, io, cwd, args[2..], stdout, stderr);
    } else if (std.mem.eql(u8, sub, "pack")) {
        return runPack(allocator, io, cwd, args[2..], stderr);
    } else if (std.mem.eql(u8, sub, "strip")) {
        return runStrip(allocator, io, cwd, args[2..], stderr);
    } else if (std.mem.eql(u8, sub, "strip-empty-opt")) {
        return runStripEmptyOpt(allocator, io, cwd, args[2..], stderr);
    }
    stderr.print("elf_tool: unknown subcommand '{s}'\n", .{sub}) catch {};
    return 2;
}

const ConvertKind = enum { bin, ihex };

fn runConvert(
    allocator: std.mem.Allocator,
    io: std.Io,
    cwd: std.Io.Dir,
    args: []const []const u8,
    kind: ConvertKind,
    stderr: *std.Io.Writer,
) u8 {
    var removes: std.ArrayList([]const u8) = .empty;
    var positional: [2][]const u8 = undefined;
    var pos_count: usize = 0;

    for (args) |arg| {
        if (std.mem.startsWith(u8, arg, "--remove-section=")) {
            removes.append(allocator, arg["--remove-section=".len..]) catch return 1;
        } else if (pos_count < 2) {
            positional[pos_count] = arg;
            pos_count += 1;
        } else {
            stderr.writeAll("elf_tool: unexpected argument\n") catch {};
            return 2;
        }
    }
    if (pos_count != 2) {
        stderr.writeAll("usage: elf_tool <bin|ihex> [--remove-section=<pat>] <in.elf> <out>\n") catch {};
        return 2;
    }

    const elf_bytes = cwd.readFileAlloc(io, positional[0], allocator, .limited(max_input_bytes)) catch |err| {
        stderr.print("elf_tool: cannot read '{s}': {s}\n", .{ positional[0], @errorName(err) }) catch {};
        return 1;
    };

    const output = switch (kind) {
        .bin => elfToBin(allocator, elf_bytes, removes.items),
        .ihex => elfToIhex(allocator, elf_bytes, removes.items),
    } catch |err| {
        stderr.print("elf_tool: {s}: {s}\n", .{ positional[0], @errorName(err) }) catch {};
        return 1;
    };

    cwd.writeFile(io, .{ .sub_path = positional[1], .data = output }) catch |err| {
        stderr.print("elf_tool: cannot write '{s}': {s}\n", .{ positional[1], @errorName(err) }) catch {};
        return 1;
    };
    return 0;
}

fn runSize(
    allocator: std.mem.Allocator,
    io: std.Io,
    cwd: std.Io.Dir,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) u8 {
    if (args.len == 0) {
        stderr.writeAll("usage: elf_tool size <in.elf>...\n") catch {};
        return 2;
    }
    stdout.writeAll("   text\t   data\t    bss\t    dec\t    hex\tfilename\n") catch return 1;
    for (args) |path| {
        const elf_bytes = cwd.readFileAlloc(io, path, allocator, .limited(max_input_bytes)) catch |err| {
            stderr.print("elf_tool: cannot read '{s}': {s}\n", .{ path, @errorName(err) }) catch {};
            return 1;
        };
        const counts = computeSize(elf_bytes) catch |err| {
            stderr.print("elf_tool: {s}: {s}\n", .{ path, @errorName(err) }) catch {};
            return 1;
        };
        const total = counts.text + counts.data + counts.bss;
        stdout.print(
            "{d: >7}\t{d: >7}\t{d: >7}\t{d: >7}\t{x: >7}\t{s}\n",
            .{ counts.text, counts.data, counts.bss, total, total, path },
        ) catch return 1;
    }
    return 0;
}

fn runPack(
    allocator: std.mem.Allocator,
    io: std.Io,
    cwd: std.Io.Dir,
    args: []const []const u8,
    stderr: *std.Io.Writer,
) u8 {
    var section_name: ?[]const u8 = null;
    var positional: [2][]const u8 = undefined;
    var pos_count: usize = 0;

    for (args) |arg| {
        if (std.mem.startsWith(u8, arg, "--section=")) {
            section_name = arg["--section=".len..];
        } else if (pos_count < 2) {
            positional[pos_count] = arg;
            pos_count += 1;
        } else {
            stderr.writeAll("elf_tool: unexpected argument\n") catch {};
            return 2;
        }
    }
    if (pos_count != 2 or section_name == null or section_name.?.len == 0) {
        stderr.writeAll("usage: elf_tool pack --section=<name> <in.bin> <out.o>\n") catch {};
        return 2;
    }

    const bin_bytes = cwd.readFileAlloc(io, positional[0], allocator, .limited(max_input_bytes)) catch |err| {
        stderr.print("elf_tool: cannot read '{s}': {s}\n", .{ positional[0], @errorName(err) }) catch {};
        return 1;
    };
    const obj_bytes = packBinaryAsElf32Object(allocator, section_name.?, bin_bytes) catch |err| {
        stderr.print("elf_tool: pack failed: {s}\n", .{@errorName(err)}) catch {};
        return 1;
    };
    cwd.writeFile(io, .{ .sub_path = positional[1], .data = obj_bytes }) catch |err| {
        stderr.print("elf_tool: cannot write '{s}': {s}\n", .{ positional[1], @errorName(err) }) catch {};
        return 1;
    };
    return 0;
}

fn runStrip(
    allocator: std.mem.Allocator,
    io: std.Io,
    cwd: std.Io.Dir,
    args: []const []const u8,
    stderr: *std.Io.Writer,
) u8 {
    var removes: std.ArrayList([]const u8) = .empty;
    var positional: [2][]const u8 = undefined;
    var pos_count: usize = 0;

    for (args) |arg| {
        if (std.mem.startsWith(u8, arg, "--remove-section=")) {
            removes.append(allocator, arg["--remove-section=".len..]) catch return 1;
        } else if (pos_count < 2) {
            positional[pos_count] = arg;
            pos_count += 1;
        } else {
            stderr.writeAll("elf_tool: unexpected argument\n") catch {};
            return 2;
        }
    }
    if (pos_count != 2) {
        stderr.writeAll("usage: elf_tool strip [--remove-section=<pat>]... <in.o> <out.o>\n") catch {};
        return 2;
    }

    const obj_bytes = cwd.readFileAlloc(io, positional[0], allocator, .limited(max_input_bytes)) catch |err| {
        stderr.print("elf_tool: cannot read '{s}': {s}\n", .{ positional[0], @errorName(err) }) catch {};
        return 1;
    };
    const stripped = stripElf32ObjectSections(allocator, obj_bytes, removes.items) catch |err| {
        stderr.print("elf_tool: {s}: {s}\n", .{ positional[0], @errorName(err) }) catch {};
        return 1;
    };
    cwd.writeFile(io, .{ .sub_path = positional[1], .data = stripped }) catch |err| {
        stderr.print("elf_tool: cannot write '{s}': {s}\n", .{ positional[1], @errorName(err) }) catch {};
        return 1;
    };
    return 0;
}

fn runStripEmptyOpt(
    allocator: std.mem.Allocator,
    io: std.Io,
    cwd: std.Io.Dir,
    args: []const []const u8,
    stderr: *std.Io.Writer,
) u8 {
    if (args.len != 2) {
        stderr.writeAll("usage: elf_tool strip-empty-opt <in.elf> <out.elf>\n") catch {};
        return 2;
    }
    const elf_bytes = cwd.readFileAlloc(io, args[0], allocator, .limited(max_input_bytes)) catch |err| {
        stderr.print("elf_tool: cannot read '{s}': {s}\n", .{ args[0], @errorName(err) }) catch {};
        return 1;
    };
    const cleaned = stripEmptyOptionSettingLoads(allocator, elf_bytes) catch |err| {
        stderr.print("elf_tool: {s}: {s}\n", .{ args[0], @errorName(err) }) catch {};
        return 1;
    };
    cwd.writeFile(io, .{ .sub_path = args[1], .data = cleaned }) catch |err| {
        stderr.print("elf_tool: cannot write '{s}': {s}\n", .{ args[1], @errorName(err) }) catch {};
        return 1;
    };
    return 0;
}

pub const SizeCounts = struct {
    text: u64 = 0,
    data: u64 = 0,
    bss: u64 = 0,
};

const ElfInfo = struct {
    ehdr: elf.Elf32_Ehdr,
    phdrs: []const elf.Elf32.Phdr,
    shdrs: []const elf.Elf32_Shdr,
    shstrtab: []const u8,
};

fn readStruct(comptime T: type, bytes: []const u8, offset: usize) error{InvalidElf}!T {
    if (offset + @sizeOf(T) > bytes.len) return error.InvalidElf;
    return std.mem.bytesToValue(T, bytes[offset..][0..@sizeOf(T)]);
}

fn parseElf32(allocator: std.mem.Allocator, bytes: []const u8) !ElfInfo {
    if (bytes.len < @sizeOf(elf.Elf32_Ehdr)) return error.InvalidElf;
    if (!std.mem.eql(u8, bytes[0..4], elf.MAGIC)) return error.InvalidElf;
    if (bytes[elf.EI_CLASS] != elf.ELFCLASS32 or bytes[elf.EI_DATA] != elf.ELFDATA2LSB) {
        return error.InvalidElf;
    }
    const ehdr = try readStruct(elf.Elf32_Ehdr, bytes, 0);
    if (ehdr.e_shnum > 0 and ehdr.e_shentsize != @sizeOf(elf.Elf32_Shdr)) return error.InvalidElf;
    if (ehdr.e_phnum > 0 and ehdr.e_phentsize != @sizeOf(elf.Elf32.Phdr)) return error.InvalidElf;

    const phdrs = try allocator.alloc(elf.Elf32.Phdr, ehdr.e_phnum);
    for (0..ehdr.e_phnum) |i| {
        phdrs[i] = try readStruct(elf.Elf32.Phdr, bytes, ehdr.e_phoff + i * @sizeOf(elf.Elf32.Phdr));
    }

    const shdrs = try allocator.alloc(elf.Elf32_Shdr, ehdr.e_shnum);
    for (0..ehdr.e_shnum) |i| {
        shdrs[i] = try readStruct(elf.Elf32_Shdr, bytes, ehdr.e_shoff + i * @sizeOf(elf.Elf32_Shdr));
    }

    const shstrtab = if (ehdr.e_shstrndx < shdrs.len) blk: {
        const s = shdrs[ehdr.e_shstrndx];
        const end = @as(usize, s.sh_offset) + @as(usize, s.sh_size);
        if (end > bytes.len) return error.InvalidElf;
        break :blk bytes[s.sh_offset..end];
    } else &.{};

    return .{ .ehdr = ehdr, .phdrs = phdrs, .shdrs = shdrs, .shstrtab = shstrtab };
}

fn cStrAt(table: []const u8, offset: u32) []const u8 {
    if (offset >= table.len) return "";
    const rest = table[offset..];
    const nul = std.mem.indexOfScalar(u8, rest, 0) orelse rest.len;
    return rest[0..nul];
}

pub fn globMatch(pattern: []const u8, name: []const u8) bool {
    var pi: usize = 0;
    var ni: usize = 0;
    var star_pi: ?usize = null;
    var star_ni: usize = 0;

    while (ni < name.len) {
        if (pi < pattern.len and pattern[pi] == '*') {
            star_pi = pi;
            star_ni = ni;
            pi += 1;
        } else if (pi < pattern.len and pattern[pi] == name[ni]) {
            pi += 1;
            ni += 1;
        } else if (star_pi) |sp| {
            star_ni += 1;
            ni = star_ni;
            pi = sp + 1;
        } else {
            return false;
        }
    }
    while (pi < pattern.len and pattern[pi] == '*') pi += 1;
    return pi == pattern.len;
}

fn matchesAny(patterns: []const []const u8, name: []const u8) bool {
    for (patterns) |pat| {
        if (globMatch(pat, name)) return true;
    }
    return false;
}

const Span = struct {
    lma: u32,
    bytes: []const u8,

    fn lessThan(_: void, a: Span, b: Span) bool {
        return a.lma < b.lma;
    }
};

fn collectLoadableSpans(
    allocator: std.mem.Allocator,
    elf_bytes: []const u8,
    info: ElfInfo,
    removes: []const []const u8,
) ![]Span {
    var spans: std.ArrayList(Span) = .empty;
    for (info.shdrs) |sh| {
        if ((sh.sh_flags & elf.SHF_ALLOC) == 0) continue;
        if (sh.sh_type == elf.SHT_NOBITS or sh.sh_size == 0) continue;
        const name = cStrAt(info.shstrtab, sh.sh_name);
        if (matchesAny(removes, name)) continue;
        const end = @as(usize, sh.sh_offset) + @as(usize, sh.sh_size);
        if (end > elf_bytes.len) return error.InvalidElf;

        var lma = sh.sh_addr;
        for (info.phdrs) |ph| {
            if (ph.type != .LOAD or ph.filesz == 0) continue;
            if (sh.sh_offset >= ph.offset and
                @as(u64, sh.sh_offset) + sh.sh_size <= @as(u64, ph.offset) + ph.filesz and
                sh.sh_addr >= ph.vaddr and
                @as(u64, sh.sh_addr) + sh.sh_size <= @as(u64, ph.vaddr) + ph.memsz)
            {
                lma = ph.paddr + (sh.sh_offset - ph.offset);
                break;
            }
        }
        try spans.append(allocator, .{ .lma = lma, .bytes = elf_bytes[sh.sh_offset..end] });
    }
    std.mem.sort(Span, spans.items, {}, Span.lessThan);
    return spans.toOwnedSlice(allocator);
}

pub fn elfToBin(allocator: std.mem.Allocator, elf_bytes: []const u8, removes: []const []const u8) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    const info = try parseElf32(scratch, elf_bytes);
    const spans = try collectLoadableSpans(scratch, elf_bytes, info, removes);
    if (spans.len == 0) return allocator.alloc(u8, 0);

    var min_addr: u64 = spans[0].lma;
    var max_addr: u64 = @as(u64, spans[0].lma) + spans[0].bytes.len;
    for (spans[1..]) |sp| {
        min_addr = @min(min_addr, sp.lma);
        max_addr = @max(max_addr, @as(u64, sp.lma) + sp.bytes.len);
    }
    const total = max_addr - min_addr;
    if (total > max_input_bytes) return error.OutputTooLarge;

    const out = try allocator.alloc(u8, @intCast(total));
    @memset(out, 0);
    for (spans) |sp| {
        const off: usize = @intCast(@as(u64, sp.lma) - min_addr);
        @memcpy(out[off..][0..sp.bytes.len], sp.bytes);
    }
    return out;
}

fn appendHexRecord(
    allocator: std.mem.Allocator,
    out: *std.ArrayList(u8),
    rectype: u8,
    addr16: u16,
    data: []const u8,
) !void {
    const hex = "0123456789ABCDEF";
    var sum: u8 = @intCast(data.len);
    sum +%= @intCast((addr16 >> 8) & 0xff);
    sum +%= @intCast(addr16 & 0xff);
    sum +%= rectype;

    try out.append(allocator, ':');
    const hdr = [_]u8{
        hex[@intCast((data.len >> 4) & 0xf)],
        hex[@intCast(data.len & 0xf)],
        hex[(addr16 >> 12) & 0xf],
        hex[(addr16 >> 8) & 0xf],
        hex[(addr16 >> 4) & 0xf],
        hex[addr16 & 0xf],
        hex[(rectype >> 4) & 0xf],
        hex[rectype & 0xf],
    };
    try out.appendSlice(allocator, &hdr);
    for (data) |b| {
        sum +%= b;
        try out.appendSlice(allocator, &.{ hex[(b >> 4) & 0xf], hex[b & 0xf] });
    }
    const ck: u8 = 0 -% sum;
    try out.appendSlice(allocator, &.{ hex[(ck >> 4) & 0xf], hex[ck & 0xf], '\r', '\n' });
}

pub fn elfToIhex(allocator: std.mem.Allocator, elf_bytes: []const u8, removes: []const []const u8) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    const info = try parseElf32(scratch, elf_bytes);
    const spans = try collectLoadableSpans(scratch, elf_bytes, info, removes);

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    var cur_hi: ?u16 = null;

    for (spans) |sp| {
        var pos: usize = 0;
        while (pos < sp.bytes.len) {
            const addr: u32 = sp.lma + @as(u32, @intCast(pos));
            const hi: u16 = @intCast(addr >> 16);
            const lo: u16 = @intCast(addr & 0xffff);
            if (cur_hi == null or cur_hi.? != hi) {
                const ext = [_]u8{ @intCast((hi >> 8) & 0xff), @intCast(hi & 0xff) };
                try appendHexRecord(allocator, &out, 0x04, 0, &ext);
                cur_hi = hi;
            }
            const to_64k: usize = 0x10000 - @as(usize, lo);
            const chunk_len = @min(@min(@as(usize, 16), sp.bytes.len - pos), to_64k);
            try appendHexRecord(allocator, &out, 0x00, lo, sp.bytes[pos..][0..chunk_len]);
            pos += chunk_len;
        }
    }

    if (info.ehdr.e_entry != 0) {
        var start_bytes: [4]u8 = undefined;
        std.mem.writeInt(u32, &start_bytes, info.ehdr.e_entry, .big);
        try appendHexRecord(allocator, &out, 0x05, 0, &start_bytes);
    }
    try appendHexRecord(allocator, &out, 0x01, 0, &.{});
    return out.toOwnedSlice(allocator);
}

pub fn computeSize(elf_bytes: []const u8) !SizeCounts {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const info = try parseElf32(arena.allocator(), elf_bytes);
    var counts: SizeCounts = .{};
    for (info.shdrs) |sh| {
        if ((sh.sh_flags & elf.SHF_ALLOC) == 0) continue;
        if (sh.sh_type == elf.SHT_NOBITS) {
            counts.bss += sh.sh_size;
        } else if ((sh.sh_flags & elf.SHF_WRITE) != 0 and (sh.sh_flags & elf.SHF_EXECINSTR) == 0) {
            counts.data += sh.sh_size;
        } else {
            counts.text += sh.sh_size;
        }
    }
    return counts;
}

/// Pack a raw binary blob into an ARM little-endian ELF32 relocatable object
/// whose sole allocated PROGBITS section is `section_name` (readonly).
pub fn packBinaryAsElf32Object(
    allocator: std.mem.Allocator,
    section_name: []const u8,
    bin_bytes: []const u8,
) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    // Sections: [0] NULL, [1] <section_name>, [2] .shstrtab
    const shstr_0: u32 = 1;
    const shstr_sec: u32 = shstr_0;
    const shstr_shstr: u32 = shstr_sec + @as(u32, @intCast(section_name.len)) + 1;

    var shstrtab: std.ArrayList(u8) = .empty;
    try shstrtab.append(scratch, 0);
    try shstrtab.appendSlice(scratch, section_name);
    try shstrtab.append(scratch, 0);
    try shstrtab.appendSlice(scratch, ".shstrtab");
    try shstrtab.append(scratch, 0);

    const data_off: u32 = @sizeOf(elf.Elf32_Ehdr);
    const shstr_off: u32 = data_off + @as(u32, @intCast(bin_bytes.len));
    const aligned_shoff: u32 = std.mem.alignForward(u32, shstr_off + @as(u32, @intCast(shstrtab.items.len)), 4);

    var ehdr: elf.Elf32_Ehdr = .{
        .e_ident = @splat(0),
        .e_type = .NONE,
        .e_machine = .NONE,
        .e_version = 0,
        .e_entry = 0,
        .e_phoff = 0,
        .e_shoff = 0,
        .e_flags = 0,
        .e_ehsize = 0,
        .e_phentsize = 0,
        .e_phnum = 0,
        .e_shentsize = 0,
        .e_shnum = 0,
        .e_shstrndx = 0,
    };
    @memcpy(ehdr.e_ident[0..4], elf.MAGIC);
    ehdr.e_ident[elf.EI_CLASS] = elf.ELFCLASS32;
    ehdr.e_ident[elf.EI_DATA] = elf.ELFDATA2LSB;
    ehdr.e_ident[elf.EI_VERSION] = 1;
    ehdr.e_ident[elf.EI_OSABI] = 0;
    ehdr.e_type = .REL;
    ehdr.e_machine = .ARM;
    ehdr.e_version = 1;
    ehdr.e_shoff = aligned_shoff;
    ehdr.e_flags = 0x05000000;
    ehdr.e_ehsize = @sizeOf(elf.Elf32_Ehdr);
    ehdr.e_shentsize = @sizeOf(elf.Elf32_Shdr);
    ehdr.e_shnum = 3;
    ehdr.e_shstrndx = 2;

    const empty_shdr: elf.Elf32_Shdr = elf.Elf32_Shdr{
        .sh_name = 0,
        .sh_type = elf.SHT_NULL,
        .sh_flags = 0,
        .sh_addr = 0,
        .sh_offset = 0,
        .sh_size = 0,
        .sh_link = 0,
        .sh_info = 0,
        .sh_addralign = 0,
        .sh_entsize = 0,
    };
    var shdrs: [3]elf.Elf32_Shdr = @splat(empty_shdr);
    shdrs[1].sh_name = shstr_sec;
    shdrs[1].sh_type = elf.SHT_PROGBITS;
    shdrs[1].sh_flags = elf.SHF_ALLOC;
    shdrs[1].sh_offset = data_off;
    shdrs[1].sh_size = @intCast(bin_bytes.len);
    shdrs[1].sh_addralign = 4;

    shdrs[2].sh_name = shstr_shstr;
    shdrs[2].sh_type = elf.SHT_STRTAB;
    shdrs[2].sh_offset = shstr_off;
    shdrs[2].sh_size = @intCast(shstrtab.items.len);
    shdrs[2].sh_addralign = 1;

    const total = aligned_shoff + 3 * @sizeOf(elf.Elf32_Shdr);
    const out = try allocator.alloc(u8, total);
    @memset(out, 0);
    @memcpy(out[0..@sizeOf(elf.Elf32_Ehdr)], std.mem.asBytes(&ehdr));
    @memcpy(out[data_off..][0..bin_bytes.len], bin_bytes);
    @memcpy(out[shstr_off..][0..shstrtab.items.len], shstrtab.items);
    @memcpy(out[aligned_shoff..][0 .. 3 * @sizeOf(elf.Elf32_Shdr)], std.mem.sliceAsBytes(&shdrs));
    return out;
}

/// Remove named sections from an `ET_REL` object by turning matched headers
/// into `SHT_NULL` entries (leaving section indices and relocations intact).
pub fn stripElf32ObjectSections(
    allocator: std.mem.Allocator,
    obj_bytes: []const u8,
    removes: []const []const u8,
) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const info = try parseElf32(arena.allocator(), obj_bytes);
    if (info.ehdr.e_type != .REL) return error.InvalidElf;
    const out = try allocator.dupe(u8, obj_bytes);
    for (info.shdrs, 0..) |sh, idx| {
        if (idx == 0) continue;
        const name = cStrAt(info.shstrtab, sh.sh_name);
        if (!matchesAny(removes, name)) continue;
        const cleared: elf.Elf32_Shdr = elf.Elf32_Shdr{
            .sh_name = 0,
            .sh_type = elf.SHT_NULL,
            .sh_flags = 0,
            .sh_addr = 0,
            .sh_offset = 0,
            .sh_size = 0,
            .sh_link = 0,
            .sh_info = 0,
            .sh_addralign = 0,
            .sh_entsize = 0,
        };
        const off = info.ehdr.e_shoff + idx * @sizeOf(elf.Elf32_Shdr);
        @memcpy(out[off..][0..@sizeOf(elf.Elf32_Shdr)], std.mem.asBytes(&cleared));
    }
    return out;
}

/// Remove zero-sized `.option_setting*` sections and any `PT_LOAD` segment that
/// holds no non-empty allocated section (working around LLD emitting spanning
/// zero-filled `PT_LOAD` segments across sparse empty `.option_setting_*`
/// output sections, RA8FW-1513).
pub fn stripEmptyOptionSettingLoads(allocator: std.mem.Allocator, elf_bytes: []const u8) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    const info = try parseElf32(scratch, elf_bytes);
    const out = try allocator.dupe(u8, elf_bytes);
    errdefer allocator.free(out);

    for (info.shdrs, 0..) |sh, idx| {
        if (idx == 0) continue;
        const name = cStrAt(info.shstrtab, sh.sh_name);
        if (sh.sh_size == 0 and std.mem.startsWith(u8, name, ".option_setting")) {
            const cleared: elf.Elf32_Shdr = elf.Elf32_Shdr{
                .sh_name = 0,
                .sh_type = elf.SHT_NULL,
                .sh_flags = 0,
                .sh_addr = 0,
                .sh_offset = 0,
                .sh_size = 0,
                .sh_link = 0,
                .sh_info = 0,
                .sh_addralign = 0,
                .sh_entsize = 0,
            };
            const off = info.ehdr.e_shoff + idx * @sizeOf(elf.Elf32_Shdr);
            @memcpy(out[off..][0..@sizeOf(elf.Elf32_Shdr)], std.mem.asBytes(&cleared));
        }
    }

    if (info.phdrs.len == 0) return out;

    var kept_phdrs: std.ArrayList(elf.Elf32.Phdr) = .empty;
    for (info.phdrs) |ph| {
        if (ph.type != .LOAD) {
            try kept_phdrs.append(scratch, ph);
            continue;
        }
        var has_non_empty_alloc = false;
        const ph_end = @as(u64, ph.vaddr) + ph.memsz;
        for (info.shdrs) |sh| {
            if ((sh.sh_flags & elf.SHF_ALLOC) == 0 or sh.sh_size == 0) continue;
            const sh_end = @as(u64, sh.sh_addr) + sh.sh_size;
            if (sh.sh_addr >= ph.vaddr and sh_end <= ph_end) {
                has_non_empty_alloc = true;
                break;
            }
        }
        if (has_non_empty_alloc) {
            try kept_phdrs.append(scratch, ph);
        }
    }

    if (kept_phdrs.items.len != info.phdrs.len) {
        var new_ehdr = info.ehdr;
        new_ehdr.e_phnum = @intCast(kept_phdrs.items.len);
        @memcpy(out[0..@sizeOf(elf.Elf32_Ehdr)], std.mem.asBytes(&new_ehdr));
        const ph_bytes = @as(usize, info.phdrs.len) * @sizeOf(elf.Elf32.Phdr);
        @memset(out[info.ehdr.e_phoff..][0..ph_bytes], 0);
        const kept_bytes = kept_phdrs.items.len * @sizeOf(elf.Elf32.Phdr);
        @memcpy(out[info.ehdr.e_phoff..][0..kept_bytes], std.mem.sliceAsBytes(kept_phdrs.items));
    }
    return out;
}

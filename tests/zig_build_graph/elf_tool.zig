//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `elf_tool.zig` (RA8FW-1510).

const std = @import("std");
const elf = std.elf;

const zero_ehdr: elf.Elf32_Ehdr = .{
    .e_ident = @splat(0),
    .e_type = @fromBackingInt(@intCast(0)),
    .e_machine = @fromBackingInt(@intCast(0)),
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

const zero_shdr: elf.Elf32_Shdr = .{
    .sh_name = 0,
    .sh_type = 0,
    .sh_flags = 0,
    .sh_addr = 0,
    .sh_offset = 0,
    .sh_size = 0,
    .sh_link = 0,
    .sh_info = 0,
    .sh_addralign = 0,
    .sh_entsize = 0,
};
const elf_tool = @import("build_graph").elf_tool;

test "globMatch matches wildcards and exact section names" {
    try std.testing.expect(elf_tool.globMatch(".option_setting*", ".option_setting_ofs0"));
    try std.testing.expect(elf_tool.globMatch(".option_setting*", ".option_setting"));
    try std.testing.expect(!elf_tool.globMatch(".option_setting*", ".text"));
    try std.testing.expect(elf_tool.globMatch("*.exidx", ".ARM.exidx"));
    try std.testing.expect(elf_tool.globMatch(".ARM.exidx", ".ARM.exidx"));
    try std.testing.expect(!elf_tool.globMatch(".ARM.exidx", ".rel.ARM.exidx"));
}

test "packBinaryAsElf32Object creates valid ARM ET_REL and strip removes sections" {
    const payload = "RA8_TEST_BLOB";
    const obj = try elf_tool.packBinaryAsElf32Object(std.testing.allocator, ".txm_module", payload);
    defer std.testing.allocator.free(obj);

    try std.testing.expectEqualStrings(elf.MAGIC, obj[0..4]);

    const ehdr = std.mem.bytesToValue(elf.Elf32_Ehdr, obj[0..@sizeOf(elf.Elf32_Ehdr)]);
    try std.testing.expectEqual(elf.ET.REL, ehdr.e_type);
    try std.testing.expectEqual(elf.EM.ARM, ehdr.e_machine);
    try std.testing.expectEqual(@as(u16, 3), ehdr.e_shnum);

    const stripped = try elf_tool.stripElf32ObjectSections(std.testing.allocator, obj, &.{".txm_module"});
    defer std.testing.allocator.free(stripped);
    const sec1 = std.mem.bytesToValue(
        elf.Elf32_Shdr,
        stripped[ehdr.e_shoff + @sizeOf(elf.Elf32_Shdr) ..][0..@sizeOf(elf.Elf32_Shdr)],
    );
    try std.testing.expectEqual(elf.SHT_NULL, sec1.sh_type);
    try std.testing.expectEqual(@as(u32, 0), sec1.sh_size);
}

fn buildMinimalTestElf(allocator: std.mem.Allocator) ![]u8 {
    // 4 sections: NULL, .text (0x02000000, AX, 4 bytes), .data (VMA 0x22000000, LMA 0x02000004, WA, 4 bytes), .bss (NOBITS, WA, 8 bytes), .shstrtab
    const shstr = "\x00.text\x00.data\x00.bss\x00.shstrtab\x00";
    const text_bytes = [_]u8{ 0x00, 0xbf, 0x70, 0x47 };
    const data_bytes = [_]u8{ 0x78, 0x56, 0x34, 0x12 };

    const phoff: u32 = @sizeOf(elf.Elf32_Ehdr);
    const text_off: u32 = phoff + 2 * @sizeOf(elf.Elf32.Phdr);
    const data_off: u32 = text_off + text_bytes.len;
    const shstr_off: u32 = data_off + data_bytes.len;
    const shoff: u32 = std.mem.alignForward(u32, shstr_off + @as(u32, @intCast(shstr.len)), 4);

    var ehdr: elf.Elf32_Ehdr = zero_ehdr;
    @memcpy(ehdr.e_ident[0..4], elf.MAGIC);
    ehdr.e_ident[elf.EI_CLASS] = elf.ELFCLASS32;
    ehdr.e_ident[elf.EI_DATA] = elf.ELFDATA2LSB;
    ehdr.e_ident[elf.EI_VERSION] = 1;
    ehdr.e_type = .EXEC;
    ehdr.e_machine = .ARM;
    ehdr.e_version = 1;
    ehdr.e_entry = 0x02000001;
    ehdr.e_phoff = phoff;
    ehdr.e_shoff = shoff;
    ehdr.e_ehsize = @sizeOf(elf.Elf32_Ehdr);
    ehdr.e_phentsize = @sizeOf(elf.Elf32.Phdr);
    ehdr.e_phnum = 2;
    ehdr.e_shentsize = @sizeOf(elf.Elf32_Shdr);
    ehdr.e_shnum = 5;
    ehdr.e_shstrndx = 4;

    const phdrs = [_]elf.Elf32.Phdr{
        .{ .type = .LOAD, .offset = text_off, .vaddr = 0x02000000, .paddr = 0x02000000, .filesz = 4, .memsz = 4, .flags = .{ .R = true, .X = true }, .@"align" = 4 },
        .{ .type = .LOAD, .offset = data_off, .vaddr = 0x22000000, .paddr = 0x02000004, .filesz = 4, .memsz = 12, .flags = .{ .R = true, .W = true }, .@"align" = 4 },
    };

    var shdrs: [5]elf.Elf32_Shdr = @splat(zero_shdr);
    shdrs[1] = .{ .sh_name = 1, .sh_type = elf.SHT_PROGBITS, .sh_flags = elf.SHF_ALLOC | elf.SHF_EXECINSTR, .sh_addr = 0x02000000, .sh_offset = text_off, .sh_size = 4, .sh_link = 0, .sh_info = 0, .sh_addralign = 4, .sh_entsize = 0 };
    shdrs[2] = .{ .sh_name = 7, .sh_type = elf.SHT_PROGBITS, .sh_flags = elf.SHF_ALLOC | elf.SHF_WRITE, .sh_addr = 0x22000000, .sh_offset = data_off, .sh_size = 4, .sh_link = 0, .sh_info = 0, .sh_addralign = 4, .sh_entsize = 0 };
    shdrs[3] = .{ .sh_name = 13, .sh_type = elf.SHT_NOBITS, .sh_flags = elf.SHF_ALLOC | elf.SHF_WRITE, .sh_addr = 0x22000004, .sh_offset = shstr_off, .sh_size = 8, .sh_link = 0, .sh_info = 0, .sh_addralign = 4, .sh_entsize = 0 };
    shdrs[4] = .{ .sh_name = 18, .sh_type = elf.SHT_STRTAB, .sh_flags = 0, .sh_addr = 0, .sh_offset = shstr_off, .sh_size = shstr.len, .sh_link = 0, .sh_info = 0, .sh_addralign = 1, .sh_entsize = 0 };

    const out = try allocator.alloc(u8, shoff + 5 * @sizeOf(elf.Elf32_Shdr));
    @memset(out, 0);
    @memcpy(out[0..@sizeOf(elf.Elf32_Ehdr)], std.mem.asBytes(&ehdr));
    @memcpy(out[phoff..][0 .. 2 * @sizeOf(elf.Elf32.Phdr)], std.mem.sliceAsBytes(&phdrs));
    @memcpy(out[text_off..][0..4], &text_bytes);
    @memcpy(out[data_off..][0..4], &data_bytes);
    @memcpy(out[shstr_off..][0..shstr.len], shstr);
    @memcpy(out[shoff..][0 .. 5 * @sizeOf(elf.Elf32_Shdr)], std.mem.sliceAsBytes(&shdrs));
    return out;
}

test "elfToBin, elfToIhex, and computeSize honor LMA relocation and remove-section" {
    const elf_bytes = try buildMinimalTestElf(std.testing.allocator);
    defer std.testing.allocator.free(elf_bytes);

    const counts = try elf_tool.computeSize(elf_bytes);
    try std.testing.expectEqual(@as(u64, 4), counts.text);
    try std.testing.expectEqual(@as(u64, 4), counts.data);
    try std.testing.expectEqual(@as(u64, 8), counts.bss);

    const bin = try elf_tool.elfToBin(std.testing.allocator, elf_bytes, &.{});
    defer std.testing.allocator.free(bin);
    try std.testing.expectEqualSlices(u8, &.{ 0x00, 0xbf, 0x70, 0x47, 0x78, 0x56, 0x34, 0x12 }, bin);

    const hex = try elf_tool.elfToIhex(std.testing.allocator, elf_bytes, &.{".data"});
    defer std.testing.allocator.free(hex);
    try std.testing.expectEqualStrings(
        ":020000040200F8\r\n:0400000000BF704786\r\n:0400000502000001F4\r\n:00000001FF\r\n",
        hex,
    );
}

test "stripEmptyOptionSettingLoads drops empty option-setting PT_LOAD segments" {
    // Build a 3-PHDR ELF where the middle PT_LOAD covers only empty .option_setting_ofs0.
    const shstr = "\x00.text\x00.option_setting_ofs0\x00.shstrtab\x00";
    const text_bytes = [_]u8{ 0x00, 0xbf, 0x70, 0x47 };
    const phoff: u32 = @sizeOf(elf.Elf32_Ehdr);
    const text_off: u32 = phoff + 3 * @sizeOf(elf.Elf32.Phdr);
    const shstr_off: u32 = text_off + text_bytes.len;
    const shoff: u32 = std.mem.alignForward(u32, shstr_off + @as(u32, @intCast(shstr.len)), 4);

    var ehdr: elf.Elf32_Ehdr = zero_ehdr;
    @memcpy(ehdr.e_ident[0..4], elf.MAGIC);
    ehdr.e_ident[elf.EI_CLASS] = elf.ELFCLASS32;
    ehdr.e_ident[elf.EI_DATA] = elf.ELFDATA2LSB;
    ehdr.e_ident[elf.EI_VERSION] = 1;
    ehdr.e_type = .EXEC;
    ehdr.e_machine = .ARM;
    ehdr.e_version = 1;
    ehdr.e_phoff = phoff;
    ehdr.e_shoff = shoff;
    ehdr.e_ehsize = @sizeOf(elf.Elf32_Ehdr);
    ehdr.e_phentsize = @sizeOf(elf.Elf32.Phdr);
    ehdr.e_phnum = 3;
    ehdr.e_shentsize = @sizeOf(elf.Elf32_Shdr);
    ehdr.e_shnum = 4;
    ehdr.e_shstrndx = 3;

    const phdrs = [_]elf.Elf32.Phdr{
        .{ .type = .LOAD, .offset = text_off, .vaddr = 0x02000000, .paddr = 0x02000000, .filesz = 4, .memsz = 4, .flags = .{ .R = true, .X = true }, .@"align" = 4 },
        .{ .type = .LOAD, .offset = 0, .vaddr = 0x02C9F040, .paddr = 0x02C9F040, .filesz = 0x100, .memsz = 0x100, .flags = .{ .R = true }, .@"align" = 4 },
        .{ .type = .GNU_STACK, .offset = 0, .vaddr = 0, .paddr = 0, .filesz = 0, .memsz = 0, .flags = .{ .R = true, .W = true }, .@"align" = 0 },
    };

    var shdrs: [4]elf.Elf32_Shdr = @splat(zero_shdr);
    shdrs[1] = .{ .sh_name = 1, .sh_type = elf.SHT_PROGBITS, .sh_flags = elf.SHF_ALLOC | elf.SHF_EXECINSTR, .sh_addr = 0x02000000, .sh_offset = text_off, .sh_size = 4, .sh_link = 0, .sh_info = 0, .sh_addralign = 4, .sh_entsize = 0 };
    shdrs[2] = .{ .sh_name = 7, .sh_type = elf.SHT_PROGBITS, .sh_flags = elf.SHF_ALLOC, .sh_addr = 0x02C9F040, .sh_offset = shstr_off, .sh_size = 0, .sh_link = 0, .sh_info = 0, .sh_addralign = 1, .sh_entsize = 0 };
    shdrs[3] = .{ .sh_name = 28, .sh_type = elf.SHT_STRTAB, .sh_flags = 0, .sh_addr = 0, .sh_offset = shstr_off, .sh_size = shstr.len, .sh_link = 0, .sh_info = 0, .sh_addralign = 1, .sh_entsize = 0 };

    const raw = try std.testing.allocator.alloc(u8, shoff + 4 * @sizeOf(elf.Elf32_Shdr));
    defer std.testing.allocator.free(raw);
    @memset(raw, 0);
    @memcpy(raw[0..@sizeOf(elf.Elf32_Ehdr)], std.mem.asBytes(&ehdr));
    @memcpy(raw[phoff..][0 .. 3 * @sizeOf(elf.Elf32.Phdr)], std.mem.sliceAsBytes(&phdrs));
    @memcpy(raw[text_off..][0..4], &text_bytes);
    @memcpy(raw[shstr_off..][0..shstr.len], shstr);
    @memcpy(raw[shoff..][0 .. 4 * @sizeOf(elf.Elf32_Shdr)], std.mem.sliceAsBytes(&shdrs));

    const cleaned = try elf_tool.stripEmptyOptionSettingLoads(std.testing.allocator, raw);
    defer std.testing.allocator.free(cleaned);

    const new_ehdr = std.mem.bytesToValue(elf.Elf32_Ehdr, cleaned[0..@sizeOf(elf.Elf32_Ehdr)]);
    try std.testing.expectEqual(@as(u16, 2), new_ehdr.e_phnum);
    const p0 = std.mem.bytesToValue(elf.Elf32.Phdr, cleaned[phoff..][0..@sizeOf(elf.Elf32.Phdr)]);
    const p1 = std.mem.bytesToValue(elf.Elf32.Phdr, cleaned[phoff + @sizeOf(elf.Elf32.Phdr) ..][0..@sizeOf(elf.Elf32.Phdr)]);
    try std.testing.expectEqual(@as(u32, 0x02000000), p0.vaddr);
    try std.testing.expectEqual(elf.PT.GNU_STACK, p1.type);
    const s2 = std.mem.bytesToValue(elf.Elf32_Shdr, cleaned[shoff + 2 * @sizeOf(elf.Elf32_Shdr) ..][0..@sizeOf(elf.Elf32_Shdr)]);
    try std.testing.expectEqual(elf.SHT_NULL, s2.sh_type);
}

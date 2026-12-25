//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const c = @import("checks_lib");

test "file_size catches unwaived files over 1000 lines and accepts waived or prose files" {
    const alloc = std.testing.allocator;
    const over = try alloc.alloc(u8, 1001 * 2);
    defer alloc.free(over);
    for (0..1001) |i| {
        over[i * 2] = 'x';
        over[i * 2 + 1] = '\n';
    }
    try std.testing.expectEqual(@as(?usize, 1001), c.file_size.checkContent("a.c", over));
    try std.testing.expectEqual(@as(?usize, null), c.file_size.checkContent("a.md", over));
    const waived = try std.fmt.allocPrint(alloc, "// FILE-SIZE-OK: intentional\n{s}", .{over});
    defer alloc.free(waived);
    try std.testing.expectEqual(@as(?usize, null), c.file_size.checkContent("a.zig", waived));
}

test "freestanding catches assert.h, runtime assert(), end=, and .heap" {
    try std.testing.expect(!c.freestanding.checkSourceAsserts("#include <assert.h>\nvoid f(void){}"));
    try std.testing.expect(!c.freestanding.checkSourceAsserts("void f(int x){ assert(x > 0); }"));
    try std.testing.expect(c.freestanding.checkSourceAsserts("#define assert(x) RA8_ASSERT(x)\nvoid f(void){ RA8_ASSERT(1); }"));
    try std.testing.expect(!c.freestanding.checkLinkerScript("bad.ld", "PROVIDE(end = .);"));
    try std.testing.expect(!c.freestanding.checkLinkerScript("bad.ld", "SECTIONS { .heap : { } }"));
    try std.testing.expect(c.freestanding.checkLinkerScript("ok.ld", "/* end = .; */\nSECTIONS { .text : { } }"));
}

test "tool_versions exact, major, and toolchain.json manifest parser" {
    try std.testing.expect(c.tool_versions.matchesVersion("shellcheck 0.11.0", "0.11.0", .exact));
    try std.testing.expect(!c.tool_versions.matchesVersion("shellcheck 0.9.0", "0.11.0", .exact));
    try std.testing.expect(c.tool_versions.matchesVersion("tool 14.2.0", "14", .major));
    try std.testing.expect(!c.tool_versions.matchesVersion("tool 13.3.0", "14", .major));

    const manifest = "{\"schema_version\":1,\"tools\":{\"zig\":{\"version\":\"0.17.0\"},\"just\":{\"version\":\"1.58.0\"}}}";
    const zig_pin = (try c.tool_versions.parseToolchainPin(std.testing.allocator, manifest, "zig")).?;
    defer std.testing.allocator.free(zig_pin);
    try std.testing.expectEqualStrings("0.17.0", zig_pin);

    const just_pin = (try c.tool_versions.parseToolchainPin(std.testing.allocator, manifest, "just")).?;
    defer std.testing.allocator.free(just_pin);
    try std.testing.expectEqualStrings("1.58.0", just_pin);

    try std.testing.expectEqual(@as(?[]u8, null), try c.tool_versions.parseToolchainPin(std.testing.allocator, manifest, "missing"));
    const bad_schema = "{\"schema_version\":2,\"tools\":{\"zig\":{\"version\":\"0.17.0\"}}}";
    try std.testing.expectEqual(@as(?[]u8, null), try c.tool_versions.parseToolchainPin(std.testing.allocator, bad_schema, "zig"));
}

test "elf_sg validates SG veneer stride, collisions, and pinned tz_nsc_cgc_usb layout" {
    var syms = std.StringHashMap(u32).init(std.testing.allocator);
    defer syms.deinit();
    var buf: [32]u8 = undefined;
    var dummy_names: std.ArrayList([]const u8) = .empty;
    defer {
        for (dummy_names.items) |n| std.testing.allocator.free(n);
        dummy_names.deinit(std.testing.allocator);
    }
    for (0..150) |i| {
        const s = try std.fmt.allocPrint(std.testing.allocator, "sym_{d}", .{i});
        try dummy_names.append(std.testing.allocator, s);
        try syms.put(s, 0x02000000 + @as(u32, @intCast(i * 4)));
    }
    try syms.put(c.elf_sg.base_symbol, 0x02001000);
    try syms.put(c.elf_sg.end_symbol, 0x02001020);
    try syms.put("__acle_se_ra8_nsc_cgc_init", 0x02000201);
    try syms.put("ra8_nsc_cgc_init", 0x02001001);
    try syms.put("__acle_se_ra8_nsc_cgc_get_clock_hz", 0x02000221);
    try syms.put("ra8_nsc_cgc_get_clock_hz", 0x02001009);
    try syms.put("__acle_se_ra8_nsc_cgc_deinit", 0x02000241);
    try syms.put("ra8_nsc_cgc_deinit", 0x02001011);

    var w = std.Io.Writer.fixed(&buf);
    try std.testing.expectEqual(@as(u8, 0), try c.elf_sg.checkSymbols(std.testing.allocator, &syms, &w));

    try syms.put("ra8_nsc_cgc_init", 0x02001011);
    try syms.put("ra8_nsc_cgc_deinit", 0x02001001);
    var err_buf: [256]u8 = undefined;
    var ew = std.Io.Writer.fixed(&err_buf);
    try std.testing.expectEqual(@as(u8, 1), try c.elf_sg.checkSymbols(std.testing.allocator, &syms, &ew));
}

test "readElf32DefinedSymbols rejects overflowing u32 e_shoff without panicking" {
    var bad: [64]u8 = @splat(0);
    @memcpy(bad[0..4], "\x7fELF");
    bad[4] = 1; // ELFCLASS32
    bad[5] = 1; // ELFDATA2LSB
    std.mem.writeInt(u32, bad[32..36], 0xFFFF_FFF0, .little); // e_shoff
    std.mem.writeInt(u16, bad[46..48], 40, .little); // e_shentsize
    std.mem.writeInt(u16, bad[48..50], 1, .little); // e_shnum
    try std.testing.expectError(error.InvalidElf32, c.elf_sg.readElf32DefinedSymbols(std.testing.allocator, &bad));
}

test "test_suffix forbids *_test.zig outside allowlisted self_test.zig" {
    try std.testing.expect(c.test_suffix.isForbiddenPath("tests/core/tests/foo_test.zig"));
    try std.testing.expect(!c.test_suffix.isForbiddenPath("tests/core/tests/foo.zig"));
    try std.testing.expect(!c.test_suffix.isForbiddenPath("libs/drivers/fw_drv_audio/src/self_test.zig"));
}

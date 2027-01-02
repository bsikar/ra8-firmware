//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const g = @import("gates_lib");

test "stack_usage parses .su lines, flags dynamic, critical > 256 B, and first-party > 2048 B" {
    const alloc = std.testing.allocator;
    const ok = g.stack_usage.parseSuLine(alloc, "apps/foo/a.zig:10:1:ok_fn\t128\tstatic", "app").?;
    const crit = g.stack_usage.parseSuLine(alloc, "libs/hal/ra8_hal/src/ra8_isr.zig:5:1:isr_fn\t512\tstatic", "app").?;
    const soup = g.stack_usage.parseSuLine(alloc, "/zig-pkg/third_party_crypto/sha256.zig:1:1:sha\t4096\tstatic", "app").?;
    const fp_big = g.stack_usage.parseSuLine(alloc, "libs/security/fw_tls/src/sha256.zig:9:1:big_fn\t3072\tstatic", "app").?;
    const dyn = g.stack_usage.parseSuLine(alloc, "apps/foo/vla.zig:3:1:vla_fn\t64\tdynamic,bounded", "app").?;
    defer for ([_]g.stack_usage.StackEntry{ ok, crit, soup, fp_big, dyn }) |e| {
        alloc.free(e.app);
        alloc.free(e.tu);
        alloc.free(e.func);
    };

    var err_buf: [1024]u8 = undefined;
    var ew = std.Io.Writer.fixed(&err_buf);
    const v_empty = try g.stack_usage.evaluate(&.{}, 0, 2048, 1, true, false, &ew);
    try std.testing.expectEqual(@as(u8, 2), v_empty.exit_code);

    const v_clean = try g.stack_usage.evaluate(&.{ ok, soup }, 2, 2048, 1, true, false, &ew);
    try std.testing.expectEqual(@as(u8, 0), v_clean.exit_code);

    const v_bad = try g.stack_usage.evaluate(&.{ ok, crit, fp_big, dyn }, 4, 2048, 1, true, false, &ew);
    try std.testing.expectEqual(@as(u8, 1), v_bad.exit_code);
    try std.testing.expectEqual(@as(usize, 1), v_bad.critical_violations);
    try std.testing.expectEqual(@as(usize, 1), v_bad.dynamic_violations);
    try std.testing.expectEqual(@as(usize, 2), v_bad.strict_first_party_violations);
}

test "stack_usage decodes synthetic ELF32 .stack_sizes section" {
    const alloc = std.testing.allocator;
    // Build minimal ELF32 with shstrtab, .strtab, .symtab, .text, .stack_sizes
    const shstr = "\x00.shstrtab\x00.strtab\x00.symtab\x00.text\x00.stack_sizes\x00";
    const strtab = "\x00apps/foo/x.zig\x00my_fn\x00";
    var symtab: [48]u8 = @splat(0);
    // sym 1: STT_FILE ("apps/foo/x.zig") at str offset 1
    std.mem.writeInt(u32, symtab[16..20], 1, .little);
    symtab[28] = 4; // STT_FILE
    // sym 2: STT_FUNC ("my_fn") at str offset 16, sec 4 (.text), val 1 (Thumb)
    std.mem.writeInt(u32, symtab[32..36], 16, .little);
    std.mem.writeInt(u32, symtab[36..40], 1, .little);
    symtab[44] = 0x12; // GLOBAL | FUNC
    std.mem.writeInt(u16, symtab[46..48], 4, .little);

    const text = [_]u8{ 0x70, 0x47, 0x00, 0x00 };
    const ss = [_]u8{ 0, 0, 0, 0, 0x80, 0x20 }; // addend=0, uleb128(4096)

    var elf: std.ArrayList(u8) = .empty;
    defer elf.deinit(alloc);
    try elf.appendSlice(alloc, "\x7fELF\x01\x01\x01");
    try elf.appendNTimes(alloc, 0, 9);
    try elf.resize(alloc, 52);
    std.mem.writeInt(u16, elf.items[16..18], 1, .little);
    std.mem.writeInt(u16, elf.items[18..20], 40, .little);
    std.mem.writeInt(u32, elf.items[20..24], 1, .little);
    std.mem.writeInt(u16, elf.items[40..42], 52, .little);
    std.mem.writeInt(u16, elf.items[46..48], 40, .little);
    std.mem.writeInt(u16, elf.items[48..50], 6, .little);
    std.mem.writeInt(u16, elf.items[50..52], 1, .little);

    const o1 = elf.items.len;
    try elf.appendSlice(alloc, shstr);
    const o2 = elf.items.len;
    try elf.appendSlice(alloc, strtab);
    const o3 = elf.items.len;
    try elf.appendSlice(alloc, &symtab);
    const o4 = elf.items.len;
    try elf.appendSlice(alloc, &text);
    const o5 = elf.items.len;
    try elf.appendSlice(alloc, &ss);
    const shoff: u32 = @intCast(elf.items.len);
    std.mem.writeInt(u32, elf.items[32..36], shoff, .little);

    const shs = [_][10]u32{
        .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },
        .{ 1, 3, 0, 0, @intCast(o1), shstr.len, 0, 0, 1, 0 },
        .{ 11, 3, 0, 0, @intCast(o2), strtab.len, 0, 0, 1, 0 },
        .{ 19, 2, 0, 0, @intCast(o3), symtab.len, 2, 2, 4, 16 },
        .{ 27, 1, 6, 0, @intCast(o4), text.len, 0, 0, 2, 0 },
        .{ 33, 1, 0x80, 0, @intCast(o5), ss.len, 4, 0, 1, 0 },
    };
    for (shs) |row| {
        for (row) |word| {
            var b: [4]u8 = undefined;
            std.mem.writeInt(u32, &b, word, .little);
            try elf.appendSlice(alloc, &b);
        }
    }

    const entries = try g.stack_usage.parseElfStackSizes(alloc, elf.items, "app2", "fallback.o");
    defer {
        for (entries) |e| {
            alloc.free(e.app);
            alloc.free(e.tu);
            alloc.free(e.func);
        }
        alloc.free(entries);
    }
    try std.testing.expectEqual(@as(usize, 1), entries.len);
    try std.testing.expectEqualStrings("apps/foo/x.zig", entries[0].tu);
    try std.testing.expectEqualStrings("my_fn", entries[0].func);
    try std.testing.expectEqual(@as(u32, 4096), entries[0].bytes);
}

test "app_sizes classifies text/data/bss buckets matching scripts/report/app_sizes.py" {
    try std.testing.expectEqual(g.app_sizes.Bucket.text, g.app_sizes.classifySection(".text.main"));
    try std.testing.expectEqual(g.app_sizes.Bucket.text, g.app_sizes.classifySection(".gnu.sgstubs"));
    try std.testing.expectEqual(g.app_sizes.Bucket.data, g.app_sizes.classifySection(".data.init"));
    try std.testing.expectEqual(g.app_sizes.Bucket.bss, g.app_sizes.classifySection(".bss.heap"));
    try std.testing.expectEqual(g.app_sizes.Bucket.ignore, g.app_sizes.classifySection(".debug_info"));
    try std.testing.expectEqual(g.app_sizes.Bucket.ignore, g.app_sizes.classifySection(".option_setting_ofs"));
}

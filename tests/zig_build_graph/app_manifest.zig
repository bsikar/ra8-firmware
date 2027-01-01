//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `app.zon` schema parsing, ZON serialization, table merge,
//! and CMakeLists parity across pilot manifests (RA8FW-1454, 1455, 1457).

const std = @import("std");
const graph = @import("build_graph");
const app_manifest = graph.app_manifest;
const app_shapes = graph.app_shapes;
const app_zon_index = @import("app_zon_index");

test "app.zon schema parses all ra8_add_app keywords and round-trips through renderZon" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const full = app_manifest.Manifest{
        .name = "full_schema_probe",
        .board = "ra8p1",
        .stack_bytes = 8192,
        .description = "Covers every schema flag",
        .uses = &.{ "fw_rtos", "ra8_usb_core", "ra8_tcpip", "ra8_wear_level", "ra8_ble_host", "fw_tls", "ra8_c6proto" },
        .libs = &.{ "ra8_io", "fw_fs", "ra8_board_ra8p1" },
        .zig_libraries = &.{"fw_core"},
        .off_target_libs = &.{"fw_crypto"},
        .rtos_heap = "SDRAM",
        .mram_length = "512K",
        .boot_profile = "ns_usb_handoff",
        .no_nsc = true,
        .nsc_srcs = &.{"ra8_nsc_cgc.zig"},
        .extra_srcs = &.{"examples/common/helper.c"},
        .aux_srcs = &.{"src/cpu1_main.c"},
        .sram_text = &.{"flash.zig"},
        .cpu1_image = true,
        .ns_inline_image = true,
        .links_in_debug = false,
        .trust_zone = true,
        .cmse_implib = "app_implib.o",
        .zig_main = "src/main.zig",
        .txm_module = "hello",
        .txm_manager = true,
        .fwapp_module = "setup",
        .fwapp_modules = &.{ "a", "b" },
    };

    const rendered = try app_manifest.renderZon(alloc, full);
    const parsed = try app_manifest.parseZon(std.testing.allocator, alloc, "probe/app.zon", rendered);
    try std.testing.expectEqualStrings("full_schema_probe", parsed.name);
    try std.testing.expectEqual(@as(u32, 8192), parsed.stack_bytes);
    try std.testing.expect(parsed.cpu1_image);
    try std.testing.expect(parsed.ns_inline_image);
    try std.testing.expect(parsed.no_nsc);
    try std.testing.expect(!parsed.links_in_debug);
    try std.testing.expect(parsed.trust_zone);
    try std.testing.expectEqualStrings("app_implib.o", parsed.cmse_implib.?);
    try std.testing.expectEqualStrings("src/main.zig", parsed.zig_main.?);

    const cross = app_manifest.toCrossApp(alloc, "examples/probe", parsed);
    try std.testing.expectEqualStrings("libs/boards/ra8_board_ra8p1", cross.board);
    try std.testing.expectEqualStrings("libs/boards/ra8_board_ra8p1/ld/linker_script.ld", cross.linker_script);
    try std.testing.expectEqualStrings("SDRAM", cross.rtos_heap.?);
    try std.testing.expectEqualStrings("512K", cross.mram_length.?);
    try std.testing.expectEqualStrings("ns_usb_handoff", cross.boot_profile.?);
}

test "mergeWithTable overrides matching dirs in place and appends new manifests" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const table = [_]graph.cross_sources.CrossApp{
        .{ .name = "first", .dir = "examples/a", .board = "libs/boards/ra8_board_ek_ra8d2", .linker_script = "x.ld", .libs = &.{}, .zig_libraries = &.{} },
        .{ .name = "second", .dir = "examples/b", .board = "libs/boards/ra8_board_ek_ra8d2", .linker_script = "x.ld", .libs = &.{}, .zig_libraries = &.{} },
    };
    const m_override = app_manifest.Manifest{ .name = "first", .stack_bytes = 4096 };
    const m_new = app_manifest.Manifest{ .name = "third", .uses = &.{"fw_rtos"} };
    const disc = [_]app_manifest.DiscoveredApp{
        .{ .dir = "examples/a", .manifest_path = "examples/a/app.zon", .raw_text = "", .manifest = m_override, .cross_app = app_manifest.toCrossApp(alloc, "examples/a", m_override) },
        .{ .dir = "examples/c", .manifest_path = "examples/c/app.zon", .raw_text = "", .manifest = m_new, .cross_app = app_manifest.toCrossApp(alloc, "examples/c", m_new) },
    };
    const merged = app_manifest.mergeWithTable(alloc, &table, &disc);
    try std.testing.expectEqual(@as(usize, 3), merged.len);
    try std.testing.expectEqual(@as(u32, 4096), merged[0].stack_bytes);
    try std.testing.expectEqualStrings("second", merged[1].name);
    try std.testing.expectEqualStrings("third", merged[2].name);
}

test "app.zon index parses all checked-in manifests including dfu_selftest_*" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    var found: usize = 0;
    for (app_zon_index.entries) |entry| {
        if (std.mem.indexOf(u8, entry.dir, "dfu_selftest_") != null) found += 1;
        const m = try app_manifest.parseZon(std.testing.allocator, alloc, entry.path, entry.zon);
        try std.testing.expect(m.name.len > 0);
    }
    try std.testing.expectEqual(@as(usize, 3), found);
    _ = app_shapes;
}

test "app.zon index derives standalone FPB targets automatically from .board" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    var seen_ra4t1 = false;
    var seen_ra8e1 = false;
    for (app_zon_index.entries) |entry| {
        const m = try app_manifest.parseZon(std.testing.allocator, alloc, entry.path, entry.zon);
        const cross = app_manifest.toCrossApp(alloc, entry.dir, m);
        if (std.mem.eql(u8, m.name, "blink_fpb_ra4t1")) {
            try std.testing.expectEqualStrings("fpb_ra4t1", m.board);
            try std.testing.expect(graph.device.isStandaloneBoard(cross.board));
            try std.testing.expectEqual(graph.cross_image.lld_toolchain.Cpu.cortex_m33, graph.device.rtCpu(cross.board));
            try std.testing.expectEqual(&std.Target.arm.cpu.cortex_m33, graph.device.zigTargetQuery(cross.board).cpu_model.explicit);
            seen_ra4t1 = true;
        } else if (std.mem.eql(u8, m.name, "blink_fpb_ra8e1")) {
            try std.testing.expectEqualStrings("fpb_ra8e1", m.board);
            try std.testing.expect(graph.device.isStandaloneBoard(cross.board));
            try std.testing.expectEqual(graph.cross_image.lld_toolchain.Cpu.cortex_m85, graph.device.rtCpu(cross.board));
            try std.testing.expectEqual(&std.Target.arm.cpu.cortex_m85, graph.device.zigTargetQuery(cross.board).cpu_model.explicit);
            seen_ra8e1 = true;
        }
    }
    try std.testing.expect(seen_ra4t1);
    try std.testing.expect(seen_ra8e1);

    // A brand-new minimal fpb_ra4t1 manifest with no .local block still targets Cortex-M33.
    const minimal_zon =
        \\.{
        \\    .name = "new_fpb_ra4t1_app",
        \\    .board = "fpb_ra4t1",
        \\}
    ;
    const parsed = try app_manifest.parseZon(std.testing.allocator, alloc, "examples/fpb_ra4t1/new/app.zon", minimal_zon);
    const cross = app_manifest.toCrossApp(alloc, "examples/fpb_ra4t1/new", parsed);
    try std.testing.expect(graph.device.isStandaloneBoard(cross.board));
    try std.testing.expectEqual(graph.cross_image.lld_toolchain.Cpu.cortex_m33, graph.device.rtCpu(cross.board));
    try std.testing.expectEqual(&std.Target.arm.cpu.cortex_m33, graph.cross_sources.zigTargetQueryForBoard(cross.board).cpu_model.explicit);
}

test "app.zon rejects unknown fields such as .libraries or .stack_size (RA8FW-2486)" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const bad_libs =
        \\.{
        \\    .name = "typo_libs",
        \\    .libraries = .{"fw_core"},
        \\}
    ;
    try std.testing.expectError(
        error.ParseZon,
        app_manifest.parseZon(std.testing.allocator, alloc, "typo_libs/app.zon", bad_libs),
    );

    const bad_stack =
        \\.{
        \\    .name = "typo_stack",
        \\    .stack_size = 8192,
        \\}
    ;
    try std.testing.expectError(
        error.ParseZon,
        app_manifest.parseZon(std.testing.allocator, alloc, "typo_stack/app.zon", bad_stack),
    );
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for Zig dual-core CPU1 (Cortex-M33) image wiring.

const std = @import("std");
const graph = @import("build_graph");
const cpu1_image = graph.cpu1_image;
const cross_apps = graph.cross_apps;

fn appNamed(name: []const u8) graph.cross_sources.CrossApp {
    for (cross_apps) |app| {
        if (std.mem.eql(u8, app.name, name)) return app;
    }
    @panic("no such app");
}

test "a Zig CPU1 entry is built for Cortex-M33 with hard-float VFPv5-SP-D16" {
    const q = cpu1_image.zig_target_query;
    try std.testing.expectEqual(std.Target.Cpu.Arch.thumb, q.cpu_arch.?);
    try std.testing.expectEqual(std.Target.Os.Tag.freestanding, q.os_tag.?);
    try std.testing.expectEqual(std.Target.Abi.eabihf, q.abi.?);
    try std.testing.expectEqual(&std.Target.arm.cpu.cortex_m33, q.cpu_model.explicit);
}

test "dual-core CPU1 apps all have Zig entries and valid board linker script fallbacks" {
    const alloc = std.testing.allocator;
    var dual_count: usize = 0;
    for (cross_apps) |app| {
        const image = app.cpu1 orelse continue;
        dual_count += 1;
        try std.testing.expect(std.mem.endsWith(u8, image.entry_source, ".zig"));
        const fallback = cpu1_image.boardLinkerScript(alloc, app.board, image.linker_script);
        defer alloc.free(fallback);
        try std.testing.expect(std.mem.startsWith(u8, fallback, app.board));
    }
    try std.testing.expect(dual_count >= 10);
}

test "only Module Manager CPU1 images carry an rtos_module and board module fragment" {
    const alloc = std.testing.allocator;
    const mod_mgr = appNamed("mod_manager_cpu1");
    try std.testing.expectEqualStrings("mod_hello_m33", mod_mgr.cpu1.?.rtos_module.?);
    const frag = cpu1_image.rtosModuleFragment(alloc, mod_mgr.board);
    defer alloc.free(frag);
    try std.testing.expectEqualStrings("libs/boards/ra8_board_ek_ra8d2/ld/fw_module_cpu1.ld", frag);
}

test "RA8P1 ping-pong pairs link CPU1 from ra8_board_ra8p1" {
    const alloc = std.testing.allocator;
    const p1 = appNamed("cpu1_pingpong_ra8p1");
    const script = cpu1_image.boardLinkerScript(alloc, p1.board, p1.cpu1.?.linker_script);
    defer alloc.free(script);
    try std.testing.expectEqualStrings("libs/boards/ra8_board_ra8p1/ld/linker_script_cpu1.ld", script);
}

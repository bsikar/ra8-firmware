//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root Zig build-graph invariant test suite covering app discovery, Zig
//! boot & NSC selection, middleware resolution, NS defines, device profiles,
//! and sub-suite aggregation.

const std = @import("std");
const graph = @import("build_graph");
const sources = graph.cross_sources;
const middleware = graph.middleware;
const ns_image = graph.ns_image;
const arm_flags = graph.arm_flags;

test "library_aliases maps ra8_io_bus to ra8_io archive" {
    try std.testing.expectEqual(@as(usize, 1), sources.library_aliases.len);
    try std.testing.expectEqualStrings("ra8_io_bus", sources.library_aliases[0].name);
    try std.testing.expectEqualStrings("ra8_io", sources.library_aliases[0].zig_archive.?);
}

test "isAuxSource identifies secondary image sources" {
    var dual_app = graph.cross_apps[0];
    dual_app.aux_srcs = &.{"src/cpu1_main.zig"};
    try std.testing.expect(sources.isAuxSource(dual_app, "src/cpu1_main.zig"));
    try std.testing.expect(!sources.isAuxSource(dual_app, "src/main.zig"));
}

test "middleware.resolve pulls transitive fw_rtos dependency without duplicates" {
    const alloc = std.testing.allocator;
    const resolved = middleware.resolve(alloc, &.{ "ra8_usb_core", "ra8_tcpip" });
    defer alloc.free(resolved);
    try std.testing.expectEqual(@as(usize, 3), resolved.len);
    try std.testing.expectEqualStrings("fw_rtos", resolved[0].name);
    try std.testing.expectEqualStrings("ra8_usb_core", resolved[1].name);
    try std.testing.expectEqualStrings("ra8_tcpip", resolved[2].name);
}

test "TrustZone flags and CMSE import library appear only on TrustZone apps" {
    try std.testing.expectEqualStrings("-DRA8_TRUSTZONE_ENABLED=1", arm_flags.trust_zone.define);
    try std.testing.expectEqualStrings("-mcmse", arm_flags.trust_zone.cmse);
    var tz_count: usize = 0;
    for (graph.cross_apps) |app| {
        if (app.trust_zone) {
            tz_count += 1;
        } else {
            try std.testing.expect(app.cmse_implib == null);
        }
    }
    try std.testing.expect(tz_count >= 2);
}

test "NS image defines are sorted and deduplicated" {
    const alloc = std.testing.allocator;
    const img: ns_image.NsImage = .{
        .name = "test_ns",
        .defines = &.{ "-DZ_DEF", "-DA_DEF", "-DZ_DEF" },
    };
    const out = ns_image.defines(alloc, img, .{ .name = "" }, &.{"-DRA8_FREESTANDING"});
    defer alloc.free(out);
    try std.testing.expectEqual(@as(usize, 3), out.len);
    try std.testing.expectEqualStrings("-DA_DEF", out[0]);
    try std.testing.expectEqualStrings("-DRA8_FREESTANDING", out[1]);
    try std.testing.expectEqualStrings("-DZ_DEF", out[2]);
}

test "bootOptions forwards TrustZone and cache/MPU gates from CrossApp" {
    var app = graph.cross_apps[0];
    app.trust_zone = true;
    app.cache_mpu = true;
    app.ns_xip = true;
    const opts = sources.bootOptions(app);
    try std.testing.expect(opts.trust_zone);
    try std.testing.expect(opts.cache_mpu);
    try std.testing.expect(opts.ns_xip);
    try std.testing.expect(!opts.mpu_via_hal);
}

test "nscOptionsForAppWithFullSurface narrows veneers unless full surface is requested" {
    const alloc = std.testing.allocator;
    var app = graph.cross_apps[0];
    app.no_nsc = false;
    app.nsc_srcs = &.{"ra8_nsc_cgc.zig"};

    const narrow = sources.nscOptionsForAppWithFullSurface(alloc, app, false).?;
    defer alloc.free(narrow.modules);
    try std.testing.expectEqual(@as(usize, 1), narrow.modules.len);
    try std.testing.expectEqualStrings("cgc", narrow.modules[0]);

    const full = sources.nscOptionsForAppWithFullSurface(alloc, app, true).?;
    try std.testing.expectEqual(sources.all_nsc_modules.len, full.modules.len);

    app.no_nsc = true;
    try std.testing.expect(sources.nscOptionsForAppWithFullSurface(alloc, app, true) == null);
}

test "tls_client never passes run_bist = true or bogus 0x10B rsip error" {
    const tls_src = @embedFile("tls_client_main");
    try std.testing.expect(std.mem.indexOf(u8, tls_src, ".run_bist = true") == null);
    try std.testing.expect(std.mem.indexOf(u8, tls_src, ".run_bist = false") != null);
    try std.testing.expect(std.mem.indexOf(u8, tls_src, "0x10B") == null);
    try std.testing.expect(std.mem.indexOf(u8, tls_src, "RSIP hardware entropy unavailable") != null);
}

comptime {
    _ = @import("app_local.zig");
    _ = @import("app_shapes.zig");
    _ = @import("boot_profile.zig");
    _ = @import("build_type.zig");
    _ = @import("command_surface.zig");
    _ = @import("cpu1_image.zig");
    _ = @import("cpu1_mod_hello.zig");
    _ = @import("cross_build.zig");
    _ = @import("elf_tool.zig");
    _ = @import("host_tools.zig");
    _ = @import("lib_coverage.zig");
    _ = @import("middleware_zig.zig");
    _ = @import("package_exports.zig");
    _ = @import("parity_dispatch.zig");
    _ = @import("ra8p1_cpu1_ld.zig");
    _ = @import("tcpip_host.zig");
    _ = @import("zig_main.zig");
    _ = graph.device;
    _ = graph.host_tests.shard;
    _ = graph.host_tests.affected;
    _ = graph.cross_image.lld_toolchain;
}

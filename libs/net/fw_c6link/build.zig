//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig build graph for `fw_c6link`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const Headers = struct {
    public: *std.Build.Module,
    rpc: ?*std.Build.Module,
};

fn buildHeaders(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) Headers {
    const public = b.createModule(.{
        .root_source_file = b.path("src/internal/c6link_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    const rpc = b.createModule(.{
        .root_source_file = b.path("src/internal/c6link_rpc_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    rpc.addImport("c6link_h", public);
    return .{ .public = public, .rpc = rpc };
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    _ = b.addModule("fw_c6link", .{
        .root_source_file = b.path("src/fw_c6link.zig"),
        .target = target,
        .optimize = optimize,
    });
    const headers = buildHeaders(b, target, optimize);
    const c6proto_mod = b.addModule("c6proto", .{
        .root_source_file = b.path("src/proto/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/fw_c6link_lib.zig"),
        .target = target,
        .optimize = optimize,
    });
    addHeaders(library_module, headers);
    addVendorHeaders(library_module, headers);
    library_module.addImport("c6proto", c6proto_mod);

    const library = b.addLibrary(.{
        .name = "fw_c6link",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const abi_module = b.createModule(.{
        .root_source_file = b.path("src/fw_c6link_wire.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const test_step = b.step("test", "Run Zig fw_c6link tests");
    test_step.dependOn(&b.addRunArtifact(internal_tests).step);
    const wire_inline_tests = b.addTest(.{ .root_module = abi_module });
    test_step.dependOn(&b.addRunArtifact(wire_inline_tests).step);
    test_step.dependOn(&b.addRunArtifact(abi_tests).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = c6proto_mod })).step);

    const lib_tests = [_]struct { test_src: []const u8, import_name: []const u8, sub: ?[]const u8 = null }{
        .{ .test_src = "tests/pump_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/dispatch_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/field_abi.zig", .import_name = "field_abi", .sub = "src/fw_c6link_field.zig" },
        .{ .test_src = "tests/emit_abi.zig", .import_name = "emit_abi", .sub = "src/fw_c6link_emit.zig" },
        .{ .test_src = "tests/lifecycle_abi.zig", .import_name = "lifecycle_abi", .sub = "src/fw_c6link_lifecycle.zig" },
        .{ .test_src = "tests/ready_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/eth_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/hci_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/capture_abi.zig", .import_name = "capture_abi", .sub = "src/fw_c6link_capture.zig" },
        .{ .test_src = "tests/fw_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/bt_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/wifi_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/bare_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/take_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/resp_abi.zig", .import_name = "resp_abi", .sub = "src/fw_c6link_resp.zig" },
        .{ .test_src = "tests/event_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/consume_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/call_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/ap_info_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/scan_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/mac_abi.zig", .import_name = "c6link_lib" },
        .{ .test_src = "tests/sta_abi.zig", .import_name = "c6link_lib" },
    };
    for (lib_tests) |spec| {
        addAbiTest(b, test_step, target, optimize, headers, c6proto_mod, spec.sub, spec.test_src, spec.import_name);
    }
}

fn addAbiTest(
    b: *std.Build,
    test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    headers: Headers,
    c6proto_mod: *std.Build.Module,
    sub_source: ?[]const u8,
    test_source: []const u8,
    import_name: []const u8,
) void {
    const src = sub_source orelse "src/fw_c6link_lib.zig";
    const mod = b.createModule(.{ .root_source_file = b.path(src), .target = target, .optimize = optimize });
    addHeaders(mod, headers);
    addVendorHeaders(mod, headers);
    mod.addImport("c6proto", c6proto_mod);
    const tests = b.createModule(.{ .root_source_file = b.path(test_source), .target = target, .optimize = optimize });
    tests.addImport(import_name, mod);
    addHeaders(tests, headers);
    addVendorHeaders(tests, headers);
    tests.addImport("c6proto", c6proto_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = tests })).step);
}

fn addVendorHeaders(module: *std.Build.Module, headers: Headers) void {
    if (headers.rpc) |rpc| module.addImport("c6link_rpc_h", rpc);
}

fn addHeaders(module: *std.Build.Module, headers: Headers) void {
    module.addImport("c6link_h", headers.public);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig build graph for `fw_c6link`.
//!
//! No build options: the wire layers are pure byte work with no target
//! conditionals in them.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

/// Pure-Zig ABI type views shared by every ABI file in `fw_c6link`.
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
        .root_source_file = b.path("src/internal/standalone_c6link_h.zig"),
        .target = target,
        .optimize = optimize,
    });
    const rpc = b.createModule(.{
        .root_source_file = b.path("src/internal/standalone_c6link_rpc_h.zig"),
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

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/fw_c6link_lib.zig"),
        .target = target,
        .optimize = optimize,
    });
    addHeaders(library_module, headers);
    addVendorHeaders(library_module, headers);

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
        .root_source_file = b.path("src/fw_c6link_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const test_step = b.step("test", "Run Zig fw_c6link tests");
    test_step.dependOn(&b.addRunArtifact(internal_tests).step);
    test_step.dependOn(&b.addRunArtifact(abi_tests).step);
    addHeaderAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_pump_abi.zig", "tests/pump_abi_test.zig", "pump_abi");
    addHeaderAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_dispatch_abi.zig", "tests/dispatch_abi_test.zig", "dispatch_abi");
    addHeaderAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_field_abi.zig", "tests/field_abi_test.zig", "field_abi");
    addHeaderAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_emit_abi.zig", "tests/emit_abi_test.zig", "emit_abi");
    addHeaderAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_lifecycle_abi.zig", "tests/lifecycle_abi_test.zig", "lifecycle_abi");
    addHeaderAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_ready_abi.zig", "tests/ready_abi_test.zig", "ready_abi");
    addHeaderAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_eth_abi.zig", "tests/eth_abi_test.zig", "eth_abi");
    addHeaderAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_hci_abi.zig", "tests/hci_abi_test.zig", "hci_abi");
    addHeaderAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_capture_abi.zig", "tests/capture_abi_test.zig", "capture_abi");
    addCodecAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_fw_abi.zig", "tests/fw_abi_test.zig", "fw_abi");
    addCodecAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_bt_abi.zig", "tests/bt_abi_test.zig", "bt_abi");
    addCodecAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_wifi_abi.zig", "tests/wifi_abi_test.zig", "wifi_abi");
    addCodecAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_bare_abi.zig", "tests/bare_abi_test.zig", "bare_abi");
    addCodecAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_take_abi.zig", "tests/take_abi_test.zig", "take_abi");
    addCodecAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_resp_abi.zig", "tests/resp_abi_test.zig", "resp_abi");
    addCodecAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_event_abi.zig", "tests/event_abi_test.zig", "event_abi");
    addCodecAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_consume_abi.zig", "tests/consume_abi_test.zig", "consume_abi");
    addCodecAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_call_abi.zig", "tests/call_abi_test.zig", "call_abi");
    addCodecAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_ap_info_abi.zig", "tests/ap_info_abi_test.zig", "ap_info_abi");
    addCodecAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_scan_abi.zig", "tests/scan_abi_test.zig", "scan_abi");
    addCodecAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_mac_abi.zig", "tests/mac_abi_test.zig", "mac_abi");
    addCodecAbiTest(b, test_step, target, optimize, headers, "src/fw_c6link_sta_abi.zig", "tests/sta_abi_test.zig", "sta_abi");
}

/// An ABI file that reads the RPC codec types, tested on its own.
fn addCodecAbiTest(
    b: *std.Build,
    test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    headers: Headers,
    source: []const u8,
    test_source: []const u8,
    import_name: []const u8,
) void {
    const abi = b.createModule(.{ .root_source_file = b.path(source), .target = target, .optimize = optimize });
    addHeaders(abi, headers);
    addVendorHeaders(abi, headers);
    const tests = b.createModule(.{ .root_source_file = b.path(test_source), .target = target, .optimize = optimize });
    tests.addImport(import_name, abi);
    addHeaders(tests, headers);
    addVendorHeaders(tests, headers);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = tests })).step);
}

/// An ABI file that reads the core handle types, tested on its own.
fn addHeaderAbiTest(
    b: *std.Build,
    test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    headers: Headers,
    source: []const u8,
    test_source: []const u8,
    import_name: []const u8,
) void {
    const abi = b.createModule(.{ .root_source_file = b.path(source), .target = target, .optimize = optimize });
    addHeaders(abi, headers);
    const tests = b.createModule(.{ .root_source_file = b.path(test_source), .target = target, .optimize = optimize });
    tests.addImport(import_name, abi);
    addHeaders(tests, headers);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = tests })).step);
}

fn addVendorHeaders(module: *std.Build.Module, headers: Headers) void {
    if (headers.rpc) |rpc| module.addImport("c6link_rpc_h", rpc);
}

fn addHeaders(module: *std.Build.Module, headers: Headers) void {
    module.addImport("c6link_h", headers.public);
}

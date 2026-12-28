//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for pure-Zig `ra8_rot` (root of trust, anti-rollback, encrypted
//! DFU envelope & key provisioning; no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const units = [_]struct {
    name: []const u8,
    abi_source: []const u8,
}{
    .{ .name = "rot", .abi_source = "src/rot.zig" },
    .{ .name = "antirollback", .abi_source = "src/antirollback.zig" },
    .{ .name = "enc_key", .abi_source = "src/enc_key.zig" },
    .{ .name = "dfu_decrypt", .abi_source = "src/dfu_decrypt.zig" },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_dep = b.dependency("fw_core", .{ .target = target, .optimize = optimize });
    const core_mod = core_dep.module("fw_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const psa_mod = b.dependency("fw_crypto", .{ .target = target, .optimize = optimize }).module("fw_crypto");
    const tls_mod = b.dependency("fw_tls", .{ .target = target, .optimize = optimize }).module("fw_tls");

    const test_step = b.step("test", "Run Zig ra8_rot tests");

    const rot_facade = b.addModule("ra8_rot", .{
        .root_source_file = b.path("src/ra8_rot.zig"),
        .target = target,
        .optimize = optimize,
    });

    var enc_key_mod: ?*std.Build.Module = null;
    var rot_api_mod: ?*std.Build.Module = null;
    var enc_key_api_mod: ?*std.Build.Module = null;

    inline for (units) |unit| {
        const logic = b.createModule(.{
            .root_source_file = b.path(b.fmt("src/internal/{s}.zig", .{unit.name})),
            .target = target,
            .optimize = optimize,
        });
        if (comptime std.mem.eql(u8, unit.name, "enc_key")) enc_key_mod = logic;
        if (comptime std.mem.eql(u8, unit.name, "dfu_decrypt")) logic.addImport("enc_key", enc_key_mod.?);

        const abi = b.createModule(.{
            .root_source_file = b.path(unit.abi_source),
            .target = target,
            .optimize = optimize,
        });
        abi.addImport(unit.name, logic);
        if (comptime std.mem.eql(u8, unit.name, "rot")) rot_api_mod = abi;
        if (comptime std.mem.eql(u8, unit.name, "enc_key")) enc_key_api_mod = abi;
        if (comptime std.mem.eql(u8, unit.name, "dfu_decrypt")) {
            abi.addImport("enc_key", enc_key_mod.?);
            abi.addImport("rot_api", rot_api_mod.?);
            abi.addImport("enc_key_api", enc_key_api_mod.?);
            abi.addImport("fw_tls", tls_mod);
        }
        abi.addImport("fw_core", core_mod);
        abi.addImport("ra8_hal", hal_mod);
        abi.addImport("fw_crypto", psa_mod);

        rot_facade.addImport(b.fmt("{s}_api", .{unit.name}), abi);
        rot_facade.addImport(unit.name, logic);

        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = logic })).step);
        if (comptime std.mem.eql(u8, unit.name, "dfu_decrypt")) {
            const abi_tests = b.addTest(.{ .root_module = abi });
            abi_tests.root_module.linkLibrary(core_dep.artifact("fw_core"));
            test_step.dependOn(&b.addRunArtifact(abi_tests).step);
        }
    }
}

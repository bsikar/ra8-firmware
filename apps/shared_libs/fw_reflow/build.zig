//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `apps/shared_libs/fw_reflow`, exporting:
//! - `fw_reflow_parse`: default v1 reflow archive (preserves pinned v1 HIL CRCs),
//!   or fw_layout v2 when `-Dreflow-v2-engine=true`.
//! - `fw_reflow_v2`: fw_layout-backed v2 reflow archive (RA8FW-1624).
//! - `fw_layout`: re-exported freestanding layout engine module.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const fw_layout_dep = b.dependency("fw_layout", .{
        .target = target,
        .optimize = optimize,
    });
    const fw_layout_mod = fw_layout_dep.module("fw_layout");
    _ = b.addModule("fw_layout", .{
        .root_source_file = fw_layout_dep.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const reflow_v2_engine = b.option(
        bool,
        "reflow-v2-engine",
        "Use the fw_layout v2 engine as the core reflow ABI",
    ) orelse false;

    const imgdec_dep = b.dependency("fw_imgdec", .{
        .target = target,
        .optimize = optimize,
    });

    const build_options = b.addOptions();
    build_options.addOption(bool, "reflow_v2_engine", reflow_v2_engine);
    build_options.addOption(bool, "emit_c_abi", true);
    const library_module = b.createModule(.{
        .root_source_file = b.path("src/reflow_parse.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addOptions("reflow_build_options", build_options);
    library_module.addImport("fw_layout", fw_layout_mod);

    const v2_options = b.addOptions();
    v2_options.addOption(bool, "reflow_v2_engine", true);
    v2_options.addOption(bool, "emit_c_abi", true);
    const v2_module = b.createModule(.{
        .root_source_file = b.path("src/reflow_parse.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    v2_module.addOptions("reflow_build_options", v2_options);
    v2_module.addImport("fw_layout", fw_layout_mod);

    const pure_options = b.addOptions();
    pure_options.addOption(bool, "reflow_v2_engine", reflow_v2_engine);
    pure_options.addOption(bool, "emit_c_abi", false);
    const pure_module = b.addModule("fw_reflow", .{
        .root_source_file = b.path("src/reflow_api.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    pure_module.addOptions("reflow_build_options", pure_options);
    pure_module.addImport("fw_layout", fw_layout_mod);

    const pure_v2_options = b.addOptions();
    pure_v2_options.addOption(bool, "reflow_v2_engine", true);
    pure_v2_options.addOption(bool, "emit_c_abi", false);
    const pure_v2_module = b.addModule("fw_reflow_v2", .{
        .root_source_file = b.path("src/reflow_api.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    pure_v2_module.addOptions("reflow_build_options", pure_v2_options);
    pure_v2_module.addImport("fw_layout", fw_layout_mod);

    // First-party Zig stb compatibility archives backed by fw_ttf & fw_imgdec.
    const zig_imgdec_dep = b.dependency("fw_imgdec", .{ .target = target, .optimize = optimize });
    const zig_ttf_dep = b.dependency("fw_ttf", .{ .target = target, .optimize = optimize });

    const stb_tt_opts = b.addOptions();
    stb_tt_opts.addOption(bool, "use_arena", false);
    const stb_tt_compat_mod = b.createModule(.{
        .root_source_file = zig_ttf_dep.path("src/stb_truetype_compat.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    stb_tt_compat_mod.addImport("fw_ttf", zig_ttf_dep.module("fw_ttf"));
    stb_tt_compat_mod.addOptions("stb_compat_options", stb_tt_opts);
    if (target.result.os.tag != .freestanding) stb_tt_compat_mod.link_libc = true;
    const stb_tt_lib = b.addLibrary(.{ .name = "stb_truetype", .linkage = .static, .root_module = stb_tt_compat_mod });
    stb_tt_lib.bundle_compiler_rt = target.result.os.tag != .freestanding;

    const stb_tt_arena_opts = b.addOptions();
    stb_tt_arena_opts.addOption(bool, "use_arena", true);
    const stb_tt_arena_mod = b.createModule(.{
        .root_source_file = zig_ttf_dep.path("src/stb_truetype_compat.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    stb_tt_arena_mod.addImport("fw_ttf", zig_ttf_dep.module("fw_ttf"));
    stb_tt_arena_mod.addOptions("stb_compat_options", stb_tt_arena_opts);
    const stb_tt_arena_lib = b.addLibrary(.{ .name = "stb_truetype_arena", .linkage = .static, .root_module = stb_tt_arena_mod });
    stb_tt_arena_lib.bundle_compiler_rt = target.result.os.tag != .freestanding;

    const stb_img_mod = b.createModule(.{
        .root_source_file = zig_imgdec_dep.path("src/codec/stb_image_compat.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    stb_img_mod.addImport("fw_imgdec", zig_imgdec_dep.module("codec"));
    const stb_img_lib = b.addLibrary(.{ .name = "stb_image", .linkage = .static, .root_module = stb_img_mod });
    stb_img_lib.bundle_compiler_rt = target.result.os.tag != .freestanding;
    if (target.result.os.tag != .freestanding) {
        b.installArtifact(stb_tt_lib);
        b.installArtifact(stb_tt_arena_lib);
        b.installArtifact(stb_img_lib);
    }

    const library = b.addLibrary(.{
        .name = "fw_reflow_parse",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.link_function_sections = true;
    library.link_data_sections = true;
    b.installArtifact(library);

    const v2_library = b.addLibrary(.{
        .name = "fw_reflow_v2",
        .linkage = .static,
        .root_module = v2_module,
    });
    v2_library.bundle_compiler_rt = v2_library.root_module.resolved_target.?.result.os.tag != .freestanding;
    v2_library.root_module.pic = true;
    v2_library.link_function_sections = true;
    v2_library.link_data_sections = true;
    b.installArtifact(v2_library);

    const test_step = b.step("test", "Run Zig reflow parse and fw_layout tests");
    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/reflow_parse_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_module.addImport("fw_reflow", pure_module);
    test_module.addImport("fw_ttf", zig_ttf_dep.module("fw_ttf"));
    test_module.linkLibrary(stb_tt_lib);
    test_module.addImport("ra8_stbtt_guard", imgdec_dep.module("stbtt_guard"));
    const reflow_parse_test = b.addTest(.{ .root_module = test_module });
    test_step.dependOn(&b.addRunArtifact(reflow_parse_test).step);
    test_step.dependOn(&stb_tt_arena_lib.step);
    test_step.dependOn(&stb_img_lib.step);
    test_step.dependOn(&fw_layout_dep.builder.top_level_steps.get("test").?.step);
    test_step.dependOn(&v2_library.step);

    // Freestanding Cortex-M85 compile check for the pure-Zig publication typography modules.
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const cm85_opts = b.addOptions();
    cm85_opts.addOption(bool, "reflow_v2_engine", false);
    cm85_opts.addOption(bool, "emit_c_abi", false);
    const cm85_layout_dep = b.dependency("fw_layout", .{
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const cm85_mod = b.createModule(.{
        .root_source_file = b.path("src/reflow_api.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    cm85_mod.addOptions("reflow_build_options", cm85_opts);
    cm85_mod.addImport("fw_layout", cm85_layout_dep.module("fw_layout"));
    const cm85_lib = b.addLibrary(.{
        .name = "fw_reflow_freestanding",
        .linkage = .static,
        .root_module = cm85_mod,
    });
    const freestanding_step = b.step(
        "check-freestanding",
        "Compile fw_reflow for thumb-freestanding-eabihf (cortex_m85)",
    );
    freestanding_step.dependOn(&cm85_lib.step);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `comic`, exporting the pure-Zig `fw_comic` module, the
//! static C-ABI library `libfw_comic.a`, and native Zig unit tests.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const ObjectSpec = struct {
    name: []const u8,
    src: []const u8,
};

const zig_objects = [_]ObjectSpec{
    .{ .name = "comic_abi", .src = "src/comic_abi.zig" },
    .{ .name = "comic_abi_wrapped", .src = "src/comic_abi_wrapped.zig" },
    .{ .name = "comic_abi_tiles", .src = "src/comic_abi_tiles.zig" },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const unarch_dep = b.dependency("fw_unarch", .{
        .target = target,
        .optimize = optimize,
    });
    const epub_miniz_lib = b.dependency("fw_epub", .{
        .target = target,
        .optimize = optimize,
    }).artifact("fw_epub_miniz");
    const compress_dep = if (target.result.os.tag != .freestanding)
        b.dependency("fw_compress", .{
            .target = target,
            .optimize = optimize,
        })
    else
        null;

    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const mem_mod = b.dependency("fw_mem", .{ .target = target, .optimize = optimize }).module("fw_mem");
    const imgdec_mod = b.dependency("fw_imgdec", .{ .target = target, .optimize = optimize }).module("fw_imgdec");
    const unarch_mod = unarch_dep.module("fw_unarch");
    const jof_mod = b.dependency("fw_jof", .{ .target = target, .optimize = optimize }).module("fw_jof");

    const types_mod = b.createModule(.{
        .root_source_file = b.path("src/comic_types.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_mem", .module = mem_mod },
            .{ .name = "fw_imgdec", .module = imgdec_mod },
            .{ .name = "fw_unarch", .module = unarch_mod },
            .{ .name = "fw_jof", .module = jof_mod },
        },
    });

    const comic_mod = b.addModule("fw_comic", .{
        .root_source_file = b.path("src/comic_api.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .imports = &.{
            .{ .name = "comic_types", .module = types_mod },
        },
    });

    const library_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    for (zig_objects) |spec| {
        const obj_mod = b.createModule(.{
            .root_source_file = b.path(spec.src),
            .target = target,
            .optimize = optimize,
            .pic = true,
        });
        obj_mod.addImport("comic_types", types_mod);
        const obj = b.addObject(.{
            .name = spec.name,
            .root_module = obj_mod,
        });
        obj.link_function_sections = true;
        obj.link_data_sections = true;
        library_module.addObject(obj);
    }

    const library = b.addLibrary(.{
        .name = "fw_comic",
        .linkage = .static,
        .root_module = library_module,
    });
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const test_step = b.step("test", "Build comic static library and run pure-Zig tests");
    test_step.dependOn(&library.step);

    if (compress_dep) |cdep| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path("tests/comic_zig_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        test_mod.addImport("comic_types", types_mod);
        test_mod.addImport("fw_comic", comic_mod);
        test_mod.linkLibrary(library);
        test_mod.linkLibrary(epub_miniz_lib);
        test_mod.linkLibrary(cdep.artifact("miniz_archive"));
        test_mod.linkLibrary(unarch_dep.artifact("unarch_tar"));
        test_mod.linkLibrary(unarch_dep.artifact("unarch_io"));

        const zig_tests = b.addTest(.{
            .name = "comic_zig_tests",
            .root_module = test_mod,
        });
        const run_zig_tests = b.addRunArtifact(zig_tests);
        test_step.dependOn(&run_zig_tests.step);

        const core_lib = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).artifact("fw_core_zig");
        const imgdec_dep = b.dependency("fw_imgdec", .{ .target = target, .optimize = optimize });
        const imgdec_lib = imgdec_dep.artifact("fw_imgdec");
        const imgdec_stb_lib = imgdec_dep.artifact("fw_imgdec_stb");
        const mem_lib = b.dependency("fw_mem", .{ .target = target, .optimize = optimize }).artifact("fw_mem");
        const unarch_fx_mod = b.createModule(.{
            .root_source_file = b.path("../fw_unarch/tests/unarch_xz_fixture.zig"),
            .target = target,
            .optimize = optimize,
        });
        const unarch_fx_obj = b.addObject(.{ .name = "unarch_xz_fixture", .root_module = unarch_fx_mod });
        const hal_wf = b.addWriteFiles();
        const hal_stub_zig = hal_wf.add("hal_stubs.zig",
            \\pub export fn ra8_dwt_cyccnt_read() callconv(.c) u32 {
            \\    return 0;
            \\}
            \\pub export fn ra8_exception_set_persist_hook(_: ?*const anyopaque) callconv(.c) void {}
            \\
        );
        const hal_stub_obj = b.addObject(.{
            .name = "comic_test_hal_stubs",
            .root_module = b.createModule(.{
                .root_source_file = hal_stub_zig,
                .target = target,
                .optimize = optimize,
            }),
        });

        for ([_][]const u8{
            "tests/rar5_test.zig",
            "tests/rar5_mcdc_test.zig",
            "tests/rar5_archive_test.zig",
            "tests/rar_test.zig",
            "tests/comic_test.zig",
            "tests/comic_cbt_test.zig",
        }) |suite_path| {
            const smod = b.createModule(.{
                .root_source_file = b.path(suite_path),
                .target = target,
                .optimize = optimize,
                .link_libc = true,
            });
            smod.addImport("fw_comic", comic_mod);
            smod.addImport("fw_core", core_mod);
            smod.addImport("fw_imgdec", imgdec_mod);
            smod.addObject(unarch_fx_obj);
            smod.addObject(hal_stub_obj);
            smod.linkLibrary(epub_miniz_lib);
            smod.linkLibrary(cdep.artifact("miniz_archive"));
            smod.linkLibrary(imgdec_lib);
            smod.linkLibrary(imgdec_stb_lib);
            smod.linkLibrary(mem_lib);
            smod.linkLibrary(unarch_dep.artifact("unarch_tar"));
            smod.linkLibrary(unarch_dep.artifact("unarch_io"));
            smod.linkLibrary(unarch_dep.artifact("unarch_gzip"));
            smod.linkLibrary(unarch_dep.artifact("unarch_xz"));
            smod.linkLibrary(unarch_dep.artifact("unarch_xz_pool"));
            smod.linkLibrary(core_lib);

            const stest = b.addTest(.{ .root_module = smod });
            test_step.dependOn(&b.addRunArtifact(stest).step);
        }
    }
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Special wireless (c6link, BLE NimBLE, Wi-Fi) and C++ (XML shims, TFLM)
//! host unit-test targets.
//!
//! Mirrors `tests/cmake/tests_c6link.cmake`, `tests/cmake/tests_wifi.cmake`,
//! `tests/cmake/tests_xml.cmake`, and the C++ TFLM targets of
//! `tests/cmake/tests_npu.cmake`.

const std = @import("std");
const fs_glob = @import("fs_glob.zig");
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

const tflm_lean_sources = [_][]const u8{
    "tensorflow/compiler/mlir/lite/core/api/error_reporter.cc",
    "tensorflow/compiler/mlir/lite/schema/schema_utils.cc",
    "tensorflow/lite/core/api/flatbuffer_conversions.cc",
    "tensorflow/lite/core/api/tensor_utils.cc",
    "tensorflow/lite/core/c/common.cc",
    "tensorflow/lite/kernels/internal/common.cc",
    "tensorflow/lite/kernels/internal/portable_tensor_utils.cc",
    "tensorflow/lite/kernels/internal/quantization_util.cc",
    "tensorflow/lite/kernels/internal/reference/portable_tensor_utils.cc",
    "tensorflow/lite/kernels/internal/runtime_shape.cc",
    "tensorflow/lite/kernels/internal/tensor_ctypes.cc",
    "tensorflow/lite/kernels/internal/tensor_utils.cc",
    "tensorflow/lite/kernels/kernel_util.cc",
    "tensorflow/lite/micro/arena_allocator/non_persistent_arena_buffer_allocator.cc",
    "tensorflow/lite/micro/arena_allocator/persistent_arena_buffer_allocator.cc",
    "tensorflow/lite/micro/arena_allocator/recording_single_arena_buffer_allocator.cc",
    "tensorflow/lite/micro/arena_allocator/single_arena_buffer_allocator.cc",
    "tensorflow/lite/micro/debug_log.cc",
    "tensorflow/lite/micro/flatbuffer_utils.cc",
    "tensorflow/lite/micro/hexdump.cc",
    "tensorflow/lite/micro/kernels/add.cc",
    "tensorflow/lite/micro/kernels/add_common.cc",
    "tensorflow/lite/micro/kernels/conv.cc",
    "tensorflow/lite/micro/kernels/conv_common.cc",
    "tensorflow/lite/micro/kernels/depthwise_conv.cc",
    "tensorflow/lite/micro/kernels/depthwise_conv_common.cc",
    "tensorflow/lite/micro/kernels/fully_connected.cc",
    "tensorflow/lite/micro/kernels/fully_connected_common.cc",
    "tensorflow/lite/micro/kernels/kernel_util.cc",
    "tensorflow/lite/micro/kernels/micro_tensor_utils.cc",
    "tensorflow/lite/micro/kernels/mul.cc",
    "tensorflow/lite/micro/kernels/mul_common.cc",
    "tensorflow/lite/micro/kernels/pooling.cc",
    "tensorflow/lite/micro/kernels/pooling_common.cc",
    "tensorflow/lite/micro/kernels/reshape.cc",
    "tensorflow/lite/micro/kernels/reshape_common.cc",
    "tensorflow/lite/micro/kernels/softmax.cc",
    "tensorflow/lite/micro/kernels/softmax_common.cc",
    "tensorflow/lite/micro/memory_helpers.cc",
    "tensorflow/lite/micro/memory_planner/greedy_memory_planner.cc",
    "tensorflow/lite/micro/memory_planner/linear_memory_planner.cc",
    "tensorflow/lite/micro/memory_planner/non_persistent_buffer_planner_shim.cc",
    "tensorflow/lite/micro/micro_allocation_info.cc",
    "tensorflow/lite/micro/micro_allocator.cc",
    "tensorflow/lite/micro/micro_context.cc",
    "tensorflow/lite/micro/micro_interpreter.cc",
    "tensorflow/lite/micro/micro_interpreter_context.cc",
    "tensorflow/lite/micro/micro_interpreter_graph.cc",
    "tensorflow/lite/micro/micro_log.cc",
    "tensorflow/lite/micro/micro_op_resolver.cc",
    "tensorflow/lite/micro/micro_profiler.cc",
    "tensorflow/lite/micro/micro_resource_variable.cc",
    "tensorflow/lite/micro/micro_time.cc",
    "tensorflow/lite/micro/micro_utils.cc",
    "tensorflow/lite/micro/recording_micro_allocator.cc",
    "tensorflow/lite/micro/system_setup.cc",
    "tensorflow/lite/micro/tflite_bridge/flatbuffer_conversions_bridge.cc",
    "tensorflow/lite/micro/tflite_bridge/micro_error_reporter.cc",
};

pub fn wireWirelessAndCxx(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;
    count += wireC6linkAndWifi(b, ctx);
    count += wireXmlCxx(b, ctx);
    count += wireReflowV2Cxx(b, ctx);
    count += wireTflmCxx(b, ctx);
    return count;
}

fn addC6linkIncludes(b: *std.Build, mod: *std.Build.Module, ctx: special.SpecialContext) void {
    paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);
    mod.addIncludePath(b.path("../libs/ra8_c6link/inc"));
    mod.addIncludePath(b.path("../libs/ra8_c6link/src"));
    mod.addIncludePath(ctx.bundle.protobuf_c.path("."));
}

fn addC6linkCSources(b: *std.Build, mod: *std.Build.Module) void {
    const files = fs_glob.globBySuffix(b, "../libs/ra8_c6link/src", ".c", false, &.{});
    if (files.len == 0) return;
    mod.addCSourceFiles(.{
        .root = b.path("../libs/ra8_c6link/src"),
        .files = files,
        .flags = &paths.special_test_c_flags,
    });
}

fn wireC6linkAndWifi(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;
    const f = &paths.special_test_c_flags;

    if (special.matchesAnySuite(ctx.suite, ctx.filter, "test_ra8_c6link_wire", &.{ "wireless", "c6link" })) {
        const mod = b.createModule(.{ .target = ctx.target, .optimize = ctx.c_optimize, .link_libc = true, .sanitize_c = .off });
        addC6linkIncludes(b, mod, ctx);
        addC6linkCSources(b, mod);
        mod.addCSourceFile(.{ .file = b.path("wireless/src/test_ra8_c6link_wire.c"), .flags = f });
        const exe = b.addExecutable(.{ .name = "test_ra8_c6link_wire", .root_module = mod });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "c6link", "test_ra8_c6link_wire");
        count += 1;
    }

    if (special.matchesAnySuite(ctx.suite, ctx.filter, "test_ra8_c6link", &.{ "wireless", "c6link" })) {
        const mod = b.createModule(.{ .target = ctx.target, .optimize = ctx.c_optimize, .link_libc = true, .sanitize_c = .off });
        addC6linkIncludes(b, mod, ctx);
        mod.addIncludePath(b.path("wireless/inc"));
        addC6linkCSources(b, mod);
        mod.addCSourceFiles(.{
            .root = b.path("."),
            .files = &.{
                "wireless/src/test_ra8_c6link.c",
                "wireless/src/test_ra8_c6link_session.c",
                "wireless/src/test_ra8_c6link_transport.c",
                "support/src/ra8_c6link_model_test.c",
                "mocks/src/ra8_c6_model.c",
            },
            .flags = f,
        });
        const exe = b.addExecutable(.{ .name = "test_ra8_c6link", .root_module = mod });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "c6link", "test_ra8_c6link");
        count += 1;
    }

    if (special.matchesAnySuite(ctx.suite, ctx.filter, "test_ra8_ble_c6link", &.{ "wireless", "c6link" })) {
        const mod = b.createModule(.{ .target = ctx.target, .optimize = ctx.c_optimize, .link_libc = true, .sanitize_c = .off });
        addC6linkIncludes(b, mod, ctx);
        mod.addIncludePath(b.path("../port/nimble/inc"));
        addC6linkCSources(b, mod);
        mod.addCSourceFiles(.{
            .root = b.path("."),
            .files = &.{
                "wireless/src/test_ra8_ble_c6link.c",
                "../port/nimble/src/ble_hci_c6link.c",
                "support/src/ra8_c6link_model_test.c",
                "mocks/src/ra8_c6_model.c",
            },
            .flags = f,
        });
        const exe = b.addExecutable(.{ .name = "test_ra8_ble_c6link", .root_module = mod });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "c6link", "test_ra8_ble_c6link");
        count += 1;
    }

    if (special.matchesAnySuite(ctx.suite, ctx.filter, "test_app_c6_ble_hci", &.{ "wireless", "c6link" })) {
        const mod = b.createModule(.{ .target = ctx.target, .optimize = ctx.c_optimize, .link_libc = true, .sanitize_c = .off });
        addC6linkIncludes(b, mod, ctx);
        mod.addIncludePath(b.path("../port/nimble/inc"));
        mod.addIncludePath(b.path("../examples/ek_ra8d2/hw_validated/c6/c6_ble_hci/inc"));
        addC6linkCSources(b, mod);
        mod.addCSourceFiles(.{
            .root = b.path("."),
            .files = &.{
                "wireless/src/test_app_c6_ble_hci.c",
                "../examples/ek_ra8d2/hw_validated/c6/c6_ble_hci/src/c6_ble_core.c",
                "../port/nimble/src/ble_hci_c6link.c",
                "support/src/ra8_c6link_model_test.c",
                "mocks/src/ra8_c6_model.c",
            },
            .flags = f,
        });
        const exe = b.addExecutable(.{ .name = "test_app_c6_ble_hci", .root_module = mod });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "c6link", "test_app_c6_ble_hci");
        count += 1;
    }

    if (special.matchesAnySuite(ctx.suite, ctx.filter, "test_app_c6_ble_nimble", &.{ "wireless", "c6link" })) {
        if (b.lazyDependency("nimble", .{})) |nimble| {
            const nimble_lib = buildNimbleHostLib(b, ctx.target, ctx.c_optimize, nimble);
            const mod = b.createModule(.{ .target = ctx.target, .optimize = ctx.c_optimize, .link_libc = true, .sanitize_c = .off });
            addC6linkIncludes(b, mod, ctx);
            mod.addIncludePath(b.path("../examples/ek_ra8d2/hw_validated/c6/c6_ble_nimble/inc"));
            addNimbleIncludes(b, mod, nimble);
            addC6linkCSources(b, mod);
            mod.addCSourceFiles(.{
                .root = b.path("."),
                .files = &.{
                    "wireless/src/test_app_c6_ble_nimble.c",
                    "wireless/src/nimble_npl_host.c",
                    "../examples/ek_ra8d2/hw_validated/c6/c6_ble_nimble/src/c6_ble_nimble_core.c",
                    "../port/nimble/src/ble_hci_ra8_ble.c",
                    "../port/nimble/src/ble_hci_c6link.c",
                    "../port/nimble/src/nimble_port_alloc.c",
                    "support/src/ra8_c6link_model_test.c",
                    "mocks/src/ra8_c6_model.c",
                },
                .flags = f,
            });
            const exe = b.addExecutable(.{ .name = "test_app_c6_ble_nimble", .root_module = mod });
            exe.root_module.linkLibrary(nimble_lib);
            ctx.bundle.attach(exe, ctx.target);
            ctx.build_step.dependOn(&exe.step);
            ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
            special.recordTest(b, ctx.manifest, "c6link", "test_app_c6_ble_nimble");
            count += 1;
        }
    }

    if (special.matchesAnySuite(ctx.suite, ctx.filter, "test_ra8_wifi_c6link", &.{ "wireless", "wifi" })) {
        const mod = b.createModule(.{ .target = ctx.target, .optimize = ctx.c_optimize, .link_libc = true, .sanitize_c = .off });
        addC6linkIncludes(b, mod, ctx);
        addC6linkCSources(b, mod);
        mod.addCSourceFiles(.{
            .root = b.path("."),
            .files = &.{
                "wireless/src/test_ra8_wifi_c6link.c",
                "mocks/src/ra8_c6_model.c",
            },
            .flags = f,
        });
        const exe = b.addExecutable(.{ .name = "test_ra8_wifi_c6link", .root_module = mod });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "wifi", "test_ra8_wifi_c6link");
        count += 1;
    }

    if (special.matchesAnySuite(ctx.suite, ctx.filter, "test_app_wifi_hal_join", &.{ "wireless", "wifi", "mocks" })) {
        const app_dir = "../examples/ek_ra8d2/hw_validated/c6/wifi_hal_join";
        const mod = b.createModule(.{ .target = ctx.target, .optimize = ctx.c_optimize, .link_libc = true, .sanitize_c = .off });
        paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);
        mod.addIncludePath(b.path(b.fmt("{s}/inc", .{app_dir})));
        mod.addCSourceFiles(.{
            .root = b.path("."),
            .files = &.{
                "mocks/src/test_app_wifi_hal_join.c",
                b.fmt("{s}/src/wifi_hal_core.c", .{app_dir}),
            },
            .flags = f,
        });
        const exe = b.addExecutable(.{ .name = "test_app_wifi_hal_join", .root_module = mod });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "wifi", "test_app_wifi_hal_join");
        count += 1;
    }

    return count;
}

fn wireXmlCxx(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;

    const xml_targets = [_]struct {
        name: []const u8,
        srcs: []const []const u8,
        extra_incs: []const []const u8,
    }{
        .{
            .name = "test_epub_xml_shim",
            .srcs = &.{"../apps/shared_libs/epub/tests/src/test_epub_xml_shim.cpp"},
            .extra_incs = &.{},
        },
        .{
            .name = "test_epub_xml_shim_cov2",
            .srcs = &.{"../apps/shared_libs/epub/tests/src/test_epub_xml_shim_cov2.cpp"},
            .extra_incs = &.{},
        },
        .{
            .name = "test_ra8_rabook_xml_shim",
            .srcs = &.{
                "../apps/shared_libs/xml/tests/src/test_ra8_rabook_xml_shim.cpp",
                "../apps/shared_libs/xml/tests/src/test_ra8_rabook_xml_shim_limits.cpp",
            },
            .extra_incs = &.{
                "../apps/shared_libs/xml/tests/inc",
                "../apps/shared_libs/rabook_compile/src",
            },
        },
    };

    for (xml_targets) |t| {
        if (!special.matchesAnySuite(ctx.suite, ctx.filter, t.name, &.{ "xml_cpp", "apps" })) continue;
        const mod = b.createModule(.{
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .link_libcpp = true,
            .sanitize_c = .off,
        });
        paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);
        for (t.extra_incs) |inc| mod.addIncludePath(b.path(inc));
        for (t.srcs) |src| mod.addCSourceFile(.{ .file = b.path(src), .flags = &paths.unit_test_cxx_flags });
        const exe = b.addExecutable(.{ .name = t.name, .root_module = mod });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "xml_cpp", t.name);
        count += 1;
    }

    return count;
}

fn wireTflmCxx(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;
    const want_ops = special.matchesAnySuite(ctx.suite, ctx.filter, "test_ra8_tflm_op_subset", &.{ "tflm", "npu", "misc" });
    const want_interp = special.matchesAnySuite(ctx.suite, ctx.filter, "test_ra8_tflm_interpreter", &.{ "tflm", "npu", "misc" });
    if (!(want_ops or want_interp)) return 0;

    const tflm = b.lazyDependency("tflite_micro", .{}) orelse return 0;
    const flatb = b.lazyDependency("flatbuffers", .{}) orelse return 0;
    const gemmlowp = b.lazyDependency("gemmlowp", .{}) orelse return 0;
    const ruy = b.lazyDependency("ruy", .{}) orelse return 0;

    const tflm_lib = buildTflmLib(b, ctx.target, ctx.c_optimize, tflm, flatb, gemmlowp, ruy);
    const flags = &[_][]const u8{
        "-std=c++17",
        "-DRA8_OFF_TARGET",
        "-DUNIT_TEST",
        "-DTF_LITE_STATIC_MEMORY",
        "-Wall",
        "-Wextra",
        "-Werror",
        "-fno-rtti",
        "-fno-exceptions",
    };

    const cases = [_]struct { want: bool, name: []const u8, src: []const u8 }{
        .{ .want = want_ops, .name = "test_ra8_tflm_op_subset", .src = "misc/src/test_ra8_tflm_op_subset.cc" },
        .{ .want = want_interp, .name = "test_ra8_tflm_interpreter", .src = "misc/src/test_ra8_tflm_interpreter.cc" },
    };
    for (cases) |c| {
        if (!c.want) continue;
        const mod = b.createModule(.{
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .link_libcpp = true,
            .sanitize_c = .off,
        });
        for (paths.test_shared_include_dirs) |dir| mod.addIncludePath(b.path(dir));
        mod.addIncludePath(b.path("../libs/ra8_core/inc"));
        mod.addIncludePath(b.path("../soc/ra8/inc"));
        mod.addIncludePath(b.path("../libs/ra8_hal/inc"));
        mod.addSystemIncludePath(tflm.path("."));
        mod.addSystemIncludePath(flatb.path("include"));
        mod.addSystemIncludePath(gemmlowp.path("."));
        mod.addSystemIncludePath(ruy.path("."));
        mod.addCSourceFile(.{ .file = b.path(c.src), .flags = flags });
        mod.addCSourceFile(.{ .file = b.path("../libs/ra8_hal/src/ra8_ethosu_kernel.cc"), .flags = flags });
        const exe = b.addExecutable(.{ .name = c.name, .root_module = mod });
        exe.root_module.linkLibrary(tflm_lib);
        exe.root_module.linkSystemLibrary("m", .{});
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "tflm", c.name);
        count += 1;
    }

    return count;
}

fn addNimbleIncludes(b: *std.Build, mod: *std.Build.Module, nimble: *std.Build.Dependency) void {
    mod.addSystemIncludePath(b.path("wireless/inc/nimble_host"));
    mod.addSystemIncludePath(b.path("../port/nimble/inc"));
    const subs = [_][]const u8{
        "nimble/include",
        "nimble/host/include",
        "nimble/host/services/bas/include",
        "nimble/host/services/dis/include",
        "nimble/host/services/gap/include",
        "nimble/host/services/gatt/include",
        "nimble/host/store/config/include",
        "nimble/host/util/include",
        "nimble/transport/include",
        "porting/nimble/include",
    };
    for (subs) |sub| mod.addSystemIncludePath(nimble.path(sub));
}

fn buildNimbleHostLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    nimble: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    addNimbleIncludes(b, mod, nimble);
    mod.addSystemIncludePath(nimble.path("nimble/host/src"));
    mod.addSystemIncludePath(nimble.path("nimble/host/store/config/src"));

    const flags = &[_][]const u8{
        "-std=gnu23",
        "-DRA8_OFF_TARGET",
        "-DUNIT_TEST",
        "-w",
        "-include",
        "../port/nimble/inc/nimble_port_alloc.h",
    };
    const host_files = fs_glob.globDepBySuffix(
        b,
        nimble,
        "nimble/host/src",
        "",
        ".c",
        &.{"ble_gatts_lcl.c"},
    );
    mod.addCSourceFiles(.{
        .root = nimble.path("nimble/host/src"),
        .files = host_files,
        .flags = flags,
    });
    const extra_files = [_][]const u8{
        "nimble/host/util/src/addr.c",
        "nimble/host/services/bas/src/ble_svc_bas.c",
        "nimble/host/services/dis/src/ble_svc_dis.c",
        "nimble/host/services/gap/src/ble_svc_gap.c",
        "nimble/host/services/gatt/src/ble_svc_gatt.c",
        "nimble/host/store/config/src/ble_store_config.c",
        "nimble/host/store/config/src/ble_store_config_conf.c",
        "nimble/transport/src/monitor.c",
        "nimble/transport/src/transport.c",
        "porting/nimble/src/endian.c",
        "porting/nimble/src/mem.c",
        "porting/nimble/src/nimble_port.c",
        "porting/nimble/src/os_mbuf.c",
        "porting/nimble/src/os_mempool.c",
        "porting/nimble/src/os_msys.c",
    };
    mod.addCSourceFiles(.{
        .root = nimble.path("."),
        .files = &extra_files,
        .flags = flags,
    });
    return b.addLibrary(.{ .name = "nimble_host_test", .linkage = .static, .root_module = mod });
}

fn buildTflmLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    tflm: *std.Build.Dependency,
    flatb: *std.Build.Dependency,
    gemmlowp: *std.Build.Dependency,
    ruy: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .link_libcpp = true,
        .sanitize_c = .off,
    });
    mod.addSystemIncludePath(tflm.path("."));
    mod.addSystemIncludePath(flatb.path("include"));
    mod.addSystemIncludePath(gemmlowp.path("."));
    mod.addSystemIncludePath(ruy.path("."));
    mod.addCSourceFiles(.{
        .root = tflm.path("."),
        .files = &tflm_lean_sources,
        .flags = &.{
            "-std=c++17",
            "-DTF_LITE_STATIC_MEMORY",
            "-w",
            "-fno-rtti",
            "-fno-exceptions",
            "-fno-threadsafe-statics",
            "-fno-strict-aliasing",
        },
    });
    return b.addLibrary(.{ .name = "tflm_host", .linkage = .static, .root_module = mod });
}


fn buildGumboAndLitehtml(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) struct { gumbo: *std.Build.Step.Compile, litehtml: *std.Build.Step.Compile } {
    const g_mod = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true, .sanitize_c = .off });
    g_mod.addIncludePath(b.path("../apps/shared_libs/third_party/litehtml/src/gumbo/include/gumbo"));
    g_mod.addSystemIncludePath(b.path("../apps/shared_libs/third_party/litehtml/src/gumbo/include"));
    const g_files = fs_glob.globBySuffix(b, "../apps/shared_libs/third_party/litehtml/src/gumbo", ".c", false, &.{});
    g_mod.addCSourceFiles(.{
        .root = b.path("../apps/shared_libs/third_party/litehtml/src/gumbo"),
        .files = g_files,
        .flags = &.{"-std=c99"},
    });
    const gumbo = b.addLibrary(.{ .name = "gumbo", .linkage = .static, .root_module = g_mod });

    const lh_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .link_libcpp = true,
        .sanitize_c = .off,
    });
    lh_mod.addIncludePath(b.path("../apps/shared_libs/third_party/litehtml/include/litehtml"));
    lh_mod.addSystemIncludePath(b.path("../apps/shared_libs/third_party/litehtml/src"));
    lh_mod.addSystemIncludePath(b.path("../apps/shared_libs/third_party/litehtml/include"));
    lh_mod.addSystemIncludePath(b.path("../apps/shared_libs/third_party/litehtml/src/gumbo/include"));
    const lh_files = fs_glob.globBySuffix(b, "../apps/shared_libs/third_party/litehtml/src", ".cpp", false, &.{});
    lh_mod.addCSourceFiles(.{
        .root = b.path("../apps/shared_libs/third_party/litehtml/src"),
        .files = lh_files,
        .flags = &.{ "-std=c++17", "-Wall", "-Wextra", "-Wpedantic", "-Wfloat-conversion", "-Wno-deprecated-declarations" },
    });
    const litehtml = b.addLibrary(.{ .name = "litehtml", .linkage = .static, .root_module = lh_mod });
    return .{ .gumbo = gumbo, .litehtml = litehtml };
}

fn wireReflowV2Cxx(b: *std.Build, ctx: special.SpecialContext) usize {
    if (!ctx.reflow_litehtml) return 0;
    if (!special.matchesAnySuite(ctx.suite, ctx.filter, "test_reflow_v2", &.{ "xml_cpp", "apps" })) return 0;

    const libs = buildGumboAndLitehtml(b, ctx.target, ctx.c_optimize);
    const mod = b.createModule(.{
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
        .link_libcpp = true,
        .sanitize_c = .off,
    });
    paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);
    mod.addIncludePath(b.path("../libs/ra8_core/inc"));
    mod.addIncludePath(b.path("../apps/shared_libs/reflow/inc"));
    mod.addIncludePath(b.path("../libs/ra8_mem/inc"));
    mod.addIncludePath(b.path("../apps/shared_libs/third_party/stb"));
    mod.addIncludePath(b.path("mocks/inc"));
    mod.addSystemIncludePath(b.path("../apps/shared_libs/third_party/litehtml/src"));
    mod.addSystemIncludePath(b.path("../apps/shared_libs/third_party/litehtml/include"));
    mod.addSystemIncludePath(b.path("../apps/shared_libs/third_party/litehtml/src/gumbo/include"));
    mod.addCSourceFiles(.{
        .root = b.path("../apps/shared_libs/reflow"),
        .files = &.{ "v2/src/reflow_v2.cpp", "tests/src/test_reflow_v2.cpp" },
        .flags = &.{ "-std=c++17", "-DRA8_OFF_TARGET", "-DUNIT_TEST", "-Wall", "-Wextra" },
    });
    const exe = b.addExecutable(.{ .name = "test_reflow_v2", .root_module = mod });
    exe.root_module.linkLibrary(libs.litehtml);
    exe.root_module.linkLibrary(libs.gumbo);
    ctx.bundle.attach(exe, ctx.target);
    ctx.build_step.dependOn(&exe.step);
    ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
    special.recordTest(b, ctx.manifest, "apps", "test_reflow_v2");
    return 1;
}

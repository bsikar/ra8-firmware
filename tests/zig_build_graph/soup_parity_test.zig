//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Parity tests holding the Zig build-graph SOUP middleware definitions,
//! warning flags, ccache launcher rules, and RA8D2/RA8P1/RA8E1/RA4T1
//! toolchain flag sets against the authoritative `cmake/*.cmake` files
//! (RA8FW-1470..1477, RA8FW-1479).

const std = @import("std");
const graph = @import("build_graph");
const mw = graph.middleware;
const arm_flags = graph.arm_flags;
const device = graph.device;
const cross_build = graph.cross_build;
const app_local = graph.app_local;
const cpu1_tx = graph.cross_image;

const cmake_threadx = @embedFile("cmake_threadx");
const cmake_threadx_ns = @embedFile("cmake_threadx_ns");
const cmake_netxduo = @embedFile("cmake_netxduo");
const cmake_usbx = @embedFile("cmake_usbx");
const cmake_levelx = @embedFile("cmake_levelx");
const cmake_levelx_standalone = @embedFile("cmake_levelx_standalone");
const cmake_nimble = @embedFile("cmake_nimble");
const cmake_mbedtls = @embedFile("cmake_mbedtls");
const cmake_tf_psa_crypto = @embedFile("cmake_tf_psa_crypto");
const cmake_tflite_micro = @embedFile("cmake_tflite_micro");
const cmake_tflite_micro_sources = @embedFile("cmake_tflite_micro_sources");
const cmake_esp_hosted = @embedFile("cmake_esp_hosted");
const cmake_ra8_warnings = @embedFile("cmake_ra8_warnings");
const cmake_ccache = @embedFile("cmake_ccache");
const cmake_tc_ra8d2 = @embedFile("cmake_toolchain_ra8d2");
const cmake_tc_ra8p1 = @embedFile("cmake_toolchain_ra8p1");
const cmake_tc_ra8e1 = @embedFile("cmake_toolchain_ra8e1");
const cmake_tc_ra4t1 = @embedFile("cmake_toolchain_ra4t1");

fn containsStr(haystack: []const []const u8, needle: []const u8) bool {
    for (haystack) |item| {
        if (std.mem.eql(u8, item, needle)) return true;
    }
    return false;
}

fn containsZigSrc(haystack: anytype, needle: []const u8) bool {
    for (haystack) |item| {
        if (std.mem.eql(u8, item.path, needle)) return true;
    }
    return false;
}

test "RA8FW-1470: threadx and threadx_ns match cmake/threadx*.cmake project sources and includes" {
    _ = cpu1_tx;
    try std.testing.expect(std.mem.indexOf(u8, cmake_threadx, "fw_os_threadx.c") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_threadx_ns, "fw_os_threadx.c") != null);
    try std.testing.expect(containsZigSrc(mw.threadx.zig_sources, "port/threadx/src/fw_os_threadx.zig"));
    try std.testing.expect(containsZigSrc(mw.threadx_ns.zig_sources, "port/threadx/src/fw_os_threadx.zig"));
    try std.testing.expect(containsStr(mw.threadx.public_include_dirs, "libs/if/inc"));
    try std.testing.expect(containsStr(mw.threadx_ns.public_include_dirs, "libs/if/inc"));
    try std.testing.expect(containsStr(mw.threadx.public_defines, "-DTX_INCLUDE_USER_DEFINE_FILE"));
    try std.testing.expect(containsStr(mw.threadx_ns.public_defines, "-DRA8_THREADX_NON_SECURE"));
}

test "RA8FW-1471: netxduo matches cmake/netxduo.cmake core-only compile and nx_secure inc posture" {
    try std.testing.expect(std.mem.indexOf(u8, cmake_netxduo, "nx_secure/inc") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_netxduo, "crypto_libraries/inc") != null);
    try std.testing.expect(containsStr(mw.netxduo.soup_c_dirs, "pkg:netxduo/common/src"));
    try std.testing.expect(!containsStr(mw.netxduo.soup_c_dirs, "pkg:netxduo/nx_secure/src"));
    try std.testing.expect(!containsStr(mw.netxduo.soup_c_dirs, "pkg:netxduo/crypto_libraries/src"));
    try std.testing.expect(containsStr(mw.netxduo.public_system_include_dirs, "pkg:netxduo/nx_secure/inc"));
    try std.testing.expect(containsStr(mw.netxduo.public_system_include_dirs, "pkg:netxduo/crypto_libraries/inc"));
    try std.testing.expect(containsStr(mw.netxduo.app_sources, "port/netxduo/src/nx_ether_driver_ra8_eth.zig"));
}

test "RA8FW-1472: usbx matches cmake/usbx.cmake defines, device classes, and host-stack exclusions" {
    try std.testing.expect(std.mem.indexOf(u8, cmake_usbx, "UX_DEVICE_SIDE_ONLY") != null);
    try std.testing.expect(containsStr(mw.usbx.public_defines, "-DUX_DEVICE_SIDE_ONLY"));
    try std.testing.expect(containsStr(mw.usbx.public_defines, "-DUX_MAX_SLAVE_LUN=2"));
    try std.testing.expect(containsStr(mw.usbx.public_defines, "-DUX_SLAVE_REQUEST_DATA_MAX_LENGTH=4096"));
    try std.testing.expectEqual(@as(usize, 2), mw.usbx.app_sources.len);
    try std.testing.expect(containsStr(mw.usbx.app_sources, "port/usbx/src/ux_device_class_storage_inquiry.zig"));
}

test "RA8FW-1473: levelx and levelx_standalone match cmake/levelx*.cmake" {
    try std.testing.expect(std.mem.indexOf(u8, cmake_levelx, "lx_nor_flash_simulator") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_levelx_standalone, "LX_STANDALONE_ENABLE") != null);
    try std.testing.expect(containsStr(mw.levelx.requires, "threadx"));
    try std.testing.expectEqual(@as(usize, 0), mw.levelx_standalone.requires.len);
    try std.testing.expect(containsStr(mw.levelx_standalone.public_defines, "-DLX_STANDALONE_ENABLE"));
    try std.testing.expectEqual(@as(usize, 0), mw.levelx.public_defines.len);
    try std.testing.expect(containsZigSrc(mw.levelx.zig_sources, "port/levelx/src/lx_nor_driver_ra8_xspi.zig"));
}

test "RA8FW-1474: nimble matches cmake/nimble.cmake defines, flags, force-include, and exclusions" {
    try std.testing.expect(std.mem.indexOf(u8, cmake_nimble, "ble_gatts_lcl") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_nimble, "-fshort-enums") != null);
    try std.testing.expect(containsStr(mw.nimble.public_defines, "-DRA8_TARGET_BUILD"));
    try std.testing.expect(containsStr(mw.nimble.soup_compile_options, "-fshort-enums"));
    try std.testing.expect(containsStr(mw.nimble.soup_compile_options, "-ffreestanding"));
    try std.testing.expect(containsStr(mw.nimble.soup_compile_options, "-DNDEBUG"));
    try std.testing.expect(containsStr(mw.nimble.soup_force_includes, "port/nimble/inc/nimble_port_alloc.h"));
    try std.testing.expectEqual(@as(usize, 0), mw.nimble.app_sources.len);
    try std.testing.expectEqual(@as(usize, 3), mw.nimble.zig_sources.len);
}

test "RA8FW-1475: mbedtls and tf_psa_crypto helper match cmake/mbedtls.cmake and tf_psa_crypto.cmake" {
    try std.testing.expect(std.mem.indexOf(u8, cmake_mbedtls, "MBEDTLS_CONFIG_FILE") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_tf_psa_crypto, "MBEDTLS_MEMORY_BUFFER_ALLOC_C") != null);
    try std.testing.expect(containsStr(mw.mbedtls.public_defines, "-DMBEDTLS_CONFIG_FILE=<mbedtls_config.h>"));
    try std.testing.expect(containsStr(mw.mbedtls.public_defines, "-DTF_PSA_CRYPTO_CONFIG_FILE=<tf_psa_crypto_config.h>"));

    const no_p256 = app_local.tfPsaCryptoLibrary("tfpsa_sb", "tf_psa_crypto_config_sb.h", &.{"inc_sb"}, false);
    try std.testing.expectEqual(@as(usize, 5), no_p256.source_dirs.len);
    try std.testing.expect(containsStr(no_p256.defines, "-DMBEDTLS_MEMORY_BUFFER_ALLOC_C"));
    try std.testing.expect(containsStr(no_p256.compile_options, "-fno-strict-aliasing"));

    const with_p256 = app_local.tfPsaCryptoLibrary("tfpsa_dfu", "tf_psa_crypto_config_dfu.h", &.{"inc_dfu"}, true);
    try std.testing.expectEqual(@as(usize, 7), with_p256.source_dirs.len);
    try std.testing.expect(containsStr(with_p256.source_dirs, "pkg:tf_psa_crypto/drivers/p256-m"));
    try std.testing.expect(containsStr(with_p256.system_include_dirs, "inc_dfu"));
}

test "RA8FW-1476: tflite_micro preserves lean 58-unit subset + ra8_ethosu_kernel.cc parity" {
    try std.testing.expect(std.mem.indexOf(u8, cmake_tflite_micro_sources, "kernels/ethosu.cc") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_tflite_micro, "TF_LITE_STATIC_MEMORY") != null);
    try std.testing.expectEqual(@as(usize, 58), mw.tflite_micro.soup_cxx_sources.len);
    try std.testing.expect(!containsStr(mw.tflite_micro.soup_cxx_sources, "pkg:tflite_micro/tensorflow/lite/micro/kernels/ethosu.cc"));
    try std.testing.expect(containsStr(mw.tflite_micro.project_sources, "libs/ra8_hal/src/ra8_ethosu_kernel.cc"));
    try std.testing.expect(containsStr(mw.tflite_micro.public_defines, "-DTF_LITE_STATIC_MEMORY"));
    try std.testing.expectEqual(@as(usize, 5), mw.tflite_micro.soup_compile_options.len);
}

test "RA8FW-1477: esp_hosted + protobuf-c match cmake/esp_hosted.cmake" {
    try std.testing.expect(std.mem.indexOf(u8, cmake_esp_hosted, "esp_hosted_rpc.pb-c.c") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_esp_hosted, "calloc=hosted_calloc") != null);
    try std.testing.expectEqual(@as(usize, 8), mw.esp_hosted.soup_c_sources.len);
    try std.testing.expectEqual(@as(usize, 0), mw.esp_hosted.app_sources.len);
    try std.testing.expectEqual(@as(usize, 13), mw.esp_hosted.zig_sources.len);
    try std.testing.expect(containsStr(mw.esp_hosted.private_defines, "-Dcalloc=hosted_calloc"));
    try std.testing.expect(containsStr(mw.esp_hosted.zig_libraries, "ra8_io"));
    try std.testing.expectEqual(@as(usize, 0), mw.esp_hosted.soup_compile_options.len);
}

test "RA8FW-1479: ra8_warnings, ccache, and all four toolchain files match Zig flag sets" {
    for (arm_flags.warning_flags) |flag| {
        try std.testing.expect(std.mem.indexOf(u8, cmake_ra8_warnings, flag) != null);
    }
    for (arm_flags.cxx_warning_flags) |flag| {
        try std.testing.expect(std.mem.indexOf(u8, cmake_ra8_warnings, flag) != null);
    }
    try std.testing.expect(arm_flags.hasWarningDemotion(&.{ "-Wall", "-Wno-error" }));
    try std.testing.expect(arm_flags.hasWarningDemotion(&.{"-Wno-error=conversion"}));
    try std.testing.expect(!arm_flags.hasWarningDemotion(&arm_flags.warning_flags));

    try std.testing.expect(std.mem.indexOf(u8, cmake_ccache, "RA8_MCDC") != null);
    try std.testing.expectEqualStrings("/usr/bin/ccache", cross_build.resolveCompilerLauncher("/usr/bin/ccache", true, false).?);
    try std.testing.expect(cross_build.resolveCompilerLauncher("/usr/bin/ccache", true, true) == null);
    try std.testing.expect(cross_build.resolveCompilerLauncher("/usr/bin/ccache", false, false) == null);

    try std.testing.expect(std.mem.indexOf(u8, cmake_tc_ra8d2, "-mcpu=cortex-m85") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_tc_ra8p1, "RA8_DEVICE_RA8P1") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_tc_ra8e1, "RA8_DEVICE_RA8E1") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_tc_ra4t1, "RA8_DEVICE_RA4T1") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_tc_ra4t1, "-mcpu=cortex-m33") != null);

    try std.testing.expectEqualStrings("cmake/toolchain-ra8d2.cmake", device.forBoard("libs/ra8_board_ek_ra8d2").toolchain_file);
    try std.testing.expectEqualStrings("-DRA8_DEVICE_RA8P1", device.compileFlags("libs/ra8_board_ra8p1")[0]);
    try std.testing.expectEqualStrings("-DRA8_DEVICE_RA8E1", device.compileFlags("libs/ra8_board_fpb_ra8e1")[0]);
    try std.testing.expectEqualStrings("-DRA8_DEVICE_RA4T1", device.compileFlags("libs/ra8_board_fpb_ra4t1")[0]);
    try std.testing.expectEqualStrings("-mcpu=cortex-m33", device.cpuFlags("libs/ra8_board_fpb_ra4t1")[0]);
    try std.testing.expectEqualStrings("-mcpu=cortex-m85", device.cpuFlags("libs/ra8_board_fpb_ra8e1")[0]);
    try std.testing.expect(arm_flags.isPinnedArmGccVersion("15.2.1"));
    try std.testing.expect(arm_flags.isPinnedArmGccVersion("13.3.1"));
    try std.testing.expect(!arm_flags.isPinnedArmGccVersion("14.2.1"));
}

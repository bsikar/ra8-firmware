// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared include paths and C/C++ compiler flag profiles for host unit tests.
//!
//! Mirrors the include layout and Clang warning profile from the CMake host
//! build (`tests/cmake/host_config.cmake`, `tests/cmake/core_hal.cmake`,
//! `tests/cmake/unit_tests.cmake`, and `cmake/ra8_warnings.cmake`).

const std = @import("std");

/// First-party library C23 flag profile matching `ra8_target_enable_project_warnings`
/// for Clang/Zig CC under `RA8_OFF_TARGET` + `UNIT_TEST`.
pub const core_hal_c_flags = [_][]const u8{
    "-std=gnu23",
    "-DRA8_OFF_TARGET",
    "-DUNIT_TEST",
    "-Wall",
    "-Wextra",
    "-Werror",
    "-Wconversion",
    "-Wcast-qual",
    "-Wcast-align",
    "-Wdouble-promotion",
    "-Wformat=2",
    "-Wpointer-arith",
    "-Wshadow",
    "-Wundef",
    "-Wvla",
    "-Wwrite-strings",
    "-Wbad-function-cast",
    "-Wmissing-declarations",
    "-Wmissing-prototypes",
    "-Wnested-externs",
    "-Wold-style-definition",
    "-Wredundant-decls",
    "-Wstrict-prototypes",
};

/// Standard unit-test C23 compile flags matching `ra8_add_test()`.
pub const unit_test_c_flags = [_][]const u8{
    "-std=gnu23",
    "-DRA8_OFF_TARGET",
    "-DUNIT_TEST",
    "-Wall",
    "-Wextra",
    "-Werror",
};

/// Relaxed unit-test C23 compile flags for special targets that omit `-Werror`.
pub const special_test_c_flags = [_][]const u8{
    "-std=gnu23",
    "-DRA8_OFF_TARGET",
    "-DUNIT_TEST",
    "-Wall",
    "-Wextra",
};

/// Standard C++17 flags for host C++ test translation units.
pub const unit_test_cxx_flags = [_][]const u8{
    "-std=gnu++17",
    "-DRA8_OFF_TARGET",
    "-DUNIT_TEST",
    "-Wall",
    "-Wextra",
};

/// Measured SOUP flags for miniz.c, stb_truetype_impl.c, and stb_image_impl.c.
pub const epub_soup_c_flags = [_][]const u8{
    "-std=gnu23",
    "-DRA8_OFF_TARGET",
    "-DUNIT_TEST",
    "-Wall",
    "-Wextra",
    "-Werror",
    "-Wconversion",
    "-Wcast-qual",
    "-Wcast-align",
    "-Wdouble-promotion",
    "-Wformat=2",
    "-Wpointer-arith",
    "-Wshadow",
    "-Wundef",
    "-Wvla",
    "-Wwrite-strings",
    "-Wbad-function-cast",
    "-Wmissing-declarations",
    "-Wmissing-prototypes",
    "-Wnested-externs",
    "-Wold-style-definition",
    "-Wredundant-decls",
    "-Wstrict-prototypes",
    "-Wno-conversion",
    "-Wno-unused-parameter",
    "-Wno-cast-qual",
    "-Wno-cast-align",
    "-Wno-double-promotion",
    "-Wno-bad-function-cast",
    "-Wno-missing-prototypes",
    "-Wno-missing-declarations",
    "-fno-strict-aliasing",
};

/// Shared test harness / mock / fixture include roots (relative to `tests/`).
pub const test_shared_include_dirs = [_][]const u8{
    "fixtures/inc",
    "mocks/inc",
    "support/inc",
};

/// Repo-relative include directories (expressed relative to `tests/`).
/// Covers every first-party `inc/`, private MC/DC `src/`, port, and third-party
/// include directory required by `ra8_core_hal` and standard unit tests.
pub const common_include_dirs = [_][]const u8{
    "../arch/armv8m/inc",
    "../arch",
    "../libs/ra8_core/inc",
    "../apps/shared_libs/xml/inc",
    "../soc/ra8/inc",
    "../libs/ra8_hal/inc",
    "../libs/ra8_jpeg/inc",
    "../libs/ra8_net_pal/inc",
    "../libs/ra8_modem_at/inc",
    "../libs/ra8_usb_pal/inc",
    "../libs/ra8_fs/inc",
    "../libs/if/inc",
    "../libs/ra8_net_policy/inc",
    "../libs/ra8_imgdec/inc",
    "../libs/if_ra8_vfs/inc",
    "../libs/if_ra8_cgc/inc",
    "../libs/if_ra8_gpt/inc",
    "../libs/ra8_io/inc",
    "../apps/shared_libs/compress/inc",
    "../libs/ra8_audio/inc",
    "../libs/ra8_camera/inc",
    "../libs/ra8_camera_io/inc",
    "../libs/ra8_ftl/inc",
    "../libs/ra8_mem/inc",
    "../libs/ra8_sdmmc_spi/inc",
    "../libs/ra8_gfx/inc",
    "../libs/ra8_ui/inc",
    "../libs/ra8_keyboard/inc",
    "../libs/ra8_box/inc",
    "../apps/shared_libs/book/inc",
    "../apps/shared_libs/rabook_compile/inc",
    "../apps/shared_libs/rabook_import/inc",
    "../libs/ra8_widget/inc",
    "../libs/ra8_translate/inc",
    "../libs/ra8_app/inc",
    "../libs/ra8_tls/inc",
    "../libs/ra8_nsc/inc",
    "../libs/ra8_ota/inc",
    "../libs/ra8_dfu/inc",
    "../libs/ra8_update/inc",
    "../libs/ra8_devcfg/inc",
    "../libs/ra8_wifi/inc",
    "../libs/ra8_display_pal/inc",
    "../libs/ra8_power_profile/inc",
    "../apps/shared_libs/epub/inc",
    "../apps/shared_libs/comic/inc",
    "../apps/shared_libs/unarch/inc",
    "../apps/shared_libs/jof/inc",
    "../apps/shared_libs/longstrip/inc",
    "../apps/shared_libs/zoom/inc",
    "../apps/shared_libs/reflow/inc",
    "../apps/shared_libs/webp/inc",
    "../libs/ra8_touch_cal/inc",
    "../libs/ra8_mpu/inc",
    "../libs/ra8_psa_crypto/inc",
    "../libs/ra8_board_ek_ra8d2/inc",
    "../libs/ra8_ov5640/inc",
    "../libs/ra8_tz_secure_boot/inc",
    "../apps/shared_libs/zig_deflate/inc",
    "../libs/ra8_zig_imgdec/inc",
    "../libs/ra8_zig_ttf/inc",
    "../libs/ra8_secure_app/inc",
    // Module-private src/ directories for MC/DC internal header access
    "../libs/ra8_core/src",
    "../libs/ra8_hal/src",
    "../libs/ra8_secure_app/src",
    "../libs/ra8_jpeg/src",
    "../libs/ra8_net_pal/src",
    "../libs/ra8_modem_at/src",
    "../libs/ra8_usb_pal/src",
    "../libs/ra8_fs/src",
    "../libs/ra8_io/src",
    "../apps/shared_libs/compress/src",
    "../libs/ra8_audio/src",
    "../libs/ra8_camera/src",
    "../libs/ra8_ftl/src",
    "../libs/ra8_sdmmc_spi/src",
    "../libs/ra8_nsc/src",
    "../libs/ra8_ota/src",
    "../libs/ra8_dfu/src",
    "../libs/ra8_devcfg/src",
    "../libs/ra8_wifi/src",
    "../libs/ra8_display_pal/src",
    "../libs/ra8_power_profile/src",
    "../libs/ra8_touch_cal/src",
    "../libs/ra8_epd_cal/src",
    "../libs/ra8_mpu/src",
    "../libs/ra8_psa_crypto/src",
    "../libs/ra8_wdt_supervisor/src",
    "../libs/ra8_board_ek_ra8d2/src",
    "../apps/shared_libs/epub/src",
    "../apps/shared_libs/comic/src",
    "../apps/shared_libs/unarch/src",
    "../apps/shared_libs/jof/src",
    "../apps/shared_libs/longstrip/src",
    "../apps/shared_libs/zoom/src",
    "../apps/shared_libs/reflow/src",
};

/// Attach generated `ra8_zig_c6proto` compatibility headers (`esp_hosted_*`,
/// `protobuf-c`, `ra8_esp_hosted_*`, `idf_compat/`) to a module or Translator.
pub fn addC6ProtoIncludes(obj: anytype, c6proto: *std.Build.Dependency) void {
    obj.addIncludePath(c6proto.namedWriteFiles("c6proto_headers").getDirectory());
    obj.addIncludePath(c6proto.namedWriteFiles("c6proto_idf_headers").getDirectory());
}

/// Attach generated `ra8_zig_ble` compatibility headers (`ble_hci_*`,
/// `nimble/*`, `host/*`, `services/*`, `os/*`, `syscfg/*`) to a module or Translator.
pub fn addBleIncludes(obj: anytype, ble: *std.Build.Dependency) void {
    obj.addIncludePath(ble.namedWriteFiles("ble_headers").getDirectory());
}

/// Attach all common include directories (first-party + test support + c6proto)
/// to a module.
/// Attach `common_include_dirs` plus generated compat headers (`miniz.h`,
/// `stb_image.h`, `stb_truetype.h`) to a module or `translate-c` Translator.
pub fn addTranslatorCommonIncludes(b: *std.Build, obj: anytype) void {
    for (common_include_dirs) |dir| {
        obj.addIncludePath(b.path(dir));
    }
    obj.addIncludePath(b.dependency("zig_deflate", .{}).namedWriteFiles("miniz_headers").getDirectory());
    obj.addIncludePath(b.dependency("ra8_zig_imgdec", .{}).namedWriteFiles("stb_image_headers").getDirectory());
    obj.addIncludePath(b.dependency("ra8_zig_ttf", .{}).namedWriteFiles("stb_truetype_headers").getDirectory());
}

pub fn addCommonIncludes(
    b: *std.Build,
    mod: *std.Build.Module,
    c6proto: *std.Build.Dependency,
) void {
    for (test_shared_include_dirs) |dir| {
        mod.addIncludePath(b.path(dir));
    }
    addTranslatorCommonIncludes(b, mod);
    addC6ProtoIncludes(mod, c6proto);
}

/// Apply the Linux non-PIE image base pin above the host fake-MMIO peripheral
/// windows `[0x02000000, 0x68100000)` when linking executables that map them.
pub fn applyHostImagePin(exe: *std.Build.Step.Compile, target: std.Build.ResolvedTarget) void {
    if (target.result.os.tag == .linux) {
        exe.pie = false;
        exe.image_base = 0x70000000;
    }
}

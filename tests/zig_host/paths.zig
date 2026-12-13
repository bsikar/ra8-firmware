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

/// Measured SOUP flags for vendored xz-embedded decoder TUs.
pub const xz_soup_c_flags = [_][]const u8{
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
    "-fno-strict-aliasing",
};

/// Measured SOUP flags for vendored libwebp decoder TUs.
pub const webp_soup_c_flags = [_][]const u8{
    "-std=gnu23",
    "-DRA8_OFF_TARGET",
    "-DUNIT_TEST",
    "-DRA8_WEBP_USE_ARENA",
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
    "-Wno-cast-align",
    "-Wno-cast-qual",
    "-Wno-double-promotion",
    "-Wno-bad-function-cast",
    "-Wno-redundant-decls",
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
    "../soc/ra8/boot/inc",
    "../libs/ra8_hal/inc",
    "../libs/ra8_jpeg/inc",
    "../libs/ra8_net_pal/inc",
    "../libs/ra8_modem_at/inc",
    "../libs/ra8_usb_pal/inc",
    "../libs/ra8_fs/inc",
    "../libs/if/inc",
    "../libs/ra8_net_policy/inc",
    "../libs/ra8_xml/inc",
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
    "../libs/ra8_num/inc",
    "../libs/ra8_sdmmc_spi/inc",
    "../libs/ra8_sdfont/inc",
    "../libs/ra8_gfx/inc",
    "../libs/ra8_ui/inc",
    "../libs/ra8_keyboard/inc",
    "../libs/ra8_box/inc",
    "../apps/shared_libs/book/inc",
    "../apps/shared_libs/rabook_compile/inc",
    "../apps/shared_libs/rabook_import/inc",
    "../libs/ra8_batt/inc",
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
    "../libs/ra8_epd_cal/inc",
    "../libs/ra8_mpu/inc",
    "../libs/ra8_psa_crypto/inc",
    "../libs/ra8_wdt_supervisor/inc",
    "../libs/ra8_board_ek_ra8d2/inc",
    "../libs/ra8_lsm6dso/inc",
    "../libs/ra8_ov5640/inc",
    "../libs/ra8_tz_secure_boot/inc",
    "../port/threadx/inc",
    "../port/esp-hosted/inc",
    "../port/esp-hosted/inc/idf_compat",
    "../port/esp-hosted/src",
    "../port/esp-hosted/tests/inc",
    "../apps/shared_libs/third_party/miniz",
    "../apps/shared_libs/third_party/stb",
    "../apps/shared_libs/third_party/xz_embedded",
    "../apps/shared_libs/third_party/libwebp",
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

/// Subdirectories inside the `esp_hosted` package needed on the include path.
pub const esp_hosted_include_subdirs = [_][]const u8{
    "host",
    "host/api/include",
    "host/drivers/transport",
    "host/drivers/transport/spi",
    "common",
    "common/log",
    "common/mempool/include",
    "common/transport",
    "common/proto",
};

/// Attach all common include directories (first-party + test support + esp-hosted)
/// to a module.
pub fn addCommonIncludes(
    b: *std.Build,
    mod: *std.Build.Module,
    esp_hosted: *std.Build.Dependency,
) void {
    for (test_shared_include_dirs) |dir| {
        mod.addIncludePath(b.path(dir));
    }
    for (common_include_dirs) |dir| {
        mod.addIncludePath(b.path(dir));
    }
    for (esp_hosted_include_subdirs) |sub| {
        mod.addIncludePath(esp_hosted.path(sub));
    }
}

/// Apply the Linux non-PIE image base pin above the host fake-MMIO peripheral
/// windows `[0x02000000, 0x68100000)` when linking executables that map them.
pub fn applyHostImagePin(exe: *std.Build.Step.Compile, target: std.Build.ResolvedTarget) void {
    if (target.result.os.tag == .linux) {
        exe.pie = false;
        exe.image_base = 0x70000000;
    }
}

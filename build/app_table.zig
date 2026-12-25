//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The cross-build app table: every example app the root Zig build graph
//! cross-compiles, and what each one is in the table FOR. Extracted from
//! cross_sources.zig to stay under the 1000-line ceiling: cross_sources.zig
//! keeps source-set rules, while this file keeps the apps exercising them.
//! Each entry names the arms of `ra8_add_app()` it exercises.

const std = @import("std");
const cpu1_image = @import("cpu1_image.zig");
const app_local_mod = @import("app_local.zig");
const ns_image_mod = @import("ns_image.zig");
const m85_mod = @import("app_table_m85_mod.zig");
const tail = @import("app_table_tail.zig");

/// One named module a Zig main imports: `@import(name)` resolves either to a
/// dependency module (`dep` + `module`) or to a generated repo-relative `path`.
pub const ZigImport = struct {
    name: []const u8,
    path: ?[]const u8 = null,
    dep: ?[]const u8 = null,
    module: ?[]const u8 = null,
};

pub const CrossApp = struct {
    name: []const u8,
    dir: []const u8,
    board: []const u8,
    linker_script: []const u8,
    /// Everything the app names in `LIBS`, migrated or not. Read by the
    /// board opt-in gate below, which keys off the declared set rather than
    /// off what happens to be on disk.
    libraries: []const []const u8,
    zig_libraries: []const []const u8,
    /// Translation units under the app's own `src/` that belong to a DIFFERENT
    /// image and must stay out of this one, spelled relative to the app
    /// directory exactly as `AUX_SRCS` spells them. See aux_srcs below.
    aux_srcs: []const []const u8 = &.{},
    cpu1: ?cpu1_image.Cpu1Image = null,
    /// The ThreadX module an M85 Module Manager app loads, by its name in
    /// `cpu1_mod_hello.modules` (RA8FW-796). Set, the M85 image links
    /// `threadx_m85_modules` in place of `threadx` and packs the module into
    /// `.txm_module`; see m85_txm_manager.zig. Null for every other app.
    txm_module: ?[]const u8 = null,
    /// Links `threadx_m85_modules` like `txm_module` does, but packs no
    /// module: the app loads one at run time with
    /// `_txm_module_manager_memory_load` (RA8FW-830).
    txm_manager: bool = false,
    /// Links `threadx_m85_modules` like `txm_module` does, and packs the
    /// named module as a signed `.fwapp` into `.txm_module` (fwapp_pack.add),
    /// which the image verifies and memory-loads (RA8FW-680). Null for every
    /// other app.
    fwapp_module: ?[]const u8 = null,
    /// Carries signed `.fwapp` modules packed into `.txm_module` (RA8FW-1019).
    fwapp_modules: []const []const u8 = &.{},
    stack_bytes: u32 = 2200,
    /// The REGION the call names (`THREADX_HEAP SDRAM` -> `"SDRAM"`), not a
    /// flag: the fragment is one PROVIDE of ORIGIN(<region>), so the region
    /// IS the content. Null means the app takes the board map as written.
    threadx_heap: ?[]const u8 = null,
    cpu1_image: bool = false,
    /// The M85 image's entry as a Zig root, relative to the app directory
    /// (RA8FW-408). Set, the app has no `src/main.c`: the graph builds this
    /// file as one cortex_m85 object and links it first, where main.c would
    /// go. Null, the app's main is C, which is every app in the table today.
    zig_main: ?[]const u8 = null,
    /// Named modules the Zig main may `@import`, each a repo-relative root
    /// file (RA8FW-419). The main's own module is rooted in the app's src/,
    /// so generated Zig under tools/ is out of its reach without one. Empty
    /// for every app with a C main, and ignored there.
    zig_main_imports: []const ZigImport = &.{},
    /// The call passes NS_INLINE_IMAGE, so ra8_add_app() composes the board
    /// linker script with a generated block placing .ns_vectors / .ns_text /
    /// .ns_rodata / .ns_bss. The in-image counterpart to cpu1_image, and only
    /// for an app whose NS world rides INSIDE the Secure ELF in sections the
    /// SAU later reclassifies -- an app that links a separate NS ELF calls
    /// ra8_add_ns_image() instead and uses a different window (RA8FW-309).
    ns_inline_image: bool = false,
    /// Sources the app names in `SRAM_TEXT`, spelled as the call spells them.
    /// Their .text is placed through the pre-.text injection point and copied
    /// out of MRAM at startup, so naming one is a link shape, not a source one.
    sram_text: []const []const u8 = &.{},
    /// The MRAM bank size the app names in `MRAM_LENGTH`, verbatim (`"128K"`),
    /// or null to take the board's own. Only the bootloader-bank apps override
    /// it; RA8FW-309 added the keyword so they could stop forking the whole map.
    mram_length: ?[]const u8 = null,
    /// Shared helper translation units the app names in `EXTRA_SRCS`, in the
    /// order it names them, spelled repo-relative. Each one is compiled INTO
    /// this app (so it meets the full project warning profile, unlike a
    /// library archive) and each one's PARENT DIRECTORY goes on the include
    /// path, so a header sitting beside the helper resolves. The directory
    /// half is the silent one: the sources alone link fine right up until a
    /// helper includes its own co-located header.
    extra_srcs: []const []const u8 = &.{},
    /// False for an app that does not LINK in a Debug configure, measured on
    /// BOTH build systems rather than assumed. secure_boot_hil is the first:
    /// its 206 first-party TUs plus the referenced members of its 77-TU crypto
    /// archive overflow the 128 KiB MRAM region by ~29.9 KB at -O0 -g3, and
    /// CMake's own standalone configure of the same app fails the same way
    /// with the same message (see the issue linked from the app's entry). The
    /// graph still COMPILES every one of its translation units, which is what
    /// the source and flag rules are about; only the final link is held back,
    /// so `zig build arm` reports a known upstream-equal limit instead of
    /// going red on a defect it did not introduce.
    links_in_debug: bool = true,
    boot_profile: ?[]const u8 = null,
    local: app_local_mod.AppLocal = .{},
    /// Vendored middleware named in `USES`, in the order the app names it.
    /// Each one compiles its own translation units at its own bar AND exports
    /// include directories, defines, and link options onto this app. See
    /// middleware.zig.
    uses: []const []const u8 = &.{},
    nsc_srcs: []const []const u8 = &.{},
    /// The include half does not follow the source half. `libs/security/ra8_nsc/inc`
    /// lives in the universal include set, so it stays on the path of every
    /// translation unit in an app that compiles none of those sources -- the
    /// app's headers still name the veneer prototypes it calls into the
    /// Non-Secure world with.
    no_nsc: bool = false,
    trust_zone: bool = false,
    /// Per-app boot gates carried via RA8_APP_BOOT_* / target_compile_definitions:
    /// RA8_BOOT_ENABLE_CACHE_MPU, RA8_BOOT_MPU_VIA_HAL, RA8_BOOT_CACHE_VIA_HAL,
    /// RA8_APP_BOOT_CGC_BEFORE_TZ, and RA8_APP_BOOT_NS_XIP (boot_options fields).
    cache_mpu: bool = false,
    mpu_via_hal: bool = false,
    cache_via_hal: bool = false,
    cgc_before_tz: bool = false,
    ns_xip: bool = false,
    cmse_implib: ?[]const u8 = null,
    ns: ?ns_image_mod.NsImage = null,
    /// Minimum build type for shipping/MRAM-constrained apps; null keeps `-Dbuild-type`.
    min_build_type: ?@import("build_type.zig").BuildType = null,
    off_target_libs: []const []const u8 = &.{},
};

pub const cross_apps = [_]CrossApp{
    .{
        .name = "blink_hal",
        .dir = "examples/ek_ra8d2/blink_hal",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        // blink_hal names no LIBS at all: it is the universal first-party set
        // and nothing else, which is what made it the right FIRST app to
        // cross-build here. The `zig_libraries` hook below is wired and
        // exercised by an empty list; an app that links a migrated Zig ARCHIVE
        // cannot be cross-built by either build system yet.
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
    },
    .{
        // The second app, and the reason there is a table here at all: one app
        // cannot distinguish a rule that generalises from a constant that
        // happens to be right. iic_b_facade_demo names two libraries in LIBS
        // and so takes the OTHER arm of every source rule blink_hal takes --
        // the board opt-in gate keeps `..._touch.c` instead of dropping it, a
        // library with no directory of its own contributes six translation
        // units, and the include path grows a directory. It links no migrated
        // Zig archive, so the unwind-table link failure does not block it.
        .name = "iic_b_facade_demo",
        .dir = "examples/ek_ra8d2/iic_b_facade_demo",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{ "ra8_board_ek_ra8d2", "ra8_io_bus" },
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
    },
    .{
        //   src/main.c            the primary entry point, added first.
        //   src/trustzone_init.c  an app-local override of a BOOT unit, so the
        //                         board's src/boot copy must NOT be linked --
        //                         the other arm of the per-app boot resolver,
        //                         which both earlier apps took the board side
        //                         of, five times each.
        //   src/cpu1_main.c       named in AUX_SRCS: the Cortex-M33 entry
        //                         point for the SECOND image this app builds,
        //                         which must be kept out of the M85 image
        //                         entirely.
        //
        // No LIBS, no USES, no migrated Zig archive, so the unwind-table link
        // failure does not block it.
        .name = "cpu1_pingpong",
        .dir = "examples/ek_ra8d2/cpu1_pingpong",
        .cpu1_image = true,
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .aux_srcs = &.{"src/cpu1_main.zig"},
        // The M33 half of this app. Its entry TU is the same file
        // AUX_SRCS keeps out of the M85 set above: one file, two images.
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .entry_language = .zig,
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
            .zig_libraries = &.{"ra8_hal"},
        },
    },
    .{
        // rtos_blink is the smallest app that names one: `USES threadx`
        // and nothing else, no LIBS, no EXTRA_SRCS, no migrated Zig archive,
        // so the unwind-table link failure does not block it and its
        // first-party set is byte-for-byte
        // blink_hal's 200 TUs. Everything that differs between the two apps
        // is the middleware, which is what makes it the right fourth app.
        .name = "rtos_blink",
        .dir = "examples/ek_ra8d2/rtos_blink",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        // Fork dropped by 9dd9f1d1 ("convert the 42 forked ThreadX app
        // maps onto the board script"), so this resolves to the board's.
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .uses = &.{},
    },
    .{
        // It also opens the one arm of the board opt-in gate that no
        // app in this table has opened. `..._console_stream.c` is gated on the
        // app naming `ra8_io`, and until now every app here has been on the
        // shut side of that gate, so only its DROP was ever observed. This app
        // names `ra8_io` and keeps the unit. Its four libraries are also the
        // first set where one of them (`ra8_usb_pal`) is already in the
        // universal include set, so the include path has to deduplicate
        // rather than repeat the directory.
        .name = "ra8_io_swap_demo",
        .dir = "examples/ek_ra8d2/ra8_io_swap_demo",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        // No linker_script.ld of its own, so the board's canonical single-core
        // map, the same fallback blink_hal takes.
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{ "ra8_io", "fw_fs", "ra8_sdmmc_spi", "ra8_usb_pal" },
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .stack_bytes = 4096,
    },
    .{
        //   A vendored static library the app declares itself (tfpsa_sb: 77
        //   tf-psa-crypto TUs) whose PUBLIC defines and SYSTEM include
        //   directories land on the app's own translation units. See
        //   app_local.zig for why three of those four effects are silent.
        //
        // No USES, so the first-party set is the same shape as blink_hal's and
        // everything differing IS the two rules above. STACK_BYTES 32768 is the
        // second non-default frame budget in the table.
        .name = "secure_boot_hil",
        .dir = "examples/ek_ra8d2/secure_boot_hil",
        .min_build_type = .relwithdebinfo,
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{ "ra8_board_ek_ra8d2", "fw_crypto", "ra8_rot_launch", "ra8_rot" },
        .zig_libraries = &.{"ra8_dfu"},
        .zig_main = "src/main.zig",
        .stack_bytes = 32768,
        // RA8FW-309: the bootloader bank, and the two sources that run from SRAM.
        // Both replaced its 377-line linker_script.ld fork.
        .mram_length = "128K",
        .sram_text = &.{"flash.zig"},
        .extra_srcs = &.{},
        .local = .{
            .defines = &.{"-DRA8_ENABLE_ROOT_OF_TRUST"},
            .include_dirs = &.{
                "libs/security/fw_crypto/inc",
                "libs/security/ra8_dfu/inc",
            },
            .zig_archives = &.{.{ .dep = "fw_tls", .artifact = "fw_tls_crypto" }},
        },
    },
    .{
        // It also overrides TWO boot units (src/system_init.c and
        // src/trustzone_init.c), where cpu1_pingpong overrode one, and its
        // AUX_SRCS name the three ns_*.c files that belong to the SEPARATE
        // Non-Secure executable, which this slice deliberately leaves out.
        // It links no migrated Zig archive, so the unwind-table link failure
        // does not block it.
        .name = "tz_nsc_cgc_usb",
        .dir = "examples/ek_ra8d2/tz_nsc_cgc_usb",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        // RA8FW-309 dropped this app's 418-line script fork for the board's own
        // plus MRAM_LENGTH: the secure image is 512K of MRAM with the NS
        // image's load home carved out of the rest.
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .mram_length = "512K",
        .libraries = &.{ "ra8_mpu", "ra8_tz_secure_boot" },
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .aux_srcs = &.{ "src/ns_main.zig", "src/ns_usb.zig", "src/ns_usb_host.zig" },
        .nsc_srcs = &.{"ra8_nsc_cgc.zig"},
        .trust_zone = true,
        .cmse_implib = "tz_nsc_cgc_usb_cmse_import.o",
        // BOOT_PROFILE ns_usb_handoff: system_init.c and trustzone_init.zig
        // come from the board's src/boot/ns_usb_handoff/, which programmes the
        // SAU and BLXNS-es into the Non-Secure image (RA8FW-626; the
        // TrustZone unit ported to Zig under RA8FW-365).
        .boot_profile = "ns_usb_handoff",
        .local = .{ .ns_memory_map = true },
        // The Non-Secure half. The three ns_*.c files AUX_SRCS keeps
        // out of the secure image above are this image's own sources, which is
        // the same one-file-two-images shape cpu1_pingpong has with a
        // whole vendored USB stack and an RTOS variant on top.
        .ns = .{
            .name = "tz_nsc_cgc_usb_ns",
            .app_sources = &.{ "src/ns_main.zig", "src/ns_usb.zig", "src/ns_usb_host.zig" },
            .zig_sources = &.{"libs/drivers/ra8_usb_core/src/ux_dcd_ra8_usb.zig"},
            // Named one by one, in the app's order. The timebase is absent
            // here because it is Zig in fw_core's archive, and the
            // NS half overrides its weak ra8_time_ms / ra8_delay_ms with the
            // ThreadX-backed pair in ns_usb.c rather than reprogramming the
            // SysTick ThreadX owns.
            .private_sources = &.{},
            // RA8_PERIPH_NS_ALIAS routes ra8_usb at the IDAU bit[28]=1
            // Non-secure alias; the MSTP gate is Zig in ra8_hal's
            // periph_ns_alias archive variant, which picks the same alias
            // base at comptime. RA8_USB_POLLED_ONLY keeps the DCD off the
            // Secure-attributed USB NVIC line.
            .defines = &.{
                "-DRA8_TRUSTZONE_ENABLE",
                "-DRA8_PERIPH_NS_ALIAS",
                "-DRA8_USB_POLLED_ONLY",
            },
            // ns_usb.c calls ra8_usb_device_compose, Zig in ra8_usb_pal's
            // archive since 3c676497; the app links it for cortex_m85. ra8_hal
            // is the periph_ns_alias variant (RA8FW-832): the NS image's
            // C carries RA8_PERIPH_NS_ALIAS, so its HAL view must sit at the
            // IDAU bit[28]=1 alias, and usb_pal stays the default archive.
            .zig_archives = &.{
                .{ .dep = "ra8_usb_core", .artifact = "ra8_usb_core_runtime" },
                .{ .dep = "ra8_usb_pal", .artifact = "ra8_usb_pal" },
                .{ .dep = "ra8_hal", .artifact = "ra8_hal", .periph_ns_alias = true },
            },
            .app_include_dirs = &.{ "inc", "src" },
            .include_dirs = &.{
                "libs/core/fw_arch_armv8m/inc",
                "libs/core/fw_core/inc",
                "libs/hal/ra8_hal/inc",
                "libs/security/ra8_nsc/inc",
                "libs/drivers/ra8_usb_pal/inc",
                "libs/boards/ra8_board_ek_ra8d2/inc",
            },
            .system_include_dirs = &.{},
            .uses = "",
            .stack_bytes = 2200,
            // No LINKER: the script is configured from the board's
            // ns_image.ld.in, SRAM-run layout (this app names no XIP).
            .link_flags = &.{"-nostartfiles"},
        },
    },
    .{
        // No LIBS, no USES, no EXTRA_SRCS, no migrated Zig archive (so the
        // unwind-table failure does not block it), and it ships its own src/vector_table.c -- the
        // second app in the table to override a
        // boot unit, and the first to override one on a board layer whose
        // src/boot does not carry that file at all.
        .name = "blink_ra8p1",
        .dir = "examples/ra8p1_foundation/blink_ra8p1",
        .board = "libs/boards/ra8_board_ra8p1",
        // Its linker_script.ld fork went with 6c3f5e9a (RA8FW-309's last five).
        // The board fallback lands on the RA8P1 layer's own map, not the
        // EK-RA8D2 one: this is the only row where .board changes the answer.
        .linker_script = "libs/boards/ra8_board_ra8p1/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
    },
    .{
        // On THIS app both halves of the rule fail closed rather than
        // silently, which was measured and not assumed: without the define
        // both of the library's units stop compiling (its on-target arm
        // includes psa/crypto.h, which this app's include path does not
        // carry), and without `libs/security/fw_crypto/inc` the app's own main.c
        // stops compiling. See off_target_define for the configuration where
        // the same mistake IS silent. The include directory is the half worth
        // spelling out either way: it goes on the path of EVERY unit in the
        // app, not just the library's own, because the off-target loop feeds
        // the same `_ra8_lib_inc` list the LIBS loop does.
        .name = "crypto_aes_demo",
        .dir = "examples/ek_ra8d2/crypto_aes_demo",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        // No linker_script.ld of its own, so the board's canonical single-core
        // map, the same fallback blink_hal takes.
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{"ra8_board_ek_ra8d2"},
        .zig_libraries = &.{},
        .off_target_libs = &.{"fw_crypto"},
        .zig_main = "src/main.zig",
    },
    .{
        // 192 units: blink_hal's universal 200, minus the ten NSC units,
        // plus ra8_tz_secure_boot from LIBS, plus src/ns_main.c. That last
        // one is the app-local glob rule taking an arm nothing else in
        // the table takes -- the app keeps a THIRD unit under its own src/
        // and names only src/cpu1_main.c in AUX_SRCS, so ns_main.c belongs to
        // ns_main.c belongs to the M85 image even though its name says otherwise.
        // Only src/trustzone_init.c overrides the board (dual-core IPCSAR +
        // CPU1 release); SystemInit comes from libs/boards/ra8_board_ek_ra8d2/src/boot/.
        //
        // It links no migrated Zig archive, so the unwind-table link failure
        // does not block it.
        .name = "cpu1_pingpong_ipc",
        .dir = "examples/ek_ra8d2/cpu1_pingpong_ipc",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        // RA8FW-309 took this app's 394-line fork away last of all, and it needed
        // BOTH composition keywords to go: CPU1_IMAGE for the M33 image's
        // window and NS_INLINE_IMAGE for the Non-Secure sections that ride
        // inside this same ELF. It is the only app in the tree that names the
        // pair, which is what makes the two generated blocks observably
        // independent rather than one feature wearing two names.
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .cpu1_image = true,
        .ns_inline_image = true,
        .mram_length = "512K",
        .libraries = &.{"ra8_tz_secure_boot"},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .aux_srcs = &.{"src/cpu1_main.zig"},
        .no_nsc = true,
        .trust_zone = true,
        // The M33 half. Same four units and the same hand-rolled target shape
        // as cpu1_pingpong, with the board include directory absent:
        // this app's cpu1_main.zig reaches core and HAL headers only.
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .entry_language = .zig,
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
            .board_include_dir = false,
            // ra8_hal's M33 archive (RA8FW-572). It is not optional here:
            // cpu1_main.c:190 calls ra8_sau_configure() from the M33 reset
            // handler, because this app is the TrustZone one and the M33
            // programmes its own SAU, which is Zig since RA8FW-571.
            .zig_libraries = &.{"ra8_hal"},
        },
    },
    .{
        .name = "power_profiler",
        .dir = "examples/ek_ra8d2/power_profiler",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{ "fw_power_profile", "ra8_board_ek_ra8d2" },
        .zig_libraries = &.{"fw_power_profile"},
        .zig_main = "src/main.zig",
    },
    .{
        // The first app with USBX, and the largest kind the table did not
        // cover: 22 declarations of USBX device classes on ThreadX with a
        // generated heap fragment. usbx is a middleware.zig record measured
        // from this app's own cross configure. Two rules come with it that
        // ThreadX never needed: its 247 vendored TUs reach the link as
        // objects, not an archive, and its 10 libs/drivers/ra8_usb_core/src TUs are the APP's
        // units, held to the app's -Werror bar.
        //
        // main.c calls ra8_usb_device_compose, Zig in ra8_usb_pal's archive
        // since 3c676497. The app does not name ra8_usb_pal in LIBS and need
        // not: it is universal, so cross_image.zig links it for every app.
        .name = "usb_selftest_cdc",
        .dir = "examples/ek_ra8d2/usb_selftest_cdc",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{"ra8_board_ek_ra8d2"},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .uses = &.{ "fw_rtos", "usbx" },
        .threadx_heap = "SDRAM",
        .stack_bytes = 4000,
    },
    .{
        // The M85 releases the M33, which blinks an LED on its own.
        // Declared through ra8_add_cpu1_image(), so its M33 half is the
        // helper's shape: one entry TU, no shared first-party units, the
        // board's linker_script_cpu1.ld and the five-directory include path.
        // Appended last so the graph tests' positional picks stay put.
        .name = "blink_m33",
        .dir = "examples/ek_ra8d2/blink_m33",
        .cpu1_image = true,
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .aux_srcs = &.{"src/cpu1_main.zig"},
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .entry_language = .zig,
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
        },
    },
    .{
        // Shared-SRAM mailbox across M85 and M33 (both cores in Zig).
        .name = "dualcore_mailbox",
        .dir = "examples/ek_ra8d2/dualcore_mailbox",
        .cpu1_image = true,
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .aux_srcs = &.{"src/cpu1_main.zig"},
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .entry_language = .zig,
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
        },
    },
    .{
        // M33 counts autonomously while M85 yields (both cores in Zig).
        .name = "dualcore_background_m33",
        .dir = "examples/ek_ra8d2/dualcore_background_m33",
        .cpu1_image = true,
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .aux_srcs = &.{"src/cpu1_main.zig"},
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .entry_language = .zig,
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
        },
    },
    .{
        .name = "rtos_cpu1",
        .dir = "examples/ek_ra8d2/rtos_cpu1",
        .cpu1_image = true,
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
            .entry_language = .zig,
            .zig_imports = &.{
                .{ .name = "cpu1_boot", .path = "libs/os/fw_rtos/src/cpu1_boot.zig" },
                .{ .name = "fw_rtos", .path = "libs/os/fw_rtos/src/root.zig" },
            },
        },
    },
    .{
        // RA8FW-416: the real Vela conv_int8 model end to end on the Ethos-U55,
        // checked against the TFLM golden. Zig main, no C of its own; the blob
        // and golden are generated Zig under tools/vela/generated/.
        .name = "npu_vela_conv",
        .dir = "examples/ra8p1_foundation/npu_vela_conv",
        .board = "libs/boards/ra8_board_ra8p1",
        .linker_script = "libs/boards/ra8_board_ra8p1/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .zig_main_imports = &.{
            .{ .name = "model", .path = "tools/vela/generated/ra8_npu_model_conv_int8_vela.zig" },
            .{ .name = "golden", .path = "tools/vela/generated/conv_int8_vela_golden.zig" },
        },
    },
    .{
        .name = "mod_manager_cpu1",
        .dir = "examples/rtos_modules/mod_manager_cpu1",
        .cpu1_image = true,
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
            .entry_language = .zig,
            .uses = &.{},
            .rtos = true,
            .txm_module = "mod_hello_m33",
        },
    },
    .{
        // The negative case: CPU1's Module Manager starts a module that
        // stores outside its MPU regions and must survive it (RA8FW-459).
        // Appended after mod_manager_cpu1 for the same reason.
        .name = "mod_fault_cpu1",
        .dir = "examples/rtos_modules/mod_fault_cpu1",
        .cpu1_image = true,
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
            .entry_language = .zig,
            .uses = &.{},
            .rtos = true,
            .txm_module = "mod_fault_m33",
        },
    },
    .{
        // A module that keeps addresses in its data: built through C and
        // rebased at start-up, and checked by the values it reports
        // (RA8FW-539). Appended after mod_fault_cpu1 for the same reason.
        .name = "mod_table_cpu1",
        .dir = "examples/rtos_modules/mod_table_cpu1",
        .cpu1_image = true,
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
            .entry_language = .zig,
            .uses = &.{},
            .rtos = true,
            .txm_module = "mod_table_m33",
        },
    },
    .{
        // The RA8P1's first dual-core app (RA8FW-496): the EK cpu1_pingpong
        // protocol, Zig on both halves, no RTOS on CPU1. Its CPU1 linker
        // script and image fragment come from the RA8P1 board layer through
        // the board fallback. Appended last so the positional picks stay put.
        .name = "cpu1_pingpong_ra8p1",
        .dir = "examples/ra8p1_foundation/cpu1_pingpong_ra8p1",
        .cpu1_image = true,
        .board = "libs/boards/ra8_board_ra8p1",
        .linker_script = "libs/boards/ra8_board_ra8p1/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
            .entry_language = .zig,
        },
    },
    .{
        // A module that calls a resident-image service through fw_rpc over
        // ThreadX queues, the resident side serving it (RA8FW-544). Appended
        // last so the positional picks stay put.
        .name = "mod_rpc_cpu1",
        .dir = "examples/rtos_modules/mod_rpc_cpu1",
        .cpu1_image = true,
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
            .entry_language = .zig,
            .uses = &.{},
            .rtos = true,
            .txm_module = "mod_rpc_m33",
            .rpc = true,
        },
    },
    .{
        // A ThreadX image on CPU0 whose one thread recurses through its
        // PSPLIM-guarded stack and reports the STKOF UsageFault on the
        // console, so the emulator can run a real firmware image through
        // RA8EMU-243 (RA8FW-503). Zig main, no C of its own; ThreadX only,
        // nothing in LIBS. Appended last so the positional picks stay put.
        .name = "rtos_stkof",
        .dir = "examples/ek_ra8d2/rtos_stkof",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .uses = &.{},
        .zig_main = "src/main.zig",
    },
    .{
        .name = "mod_reload_cpu1",
        .dir = "examples/rtos_modules/mod_reload_cpu1",
        .cpu1_image = true,
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .zig_main = "src/main.zig",
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
            .entry_language = .zig,
            .uses = &.{},
            .rtos = true,
            .txm_module = "mod_hello_m33",
        },
    },
} ++ m85_mod.apps ++ tail.apps;

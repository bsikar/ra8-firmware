//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The CPU0 ThreadX module apps: the M85 links threadx_m85_modules and carries
//! one module in `.txm_module` (RA8FW-796), plus the SD hello-world PoC that
//! reads its module off the card (RA8FW-829). Split out of app_table.zig
//! to keep that file under the line limit (RA8FW-805); app_table appends these
//! last, so the positional picks stay put.

const CrossApp = @import("app_table.zig").CrossApp;

pub const apps = [_]CrossApp{
    .{
        // The ThreadX Module Manager on CPU0: the M85 loads and runs the
        // hello-world module itself, no CPU1 image (RA8FW-795). Zig
        // throughout, so no CMakeLists. Appended last so the positional
        // picks stay put.
        .name = "mod_manager_m85",
        .dir = "examples/rtos_modules/mod_manager_m85",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .uses = &.{},
        .zig_main = "src/main.zig",
        .txm_module = "mod_hello_m33",
        .zig_main_imports = &.{.{ .name = "fw_rtos", .path = "libs/os/fw_rtos/src/root.zig" }},
    },
    .{
        // The negative case on CPU0: the M85's Module Manager starts
        // mod_fault_m33, whose store outside its MPU regions must kill only
        // the module (RA8FW-805).
        .name = "mod_fault_m85",
        .dir = "examples/rtos_modules/mod_fault_m85",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .uses = &.{},
        .zig_main = "src/main.zig",
        .txm_module = "mod_fault_m33",
        .zig_main_imports = &.{.{ .name = "fw_rtos", .path = "libs/os/fw_rtos/src/root.zig" }},
    },
    .{
        // Helium state across a kernel/module switch on CPU0 (RA8FW-821,
        // under RA8FW-428): the manager thread holds its own Q0-Q7 and VPR
        // while mod_helium_m85, built for the M85 with MVE, spins checking
        // its own.
        .name = "mod_helium_m85",
        .dir = "examples/rtos_modules/mod_helium_m85",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .uses = &.{},
        .zig_main = "src/main.zig",
        .txm_module = "mod_helium_m85",
        .zig_main_imports = &.{.{ .name = "fw_rtos", .path = "libs/os/fw_rtos/src/root.zig" }},
    },
    .{
        // The SD hello-world PoC (RA8FW-829 and RA8FW-830, under
        // RA8FW-290): the M85 reads mod_hello_m33.fwapp and
        // mod_fault_m33.fwapp (RA8FW-837) off the micro-SD card through
        // fw_fs, verifies their signatures and memory-loads them through
        // the Module Manager, so no module is packed in.
        .name = "mod_sd_hello_m85",
        .dir = "examples/rtos_modules/mod_sd_hello_m85",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{"fw_fs"},
        .zig_libraries = &.{},
        .uses = &.{},
        .zig_main = "src/main.zig",
        .zig_main_imports = &.{
            .{ .name = "appimg_verify", .dep = "fw_app", .module = "appimg_verify" },
            // The production Ed25519 backend (RA8FW-291): admission runs the
            // same export silicon will, so the example carries no crypto of
            // its own.
            .{ .name = "ed25519_backend", .dep = "fw_app", .module = "ed25519_backend" },
            // The pinned key lives in its own Secure-flash section
            // (RA8FW-291): admission reads it secure-side.
            .{ .name = "ra8_nsc_appimg_pubkey", .dep = "ra8_nsc", .module = "ra8_nsc_appimg_pubkey" },
            .{ .name = "fw_rtos", .path = "libs/os/fw_rtos/src/root.zig" },
        },
        .fwapp_modules = &.{ "mod_hello_m33", "mod_fault_m33" },
        .stack_bytes = 8192,
    },
    .{
        .name = "mod_sd_tour_m85",
        .dir = "examples/rtos_modules/mod_sd_tour_m85",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{"fw_fs"},
        .zig_libraries = &.{},
        .uses = &.{},
        .zig_main = "src/main.zig",
        .zig_main_imports = &.{
            // Both the gate and the API: one root, so appimg.zig stays in
            // a single module graph.
            .{ .name = "app_resident", .dep = "fw_app", .module = "app_resident" },
            .{ .name = "fw_rtos", .path = "libs/os/fw_rtos/src/root.zig" },
            .{ .name = "ra8_nsc_appimg_pubkey", .dep = "ra8_nsc", .module = "ra8_nsc_appimg_pubkey" },
        },
        .stack_bytes = 8192,
    },
    .{
        // A ThreadX module on each core of one image (RA8FW-843, under
        // RA8EMU-159): the M85's Module Manager runs mod_dual_client_m33 from
        // its own `.txm_module`, CPU1's runs mod_dual_server_m33 from
        // MRAM_CPU1, and the M85 module's calls cross the shared mailbox
        // block to the CPU1 module's fw_rpc server and back (RA8FW-844,
        // RA8FW-849). Once the CPU1 module faults, CPU1's resident refuses
        // calls itself through fw_rpc (RA8FW-842).
        .name = "mod_dual_mailbox",
        .dir = "examples/rtos_modules/mod_dual_mailbox",
        .cpu1_image = true,
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .uses = &.{},
        .zig_main = "src/main.zig",
        .txm_module = "mod_dual_client_m33",
        .zig_main_imports = &.{.{ .name = "fw_rtos", .path = "libs/os/fw_rtos/src/root.zig" }},
        .cpu1 = .{
            .entry_source = "src/cpu1_main.zig",
            .shared_sources = &.{},
            .linker_script = "linker_script_cpu1.ld",
            .entry_language = .zig,
            .uses = &.{},
            .rtos = true,
            .txm_module = "mod_dual_server_m33",
            .rpc = true,
        },
    },
    .{
        // The Module Manager on the RA8P1 (RA8FW-680, under RA8FW-1186):
        // the M85 carries the translation module's signed `.fwapp` in its
        // own `.txm_module` in MRAM (CrossApp.fwapp_module), admits it,
        // memory-loads it and serves the shell's calls, so the emulator can
        // run the load with no card. Zig throughout, so no CMakeLists.
        // Appended last so the positional picks stay put.
        .name = "mod_manager_ra8p1",
        .dir = "examples/ra8p1_foundation/mod_manager_ra8p1",
        .board = "libs/boards/ra8_board_ra8p1",
        .linker_script = "libs/boards/ra8_board_ra8p1/ld/linker_script.ld",
        .libraries = &.{},
        .zig_libraries = &.{},
        .uses = &.{},
        .zig_main = "src/main.zig",
        .zig_main_imports = &.{
            // Both the gate and the API: one root, so appimg.zig stays in
            // a single module graph.
            .{ .name = "app_resident", .dep = "fw_app", .module = "app_resident" },
            .{ .name = "fw_rtos", .path = "libs/os/fw_rtos/src/root.zig" },
            .{ .name = "ra8_nsc_appimg_pubkey", .dep = "ra8_nsc", .module = "ra8_nsc_appimg_pubkey" },
        },
        .fwapp_module = "mod_translate_m33",
        .stack_bytes = 8192,
    },
    .{
        // Legible touch-to-LED demo (RA8FW-1262): carries the signed
        // `mod_touch_led_m33.fwapp` in `.txm_module` MRAM, admits it under
        // display|led, reads GT911 touch via `ra8_io_bus`, and drives LED1.
        .name = "mod_touch_led_m85",
        .dir = "examples/rtos_modules/mod_touch_led_m85",
        .board = "libs/boards/ra8_board_ek_ra8d2",
        .linker_script = "libs/boards/ra8_board_ek_ra8d2/ld/linker_script.ld",
        .libraries = &.{ "ra8_board_ek_ra8d2", "ra8_io_bus" },
        .zig_libraries = &.{},
        .uses = &.{},
        .zig_main = "src/main.zig",
        .zig_main_imports = &.{
            .{ .name = "app_resident", .dep = "fw_app", .module = "app_resident" },
            .{ .name = "fw_rtos", .path = "libs/os/fw_rtos/src/root.zig" },
            .{ .name = "ra8_nsc_appimg_pubkey", .dep = "ra8_nsc", .module = "ra8_nsc_appimg_pubkey" },
        },
        .fwapp_module = "mod_touch_led_m33",
        .stack_bytes = 8192,
    },
};

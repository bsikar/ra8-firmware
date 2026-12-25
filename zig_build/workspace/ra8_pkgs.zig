//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Workspace package definitions for `ra8_*` libraries and example packages.
//! Mirrors each package's `build.zig` without root `build.zig.zon` path deps.

const std = @import("std");
const ws = @import("workspace.zig");

const Import = std.Build.Module.Import;

pub const specs: []const ws.Spec = &.{
    .{ .name = "ra8_hal", .root = "libs/hal/ra8_hal", .build_fn = buildRa8Hal },
    .{ .name = "ra8_board_ek_ra8d2", .root = "libs/boards/ra8_board_ek_ra8d2", .build_fn = buildBoardEkRa8d2 },
    .{ .name = "ra8_board_ra8p1", .root = "libs/boards/ra8_board_ra8p1", .build_fn = buildBoardRa8p1 },
    .{ .name = "ra8_io", .root = "libs/core/ra8_io", .build_fn = buildRa8Io },
    .{ .name = "ra8_dfu", .root = "libs/security/ra8_dfu", .build_fn = buildRa8Dfu },
    .{ .name = "ra8_dfu_device", .root = "libs/security/ra8_dfu_device", .build_fn = buildRa8DfuDevice },
    .{ .name = "ra8_rot", .root = "libs/security/ra8_rot", .build_fn = buildRa8Rot },
    .{ .name = "ra8_rot_launch", .root = "libs/security/ra8_rot_launch", .build_fn = buildRa8RotLaunch },
    .{ .name = "ra8_tz_secure_boot", .root = "libs/security/ra8_tz_secure_boot", .build_fn = buildTzSecureBoot },
    .{ .name = "ra8_mpu", .root = "libs/hal/ra8_mpu", .build_fn = buildRa8Mpu },
    .{ .name = "ra8_nsc", .root = "libs/security/ra8_nsc", .build_fn = buildRa8Nsc },
    .{ .name = "ra8_usb_pal", .root = "libs/drivers/ra8_usb_pal", .build_fn = buildRa8UsbPal },
    .{ .name = "ra8_usb_core", .root = "libs/drivers/ra8_usb_core", .build_fn = buildRa8UsbCore },
    .{ .name = "ra8_net_pal", .root = "libs/net/ra8_net_pal", .build_fn = buildRa8NetPal },
    .{ .name = "ra8_tcpip", .root = "libs/net/ra8_tcpip", .build_fn = buildRa8Tcpip },
    .{ .name = "ra8_ble_host", .root = "libs/net/ra8_ble_host", .build_fn = buildRa8BleHost },
    .{ .name = "ra8_sdmmc_spi", .root = "libs/drivers/ra8_sdmmc_spi", .build_fn = buildRa8SdmmcSpi },
    .{ .name = "ra8_sdfont", .root = "libs/drivers/ra8_sdfont", .build_fn = buildRa8Sdfont },
    .{ .name = "ra8_wear_level", .root = "libs/drivers/ra8_wear_level", .build_fn = buildRa8WearLevel },
    .{ .name = "ra8_c6proto", .root = "libs/net/ra8_c6proto", .build_fn = buildRa8C6proto },
    .{ .name = "ra8_devcfg", .root = "libs/drivers/ra8_devcfg", .build_fn = buildRa8Devcfg },
    .{ .name = "ra8_display_pal", .root = "libs/drivers/ra8_display_pal", .build_fn = buildRa8DisplayPal },
    .{ .name = "ra8_c6_camera_server", .root = "examples/ek_ra8d2/common/c6_camera_server", .build_fn = buildC6CamServer },
    .{ .name = "ra8_net_provision", .root = "examples/ek_ra8d2/common/network_provision", .build_fn = buildNetProvision },
    .{ .name = "ra8_example_helpers", .root = "examples/ek_ra8d2/common/example_helpers", .build_fn = buildExampleHelpers },
    .{ .name = "ra8_box_pair_zig", .root = "examples/ek_ra8d2/ra8_box_pair_zig", .build_fn = buildBoxPairZig },
};

fn isFree(pb: *ws.PkgBuilder) bool {
    return pb.target.result.os.tag == .freestanding;
}

fn freeUnwind(pb: *ws.PkgBuilder) ?std.lang.UnwindTables {
    return if (isFree(pb)) .none else null;
}

fn cm85Target(b: *std.Build) std.Build.ResolvedTarget {
    return b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
}

fn addLib(pb: *ws.PkgBuilder, name: []const u8, mod: *std.Build.Module, sections: bool, bundle_rt: bool) *std.Build.Step.Compile {
    const lib = pb.addLibrary(.{ .name = name, .linkage = .static, .root_module = mod });
    lib.bundle_compiler_rt = bundle_rt;
    if (sections) {
        lib.link_function_sections = true;
        lib.link_data_sections = true;
    }
    return lib;
}

fn addMod(pb: *ws.PkgBuilder, src: []const u8, imports: []const Import, pic: ?bool, unwind: ?std.lang.UnwindTables) *std.Build.Module {
    return pb.b.createModule(.{
        .root_source_file = pb.path(src),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = imports,
        .pic = pic,
        .unwind_tables = unwind,
    });
}

fn runModTest(pb: *ws.PkgBuilder, step: *std.Build.Step, mod: *std.Build.Module) void {
    step.dependOn(&pb.b.addRunArtifact(pb.b.addTest(.{ .root_module = mod })).step);
}

fn addImportTest(pb: *ws.PkgBuilder, step: *std.Build.Step, root: []const u8, imp_name: []const u8, imp_mod: *std.Build.Module) void {
    const tm = addMod(pb, root, &.{.{ .name = imp_name, .module = imp_mod }}, null, null);
    runModTest(pb, step, tm);
}

fn parseOfs(raw: []const u8, label: []const u8) u32 {
    if (raw.len == 0) return 0xFFFFFFFF;
    return std.fmt.parseInt(u32, raw, 0) catch {
        std.log.err("ra8_hal: -D{s}={s} is not a 32-bit hex or decimal value", .{ label, raw });
        @panic("ra8_hal: invalid OFS1 override");
    };
}

const hal_units = [_][]const u8{
    "ofs_words",          "eth",              "canfd",              "layer3_switch",
    "icu",                "iwdt",             "npu_quant",          "glcdc_gamma",
    "elc",                "epaper_devinfo",   "eth_coma",           "bscan",
    "eth_mfwd",           "fuelgauge",        "sram_security",      "bkup_security",
    "lpm_graphics",       "lpm_ulpt",         "i3c_i2c_peripheral", "ether_phy",
    "mpc",                "doc",              "cac",                "epaper_geom",
    "pwr",                "sau",              "ethosu",             "crc",
    "mipi_phy_ops",       "spi_b_dma",        "tsn",                "acmphs",
    "sci_spi",            "canfd_timing",     "dotf_power",         "usb_pvnd",
    "canfd_afl",          "cgc_eswclk",       "dac_b",              "usb_pprn",
    "canfd_frame",        "dtc",              "eth_gptp",           "etha_tas",
    "etha_stats",         "sci_dma_isr",      "ceu_init_regs",      "usb_pmsc_scsi",
    "pdm",                "spi_b_target",     "ulpt",               "poeg",
    "bkup_tamper",        "bkup",             "glcdc_layer",        "ssie_stream",
    "ipc_sem_ring",       "sdramc",           "adc_selfdiag",       "cache",
    "usb_paud",           "eth_link",         "smbus",              "usb_cdc",
    "lvd_events",         "mipi_csi_irq",     "mipi_dsi_cmd",       "mipi_csi_status",
    "mipi_csi_config",    "mipi_csi_info",    "mipi_csi_lifecycle", "mipi_dsi_lanes",
    "mipi_dsi_lifecycle", "mipi_dsi_status",  "mipi_dsi_video",     "mipi_dsi_dispatch",
    "fpu_probe",          "mipi_dsi_command", "i3c_i2c_control",    "i2c_status",
    "i2c_clock",          "mstp_ids",         "mstp",               "isr_globals",
    "i2c_config",         "exit_stop",        "forwarders",         "dma",
    "usb_phid",           "lvd_runtime",      "rmac_phy",           "rmac_mgmt",
    "dmac",               "eth_gwca_queue",   "reset",              "sci_lin",
    "usb_host_bulk",      "flash_irq",        "usb_pmsc",           "ble",
    "gpio_pins",          "isr",              "rmac_phy_drv",       "gpio",
    "dual_core",          "i2c_target",       "usb_hhub",           "usb_composite",
    "vreg",               "rsip_devsec",      "rsip_protected",     "touch",
    "sdcard",             "lpm",              "cnecc",              "lvd",
    "sram",               "pdg",              "agt",                "gpt",
    "flash_arc",          "flash_ctl",        "flash_cfgset",       "etha_cfg",
    "etha_irq",           "etha_cbs",         "etha_life",          "i3c_ctl",
    "i3c_life",           "i3c_ccc",          "i3c_xfer",           "i3c_i2c_mode",
    "i3c_ibi",            "dotf_status",      "dotf_handler",       "dotf_state",
    "dotf_life",          "dotf_region",      "dotf_ctrl",          "dotf_key",
    "eth_gwca_events",    "eth_gwca_mode",    "eth_gwca_bringup",   "eth_gwca_life",
    "rtc_events",         "rtc_stop",         "rtc_calendar",       "rtc_init",
    "eth_gwca_rx",        "eth_gwca_recv",    "eth_gwca_send",      "eth_gwca_open",
    "canfd_events",       "canfd_ctrl",       "canfd_filter",       "canfd_mode",
    "canfd_init",         "xspi_events",      "xspi_xip",           "xspi_reset",
    "xspi_init",          "xspi_cmd",         "xspi_read",          "xspi_program",
    "i2c_xfer",           "wdt_ofs",          "wdt_timing",         "wdt_subs",
    "wdt_ctrl",           "spi_b_clock",      "spi_b_events",       "spi_b_setup",
    "spi_b_xfer",         "sci_cfg",          "sci_ctl",            "drw",
    "drw_draw",           "drw_mve",          "drw_mve_blit",       "cgc",
    "adc",                "dlm",              "npu",                "npu_loader",
    "sdhi",               "flash",            "eth_core",           "rmac",
    "glcdc",              "mipi_phy",         "mipi_phy_timing",    "epaper",
    "sci",                "i3c_i2c",          "ssie",               "ipc",
    "ceu",                "vin",              "rsip",               "rsip_cipher",
    "rsip_asym",          "rsip_ecc",         "rsip_rsa",           "rsip_key_injection",
    "cgc_usb",            "usb_core",         "usb_phy",            "usb_device",
    "usb_xfer",           "usb_irq",          "usb_host_ctrl",      "usb_hhid",
    "usb_hcdc",           "usb_hcdc_ecm",     "usb_hmsc",           "usb_hmsc_enum",
    "usb_haud",           "audio_source_pdm", "camera_source_ceu",  "camera_ov5640_open",
};

fn buildRa8Hal(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const fw_if_mod = pb.dependency("if", dep_opts).module("fw_if");
    const audio_abi_mod = pb.dependency("fw_audio", dep_opts).module("audio_abi_types");
    const camera_abi_mod = pb.dependency("fw_camera", dep_opts).module("camera_abi_types");
    const ra8_ext_mod = pb.addModule("ra8_ext", .{
        .root_source_file = pb.path("src/ext/root.zig"),
    });
    const ra8_regs_mod = pb.addModule("ra8_regs", .{
        .root_source_file = pb.path("src/regs/root.zig"),
        .imports = &.{.{ .name = "ra8_ext", .module = ra8_ext_mod }},
    });
    _ = pb.addModule("ra8_hal", .{
        .root_source_file = pb.path("src/ra8_hal.zig"),
        .imports = &.{
            .{ .name = "fw_if", .module = fw_if_mod },
            .{ .name = "ra8_regs", .module = ra8_regs_mod },
        },
    });
    const opts = pb.b.addOptions();
    opts.addOption(bool, "periph_ns_alias", pb.opts.periph_ns_alias orelse false);
    opts.addOption(bool, "off_target", pb.opts.off_target orelse !isFree(pb));
    opts.addOption(bool, "insecure_stub_crypto", pb.opts.insecure_stub_crypto orelse false);
    opts.addOption(u32, "ofs1", parseOfs(pb.opts.ofs1 orelse "", "ofs1"));
    opts.addOption(u32, "ofs1_sec", parseOfs(pb.opts.ofs1_sec orelse "", "ofs1_sec"));
    opts.addOption(bool, "dlm_lockdown_opt_in", pb.opts.dlm_lockdown_opt_in orelse false);
    const opts_mod = opts.createModule();
    const unwind = freeUnwind(pb);
    const imps = &[_]Import{
        .{ .name = "ra8_hal_options", .module = opts_mod },
        .{ .name = "fw_if", .module = fw_if_mod },
        .{ .name = "audio_abi_types", .module = audio_abi_mod },
        .{ .name = "camera_abi_types", .module = camera_abi_mod },
    };
    const lib_mod = addMod(pb, "src/hal_root.zig", imps, true, unwind);
    const lib = addLib(pb, "ra8_hal", lib_mod, true, false);
    for (hal_units) |unit| {
        const umod = addMod(pb, pb.b.fmt("src/{s}.zig", .{unit}), imps, true, unwind);
        const obj = pb.b.addObject(.{ .name = pb.b.fmt("ra8_hal_{s}", .{unit}), .root_module = umod });
        obj.bundle_compiler_rt = false;
        obj.link_function_sections = true;
        obj.link_data_sections = true;
        lib.root_module.addObject(obj);
    }
    if (!isFree(pb)) {
        const arm_mod = pb.b.createModule(.{
            .root_source_file = pb.path("tests/regs_freestanding_check.zig"),
            .target = cm85Target(pb.b),
            .optimize = .ReleaseSmall,
            .imports = &.{.{ .name = "ra8_regs", .module = ra8_regs_mod }},
        });
        const arm_lib = pb.addLibrary(.{
            .name = "ra8_regs_freestanding_check",
            .linkage = .static,
            .root_module = arm_mod,
        });
        arm_lib.bundle_compiler_rt = false;
        const freestanding_step = pb.addStep(
            "freestanding-check",
            "Verify pure-Zig thumb-freestanding-eabihf Cortex-M85 ra8_regs compilation",
        );
        freestanding_step.dependOn(&arm_lib.step);
        const test_step = pb.addStep("test", "Run pure-Zig ra8_regs unit and parity tests");
        addImportTest(pb, test_step, "tests/regs.zig", "ra8_regs", ra8_regs_mod);
        addImportTest(pb, test_step, "tests/regs_parity.zig", "ra8_regs", ra8_regs_mod);
    }
}

fn buildBoardEkRa8d2(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
        .{ .name = "ra8_hal", .module = pb.dependency("ra8_hal", dep_opts).module("ra8_hal") },
        .{ .name = "fw_if_api", .module = pb.dependency("if", dep_opts).module("fw_if_api") },
        .{ .name = "if_ra8_cgc", .module = pb.dependency("if_ra8_cgc", dep_opts).module("if_ra8_cgc") },
        .{ .name = "if_ra8_gpt", .module = pb.dependency("if_ra8_gpt", dep_opts).module("if_ra8_gpt") },
    };
    _ = pb.addModule("ra8_board_ek_ra8d2", .{
        .root_source_file = pb.path("src/ra8_board_ek_ra8d2.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const opts = pb.b.addOptions();
    opts.addOption(bool, "boot_cache_mpu", pb.opts.boot_cache_mpu orelse false);
    const lib_mod = addMod(pb, "src/root.zig", imps, true, null);
    lib_mod.addOptions("build_config", opts);
    _ = addLib(pb, "ra8_board_ek_ra8d2", lib_mod, true, !isFree(pb));
}

fn buildBoardRa8p1(pb: *ws.PkgBuilder) void {
    const hal_mod = pb.dependency("ra8_hal", .{ .target = pb.target, .optimize = pb.optimize }).module("ra8_hal");
    const opts = pb.b.addOptions();
    opts.addOption([]const u8, "abi_prefix", pb.opts.abi_prefix orelse "ra8_");
    _ = pb.addModule("ra8_board_ra8p1", .{
        .root_source_file = pb.path("src/zig_api.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const lib_mod = addMod(pb, "src/root.zig", &.{.{ .name = "ra8_hal", .module = hal_mod }}, true, null);
    lib_mod.addOptions("build_config", opts);
    _ = addLib(pb, "ra8_board_ra8p1", lib_mod, false, !isFree(pb));
}

fn buildRa8Io(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const fw_if_mod = pb.dependency("if", dep_opts).module("fw_if");
    const fs_mod = pb.dependency("fw_fs", dep_opts).module("fw_fs");
    const compress_mod = pb.dependency("fw_compress", dep_opts).module("fw_compress");
    const ra8_io_mod = pb.addModule("ra8_io", .{ .root_source_file = pb.path("src/ra8_io.zig") });
    const unwind = freeUnwind(pb);
    const units = pb.opts.units orelse "all";
    const root_src: []const u8 = if (std.mem.eql(u8, units, "stream")) "src/root_stream.zig" else "src/root.zig";
    const root = addMod(pb, root_src, &.{.{ .name = "fw_if", .module = fw_if_mod }}, true, unwind);
    _ = addLib(pb, "ra8_io", root, true, false);
    const vfs_mod = addMod(pb, "src/ra8_vfs_compress.zig", &.{
        .{ .name = "fw_fs", .module = fs_mod },
        .{ .name = "ra8_io", .module = ra8_io_mod },
        .{ .name = "fw_compress", .module = compress_mod },
    }, true, unwind);
    _ = addLib(pb, "vfs_compress", vfs_mod, true, false);
}

const dfu_units = [_]struct { name: []const u8, imports: []const []const u8 }{
    .{ .name = "crc32", .imports = &.{} },
    .{ .name = "err", .imports = &.{} },
    .{ .name = "image", .imports = &.{} },
    .{ .name = "launch", .imports = &.{"image"} },
    .{ .name = "slot", .imports = &.{} },
    .{ .name = "program", .imports = &.{ "image", "slot" } },
    .{ .name = "boot_state", .imports = &.{ "crc32", "image", "slot" } },
    .{ .name = "proto", .imports = &.{} },
    .{ .name = "tune", .imports = &.{} },
    .{ .name = "hal", .imports = &.{"err"} },
    .{ .name = "control", .imports = &.{ "err", "hal", "proto", "tune" } },
    .{ .name = "attach", .imports = &.{ "control", "err", "hal", "proto", "tune" } },
    .{ .name = "status", .imports = &.{ "err", "hal", "proto", "tune" } },
    .{ .name = "download", .imports = &.{ "err", "hal", "proto", "status" } },
    .{ .name = "verify", .imports = &.{ "download", "err", "hal", "proto" } },
    .{ .name = "session", .imports = &.{ "attach", "control", "download", "err", "hal", "proto", "verify" } },
};

fn buildRa8Dfu(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const core_mod = pb.dependency("fw_core", dep_opts).module("fw_core");
    const hal_mod = pb.dependency("ra8_hal", dep_opts).module("ra8_hal");
    const upd = pb.dependency("fw_update", dep_opts);
    var mods = std.StringHashMap(*std.Build.Module).init(pb.b.allocator);
    inline for (dfu_units) |u| {
        const m = addMod(pb, pb.b.fmt("src/internal/{s}.zig", .{u.name}), &.{}, null, null);
        for (u.imports) |imp| m.addImport(imp, mods.get(imp).?);
        if (std.mem.eql(u8, u.name, "hal")) {
            m.addImport("fw_core", core_mod);
            m.addImport("ra8_hal", hal_mod);
        }
        mods.put(u.name, m) catch @panic("OOM");
    }
    const facade = pb.addModule("ra8_dfu", .{
        .root_source_file = pb.path("src/ra8_dfu.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    inline for (.{ "crc32", "image", "slot" }) |n| facade.addImport(n, mods.get(n).?);
    const dfu_pipe = addMod(pb, "src/internal/dfu_pipeline.zig", &.{
        .{ .name = "err", .module = mods.get("err").? },
        .{ .name = "image", .module = mods.get("image").? },
        .{ .name = "program", .module = mods.get("program").? },
        .{ .name = "slot", .module = mods.get("slot").? },
        .{ .name = "upd_err", .module = upd.module("err") },
        .{ .name = "pipeline", .module = upd.module("pipeline") },
        .{ .name = "upd_session", .module = upd.module("session") },
        .{ .name = "bundle", .module = upd.module("bundle") },
    }, null, null);
    const abi = addMod(pb, "src/dfu_host.zig", &.{}, null, null);
    inline for (.{ "err", "hal", "proto", "session" }) |n| abi.addImport(n, mods.get(n).?);
    const boot_abi = addMod(pb, "src/dfu_boot.zig", &.{}, null, null);
    inline for (.{ "crc32", "image", "slot" }) |n| boot_abi.addImport(n, mods.get(n).?);
    const launch_abi = addMod(pb, "src/launch.zig", &.{
        .{ .name = "image", .module = mods.get("image").? },
        .{ .name = "launch", .module = mods.get("launch").? },
        .{ .name = "ra8_hal", .module = hal_mod },
    }, null, null);
    const mram_port = addMod(pb, "src/mram_port.zig", &.{
        .{ .name = "err", .module = mods.get("err").? },
        .{ .name = "program", .module = mods.get("program").? },
        .{ .name = "ra8_hal", .module = hal_mod },
    }, null, null);
    const prog_abi = addMod(pb, "src/program.zig", &.{
        .{ .name = "mram_port", .module = mram_port },
        .{ .name = "dfu_pipeline", .module = dfu_pipe },
        .{ .name = "upd_session", .module = upd.module("session") },
    }, null, null);
    inline for (.{ "crc32", "err", "image", "program", "slot" }) |n| prog_abi.addImport(n, mods.get(n).?);
    const bs_abi = addMod(pb, "src/boot_state.zig", &.{
        .{ .name = "boot_state", .module = mods.get("boot_state").? },
        .{ .name = "err", .module = mods.get("err").? },
        .{ .name = "slot", .module = mods.get("slot").? },
        .{ .name = "mram_port", .module = mram_port },
        .{ .name = "dfu_pipeline", .module = dfu_pipe },
    }, null, null);
    const root_mod = addMod(pb, "src/root.zig", &.{
        .{ .name = "dfu_host", .module = abi },
        .{ .name = "dfu_boot", .module = boot_abi },
        .{ .name = "launch", .module = launch_abi },
        .{ .name = "program", .module = prog_abi },
        .{ .name = "boot_state", .module = bs_abi },
    }, null, null);
    _ = addLib(pb, "ra8_dfu", root_mod, true, !isFree(pb));
    const boot_root = addMod(pb, "src/boot_root.zig", &.{
        .{ .name = "dfu_boot", .module = boot_abi },
        .{ .name = "launch", .module = launch_abi },
        .{ .name = "program", .module = prog_abi },
        .{ .name = "boot_state", .module = bs_abi },
    }, null, null);
    _ = addLib(pb, "ra8_dfu_boot", boot_root, true, !isFree(pb));
}

fn buildRa8DfuDevice(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const dfu_mod = pb.dependency("ra8_dfu", dep_opts).module("ra8_dfu");
    const hal_mod = pb.dependency("ra8_hal", dep_opts).module("ra8_hal");
    const device = addMod(pb, "src/internal/device.zig", &.{}, null, null);
    const usbx = addMod(pb, "src/internal/usbx.zig", &.{}, null, null);
    const abi = addMod(pb, "src/device.zig", &.{
        .{ .name = "device", .module = device },
        .{ .name = "usbx", .module = usbx },
        .{ .name = "ra8_dfu", .module = dfu_mod },
        .{ .name = "ra8_hal", .module = hal_mod },
    }, null, null);
    const root_mod = pb.addModule("ra8_dfu_device", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "device_api", .module = abi }},
    });
    _ = addLib(pb, "ra8_dfu_device", root_mod, true, !isFree(pb));
}

fn buildRa8Rot(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const core_mod = pb.dependency("fw_core", dep_opts).module("fw_core");
    const hal_mod = pb.dependency("ra8_hal", dep_opts).module("ra8_hal");
    const psa_mod = pb.dependency("fw_crypto", dep_opts).module("fw_crypto");
    const facade = pb.addModule("ra8_rot", .{
        .root_source_file = pb.path("src/ra8_rot.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const root_mod = addMod(pb, "src/root.zig", &.{}, null, null);
    const units = [_]struct { name: []const u8, abi: []const u8 }{
        .{ .name = "rot", .abi = "src/rot.zig" },
        .{ .name = "antirollback", .abi = "src/antirollback.zig" },
        .{ .name = "enc_key", .abi = "src/enc_key.zig" },
        .{ .name = "dfu_decrypt", .abi = "src/dfu_decrypt.zig" },
    };
    var enc_key: ?*std.Build.Module = null;
    var rot_api: ?*std.Build.Module = null;
    var enc_key_api: ?*std.Build.Module = null;
    inline for (units) |u| {
        const logic = addMod(pb, pb.b.fmt("src/internal/{s}.zig", .{u.name}), &.{}, null, null);
        if (comptime std.mem.eql(u8, u.name, "enc_key")) enc_key = logic;
        if (comptime std.mem.eql(u8, u.name, "dfu_decrypt")) logic.addImport("enc_key", enc_key.?);
        const abi = addMod(pb, u.abi, &.{
            .{ .name = u.name, .module = logic },
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "ra8_hal", .module = hal_mod },
            .{ .name = "fw_crypto", .module = psa_mod },
            .{ .name = "ra8_rot", .module = facade },
        }, null, null);
        if (comptime std.mem.eql(u8, u.name, "rot")) rot_api = abi;
        if (comptime std.mem.eql(u8, u.name, "enc_key")) enc_key_api = abi;
        if (comptime std.mem.eql(u8, u.name, "dfu_decrypt")) {
            abi.addImport("enc_key", enc_key.?);
            abi.addImport("rot_api", rot_api.?);
            abi.addImport("enc_key_api", enc_key_api.?);
        }
        root_mod.addImport(pb.b.fmt("{s}_api", .{u.name}), abi);
        root_mod.addImport(u.name, logic);
    }
    _ = addLib(pb, "ra8_rot", root_mod, true, !isFree(pb));
}

fn buildRa8RotLaunch(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const dfu_mod = pb.dependency("ra8_dfu", dep_opts).module("ra8_dfu");
    const rot_mod = pb.dependency("ra8_rot", dep_opts).module("ra8_rot");
    const logic = addMod(pb, "src/internal/launch_gate.zig", &.{}, null, null);
    const abi = addMod(pb, "src/launch_gate.zig", &.{
        .{ .name = "launch_gate", .module = logic },
        .{ .name = "ra8_dfu", .module = dfu_mod },
        .{ .name = "ra8_rot", .module = rot_mod },
    }, null, null);
    const root_mod = pb.addModule("ra8_rot_launch", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "launch_gate_api", .module = abi }},
    });
    _ = addLib(pb, "ra8_rot_launch", root_mod, false, !isFree(pb));
}

fn buildTzSecureBoot(pb: *ws.PkgBuilder) void {
    _ = pb.addModule("ra8_tz_secure_boot", .{
        .root_source_file = pb.path("src/ra8_tz_secure_boot.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const hal_mod = pb.dependency("ra8_hal", .{ .target = pb.target, .optimize = pb.optimize }).module("ra8_hal");
    const regs = pb.addModule("tz_regs", .{ .root_source_file = pb.path("src/internal/regs.zig") });
    _ = pb.addModule("ns_rot_header", .{
        .root_source_file = pb.path("ns/ra8_ns_rot_header.zig"),
        .imports = &.{.{ .name = "tz_regs", .module = regs }},
    });
    const opts = pb.b.addOptions();
    opts.addOption(bool, "root_of_trust", pb.opts.enable_root_of_trust orelse false);
    opts.addOption(bool, "host_capture", pb.opts.host_capture orelse false);
    const lib_mod = addMod(pb, "src/tz_secure_boot.zig", &.{.{ .name = "ra8_hal", .module = hal_mod }}, true, null);
    lib_mod.addOptions("build_options", opts);
    _ = addLib(pb, "ra8_tz_secure_boot", lib_mod, false, !isFree(pb));
}

fn buildRa8Mpu(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
        .{ .name = "ra8_hal", .module = pb.dependency("ra8_hal", dep_opts).module("ra8_hal") },
    };
    const opts = pb.b.addOptions();
    opts.addOption(bool, "off_target", pb.opts.off_target orelse !isFree(pb));
    _ = pb.addModule("ra8_mpu", .{
        .root_source_file = pb.path("src/ra8_mpu.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const lib_mod = addMod(pb, "src/mpu.zig", imps, true, null);
    lib_mod.addOptions("build_config", opts);
    _ = addLib(pb, "ra8_mpu", lib_mod, false, !isFree(pb));
    const test_step = pb.addStep("test", "Run Zig ra8_mpu tests");
    runModTest(pb, test_step, addMod(pb, "src/internal/root.zig", &.{}, null, null));
    const abi = addMod(pb, "src/mpu.zig", imps, null, null);
    abi.addOptions("build_config", opts);
    addImportTest(pb, test_step, "tests/abi.zig", "abi", abi);
}

const nsc_all_modules = [_][]const u8{
    "cgc",       "comms", "drw", "dualcore", "eth",   "io",
    "key_vault", "log",   "lpm", "ota",      "panel", "periph_init",
    "wdt",       "xspi",
};

fn buildRa8Nsc(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
        .{ .name = "ra8_hal", .module = pb.dependency("ra8_hal", dep_opts).module("ra8_hal") },
        .{ .name = "ra8_board_ek_ra8d2", .module = pb.dependency("ra8_board_ek_ra8d2", dep_opts).module("ra8_board_ek_ra8d2") },
        .{ .name = "ra8_net_pal", .module = pb.dependency("ra8_net_pal", dep_opts).module("ra8_net_pal") },
        .{ .name = "fw_secure_app", .module = pb.dependency("fw_secure_app", dep_opts).module("fw_secure_app") },
        .{ .name = "fw_wdt_supervisor", .module = pb.dependency("fw_wdt_supervisor", dep_opts).module("fw_wdt_supervisor") },
    };
    const opts = pb.b.addOptions();
    opts.addOption(bool, "trust_zone", pb.opts.trust_zone orelse false);
    opts.addOption(bool, "app_uart_log", pb.opts.app_uart_log orelse false);
    opts.addOption(bool, "has_ek_ra8d2_panel", pb.opts.has_ek_ra8d2_panel orelse true);
    opts.addOption(bool, "full_nsc_surface", pb.opts.full_nsc_surface orelse true);
    opts.addOption([]const []const u8, "modules", &nsc_all_modules);
    const nsc_mod = pb.addModule("ra8_nsc", .{
        .imports = imps,
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = if (isFree(pb)) null else true,
        .unwind_tables = freeUnwind(pb),
    });
    nsc_mod.addOptions("nsc_options", opts);
    _ = addLib(pb, "ra8_nsc", nsc_mod, false, !isFree(pb));
    const pubkey_prod = pb.opts.production_build orelse false;
    const pubkey_allow_test = pb.opts.allow_test_signing_key orelse !pubkey_prod;
    const key_opts = pb.b.addOptions();
    key_opts.addOption(bool, "production_build", pubkey_prod);
    key_opts.addOption(bool, "allow_test_key", pubkey_allow_test);
    key_opts.addOption(?[]const u8, "configured_pubkey_hex", pb.opts.appimg_pubkey_hex);
    const pubkey_export = pb.addModule("ra8_nsc_appimg_pubkey", .{ .root_source_file = pb.path("src/ra8_nsc_appimg_pubkey.zig") });
    pubkey_export.addOptions("appimg_key_options", key_opts);
    _ = pb.addModule("ra8_nsc_appimg_verify_facade", .{ .root_source_file = pb.path("src/ra8_nsc_appimg_verify_facade.zig") });
    _ = addLib(pb, "ra8_nsc_appimg", addMod(pb, "src/ra8_nsc_appimg_verify.zig", &.{}, true, null), false, !isFree(pb));
    const pubkey_lib_mod = addMod(pb, "src/ra8_nsc_appimg_pubkey.zig", &.{}, true, null);
    pubkey_lib_mod.addOptions("appimg_key_options", key_opts);
    _ = addLib(pb, "ra8_nsc_appimg_pubkey", pubkey_lib_mod, false, !isFree(pb));
}

fn buildRa8UsbPal(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    _ = pb.addModule("ra8_usb_pal", .{
        .root_source_file = pb.path("src/ra8_usb_pal.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
        .{ .name = "ra8_hal", .module = pb.dependency("ra8_hal", dep_opts).module("ra8_hal") },
    };
    _ = addLib(pb, "ra8_usb_pal", addMod(pb, "src/usb_pal.zig", imps, true, null), false, !isFree(pb));
    const test_step = pb.addStep("test", "Run Zig ra8_usb_pal tests");
    runModTest(pb, test_step, addMod(pb, "src/internal/root.zig", &.{}, null, null));
    {
        const wf = pb.b.addWriteFiles();
        const stub_src = wf.add("usb_pal_inline_stubs.zig",
            \\pub export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
            \\pub export fn ra8_log_emit_error_val(_: [*:0]const u8, _: [*:0]const u8, _: u32) callconv(.c) void {}
            \\pub export fn ra8_log_emit_info(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
            \\pub export fn ra8_usb_device_init(_: u8) callconv(.c) u16 { return 0; }
            \\pub export fn ra8_usb_device_deinit(_: u8) callconv(.c) u16 { return 0; }
            \\pub export fn ra8_usb_device_attach(_: u8, _: bool) callconv(.c) u16 { return 0; }
            \\pub export fn ra8_usb_attach_handler(_: u8, _: ?*const anyopaque, _: ?*anyopaque) callconv(.c) u16 { return 0; }
            \\
        );
        const inline_tests = pb.b.addTest(.{ .root_module = addMod(pb, "src/usb_pal.zig", imps, null, null) });
        inline_tests.root_module.addObject(pb.b.addObject(.{
            .name = "usb_pal_inline_stubs",
            .root_module = pb.b.createModule(.{
                .root_source_file = stub_src,
                .target = pb.target,
                .optimize = pb.optimize,
            }),
        }));
        test_step.dependOn(&pb.b.addRunArtifact(inline_tests).step);
    }
    addImportTest(pb, test_step, "tests/abi.zig", "abi", addMod(pb, "src/usb_pal.zig", imps, null, null));
    addImportTest(pb, test_step, "tests/desc_abi.zig", "desc_abi", addMod(pb, "src/usb_desc.zig", &.{}, null, null));
    addImportTest(pb, test_step, "tests/compose_abi.zig", "compose_abi", addMod(pb, "src/usb_compose.zig", &.{}, null, null));
    addImportTest(pb, test_step, "tests/device_open_abi.zig", "open_abi", addMod(pb, "src/usb_device_open.zig", &.{}, null, null));
}

fn buildRa8UsbCore(pb: *ws.PkgBuilder) void {
    const free = isFree(pb);
    const usb_types = pb.addModule("usb_types", .{
        .root_source_file = pb.path("src/usb_types.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const usb_mod = pb.addModule("ra8_usb_core", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = if (!free) true else null,
    });
    _ = addLib(pb, "ra8_usb_core", usb_mod, true, !free);
    const compat = addMod(pb, "src/usb_runtime.zig", &.{
        .{ .name = "ra8_usb_core", .module = usb_mod },
        .{ .name = "usb_types", .module = usb_types },
    }, if (!free) true else null, freeUnwind(pb));
    _ = addLib(pb, "ra8_usb_core_runtime", compat, true, !free);
}

fn buildRa8NetPal(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    _ = pb.addModule("ra8_net_pal", .{
        .root_source_file = pb.path("src/ra8_net_pal.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
        .{ .name = "ra8_hal", .module = pb.dependency("ra8_hal", dep_opts).module("ra8_hal") },
    };
    _ = addLib(pb, "ra8_net_pal", addMod(pb, "src/net_pal.zig", imps, true, null), false, !isFree(pb));
    const test_step = pb.addStep("test", "Run Zig ra8_net_pal tests");
    runModTest(pb, test_step, addMod(pb, "src/internal/root.zig", &.{}, null, null));
    addImportTest(pb, test_step, "tests/abi.zig", "abi", addMod(pb, "src/net_pal.zig", imps, null, null));
}

fn buildRa8Tcpip(pb: *ws.PkgBuilder) void {
    const free = isFree(pb);
    const nt = pb.addModule("net_types", .{
        .root_source_file = pb.path("src/net_types.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    _ = pb.addModule("nx_ether_common", .{
        .root_source_file = pb.path("src/nx_ether_common.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "net_types", .module = nt }},
    });
    const mod = pb.addModule("ra8_tcpip", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = if (!free) true else null,
    });
    _ = addLib(pb, "ra8_tcpip", mod, true, !free);
    const compat = addMod(pb, "src/net_runtime.zig", &.{
        .{ .name = "ra8_tcpip", .module = mod },
        .{ .name = "net_types", .module = nt },
    }, if (!free) true else null, freeUnwind(pb));
    _ = addLib(pb, "ra8_tcpip_runtime", compat, true, !free);
}

fn buildRa8BleHost(pb: *ws.PkgBuilder) void {
    const free = isFree(pb);
    const pic: ?bool = if (!free) true else null;
    const unwind = freeUnwind(pb);
    const ble_mod = pb.addModule("ra8_ble_host", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    _ = addLib(pb, "ra8_ble_host", addMod(pb, "src/root.zig", &.{}, pic, null), true, !free);
    const compat = addMod(pb, "src/runtime.zig", &.{.{ .name = "ra8_ble_host", .module = ble_mod }}, pic, unwind);
    _ = addLib(pb, "ra8_ble_host_runtime", compat, true, !free);
    const c6link = addMod(pb, "src/ble_hci_c6link.zig", &.{}, pic, unwind);
    _ = addLib(pb, "ra8_nimble_c6link", c6link, true, !free);
    if (!free) {
        _ = addLib(pb, "ra8_nimble_host_port", addMod(pb, "src/ble_hci_ra8_ble.zig", &.{}, true, null), false, true);
    }
}

fn buildRa8SdmmcSpi(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
        .{ .name = "ra8_hal", .module = pb.dependency("ra8_hal", dep_opts).module("ra8_hal") },
    };
    _ = pb.addModule("ra8_sdmmc_spi", .{
        .root_source_file = pb.path("src/ra8_sdmmc_spi.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    _ = addLib(pb, "ra8_sdmmc_spi", addMod(pb, "src/sdmmc_spi.zig", imps, true, null), false, !isFree(pb));
    const test_step = pb.addStep("test", "Run Zig ra8_sdmmc_spi tests");
    {
        const wf = pb.b.addWriteFiles();
        const stub_src = wf.add("sdmmc_inline_stubs.zig",
            \\pub export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
            \\pub export fn ra8_log_emit_error_val(_: [*:0]const u8, _: [*:0]const u8, _: u32) callconv(.c) void {}
            \\pub export fn ra8_pfs_route_peripheral() callconv(.c) u16 { return 0; }
            \\pub export fn ra8_sci_spi_set_clock() callconv(.c) u16 { return 0; }
            \\pub export fn ra8_sci_spi_xfer() callconv(.c) u16 { return 0; }
            \\pub export fn ra8_pin_interface_default() callconv(.c) ?*const anyopaque { return null; }
            \\pub export fn ra8_sci_spi_init() callconv(.c) u16 { return 0; }
            \\
        );
        const inline_tests = pb.b.addTest(.{ .root_module = addMod(pb, "src/sdmmc_spi.zig", imps, null, null) });
        inline_tests.root_module.addObject(pb.b.addObject(.{
            .name = "sdmmc_inline_stubs",
            .root_module = pb.b.createModule(.{
                .root_source_file = stub_src,
                .target = pb.target,
                .optimize = pb.optimize,
            }),
        }));
        test_step.dependOn(&pb.b.addRunArtifact(inline_tests).step);
    }
    const abi = addMod(pb, "src/sdmmc_spi.zig", imps, null, null);
    for ([_][]const u8{ "tests/internal.zig", "tests/abi.zig", "tests/driver.zig" }) |tf| {
        addImportTest(pb, test_step, tf, "abi", abi);
    }
}

fn buildRa8Sdfont(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const imps = &[_]Import{
        .{ .name = "ra8_hal", .module = pb.dependency("ra8_hal", dep_opts).module("ra8_hal") },
        .{ .name = "ra8_sdmmc_spi", .module = pb.dependency("ra8_sdmmc_spi", dep_opts).module("ra8_sdmmc_spi") },
        .{ .name = "fw_fs", .module = pb.dependency("fw_fs", dep_opts).module("fw_fs") },
    };
    _ = pb.addModule("ra8_sdfont", .{ .root_source_file = pb.path("src/internal/root.zig") });
    _ = addLib(pb, "ra8_sdfont", addMod(pb, "src/ra8_sdfont.zig", imps, true, null), false, !isFree(pb));
}

fn buildRa8WearLevel(pb: *ws.PkgBuilder) void {
    const free = isFree(pb);
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const fw_core_mod = pb.dependency("fw_core", dep_opts).module("fw_core");
    const fw_fs_mod = pb.dependency("fw_fs", dep_opts).module("fw_fs");
    const hal_dep = pb.dependency("ra8_hal", dep_opts);
    const hal_mod = hal_dep.module("ra8_hal");
    const ra8_regs_mod = hal_dep.module("ra8_regs");
    const core_mod = pb.addModule("ra8_wear_level", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const lx_mod = addMod(pb, "src/nor_flash_api.zig", &.{.{ .name = "ra8_wear_level", .module = core_mod }}, true, null);
    _ = addLib(pb, "ra8_wear_level_nor", lx_mod, true, !free);
    const fs_imps = &[_]Import{
        .{ .name = "fw_core", .module = fw_core_mod },
        .{ .name = "fw_fs", .module = fw_fs_mod },
    };
    _ = addLib(pb, "ra8_lx_fs_backend", addMod(pb, "src/lx_fs_backend.zig", fs_imps, true, null), true, !free);
    const xspi_mod = addMod(pb, "src/lx_nor_driver_ra8_xspi.zig", &.{
        .{ .name = "fw_core", .module = fw_core_mod },
        .{ .name = "ra8_hal", .module = hal_mod },
        .{ .name = "ra8_regs", .module = ra8_regs_mod },
    }, null, null);
    const xspi_obj = pb.b.addObject(.{ .name = "ra8_lx_nor_driver_ra8_xspi_check", .root_module = xspi_mod });
    const test_step = pb.addStep("test", "Run ra8_wear_level tests");
    test_step.dependOn(&xspi_obj.step);
    runModTest(pb, test_step, core_mod);
    const abi_tmod = addMod(pb, "src/levelx_api.zig", &.{.{ .name = "ra8_wear_level", .module = core_mod }}, null, null);
    for ([_][]const u8{
        "tests/nor.zig",           "tests/nand.zig",
        "tests/fault.zig",         "tests/c_abi.zig",
        "tests/power_cut_10k.zig", "tests/wear_bbt_enospc.zig",
    }) |tf| {
        const tm = addMod(pb, tf, &.{
            .{ .name = "ra8_wear_level", .module = core_mod },
            .{ .name = "c_abi", .module = abi_tmod },
        }, null, null);
        runModTest(pb, test_step, tm);
    }
    const pt_be = addMod(pb, "src/lx_fs_backend.zig", fs_imps, null, null);
    const pt_mod = addMod(pb, "tests/levelx_port.zig", &.{
        .{ .name = "fw_core", .module = fw_core_mod },
        .{ .name = "fw_fs", .module = fw_fs_mod },
        .{ .name = "lx_fs_backend", .module = pt_be },
    }, null, null);
    runModTest(pb, test_step, pt_mod);
}

const c6_units = [_]struct { name: []const u8, source: []const u8, needs_tx: bool = false, host: bool = true }{
    .{ .name = "pins", .source = "src/ra8_esp_hosted_pins.zig" },
    .{ .name = "fmt", .source = "src/ra8_esp_hosted_fmt.zig" },
    .{ .name = "log", .source = "src/ra8_esp_hosted_log.zig" },
    .{ .name = "osi_absent", .source = "src/ra8_esp_hosted_osi_absent.zig" },
    .{ .name = "spi", .source = "src/ra8_esp_hosted_spi.zig" },
    .{ .name = "gpio_edge", .source = "src/ra8_esp_hosted_gpio_edge.zig", .needs_tx = true },
    .{ .name = "gpio", .source = "src/ra8_esp_hosted_gpio.zig" },
    .{ .name = "rtos_pool", .source = "src/ra8_esp_hosted_rtos_pool.zig", .needs_tx = true },
    .{ .name = "rtos_sync", .source = "src/ra8_esp_hosted_rtos_sync.zig", .needs_tx = true },
    .{ .name = "rtos", .source = "src/ra8_esp_hosted_rtos.zig", .needs_tx = true },
    .{ .name = "osi", .source = "src/ra8_esp_hosted_osi.zig" },
    .{ .name = "port", .source = "src/ra8_esp_hosted_port.zig" },
    .{ .name = "c6link", .source = "src/ra8_esp_hosted_c6link.zig", .host = false },
};

fn buildC6PortArchive(pb: *ws.PkgBuilder, name: []const u8, include_target_only: bool) *std.Build.Step.Compile {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const unwind = freeUnwind(pb);
    const abi = addMod(pb, "src/esp_hosted_types.zig", &.{
        .{ .name = "err", .module = pb.dependency("fw_core", dep_opts).module("err") },
        .{ .name = "ra8_regs", .module = pb.dependency("ra8_hal", dep_opts).module("ra8_regs") },
    }, true, unwind);
    const tx = addMod(pb, "src/esp_hosted_tx.zig", &.{}, true, unwind);
    const lib = addLib(pb, name, addMod(pb, "src/esp_hosted_root.zig", &.{}, true, unwind), true, false);
    for (c6_units) |spec| {
        if (!include_target_only and !spec.host) continue;
        const m = addMod(pb, spec.source, &.{.{ .name = "esp_hosted_types", .module = abi }}, true, unwind);
        if (spec.needs_tx) m.addImport("esp_hosted_tx", tx);
        const obj = pb.b.addObject(.{ .name = pb.b.fmt("{s}_{s}", .{ name, spec.name }), .root_module = m });
        obj.bundle_compiler_rt = false;
        obj.link_function_sections = true;
        obj.link_data_sections = true;
        lib.root_module.addObject(obj);
    }
    return lib;
}

fn buildRa8C6proto(pb: *ws.PkgBuilder) void {
    const free = isFree(pb);
    const unwind = freeUnwind(pb);
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const c6proto_mod = pb.dependency("fw_c6link", dep_opts).module("c6proto");
    const rpc_types = pb.addModule("rpc_types", .{
        .root_source_file = pb.path("src/rpc_types.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .unwind_tables = unwind,
    });
    const mod = pb.addModule("ra8_c6proto", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .unwind_tables = unwind,
        .imports = &.{
            .{ .name = "c6proto", .module = c6proto_mod },
            .{ .name = "rpc_types", .module = rpc_types },
        },
    });
    _ = addLib(pb, "ra8_c6proto", mod, true, false);
    if (free) {
        _ = buildC6PortArchive(pb, "ra8_esp_hosted_port", true);
    } else {
        _ = buildC6PortArchive(pb, "ra8_esp_hosted_host", false);
        const test_step = pb.addStep("test", "Run ra8_c6proto tests");
        runModTest(pb, test_step, mod);
        addImportTest(pb, test_step, "tests/fuzz.zig", "ra8_c6proto", mod);
        addImportTest(pb, test_step, "tests/rpc_codec.zig", "ra8_c6proto", mod);
        const esph_abi = addMod(pb, "src/esp_hosted_types.zig", &.{
            .{ .name = "err", .module = pb.dependency("fw_core", dep_opts).module("err") },
            .{ .name = "ra8_regs", .module = pb.dependency("ra8_hal", dep_opts).module("ra8_regs") },
        }, true, null);
        const esph_tx = addMod(pb, "src/esp_hosted_tx.zig", &.{}, true, null);
        const esph = addMod(pb, "tests/esp_hosted_unit.zig", &.{}, null, null);
        esph.link_libc = true;
        for ([_][]const u8{ "pins", "fmt", "rtos", "port" }) |uname| {
            for (c6_units) |spec| {
                if (!std.mem.eql(u8, spec.name, uname)) continue;
                const um = addMod(pb, spec.source, &.{.{ .name = "esp_hosted_types", .module = esph_abi }}, true, null);
                if (spec.needs_tx) um.addImport("esp_hosted_tx", esph_tx);
                esph.addImport(uname, um);
            }
        }
        runModTest(pb, test_step, esph);
    }
}

fn buildRa8Devcfg(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
        .{ .name = "ra8_hal", .module = pb.dependency("ra8_hal", dep_opts).module("ra8_hal") },
    };
    const opts = pb.b.addOptions();
    const off_target = pb.opts.off_target orelse !isFree(pb);
    opts.addOption(bool, "off_target", off_target);
    opts.addOption(bool, "enable_test_hooks", pb.opts.enable_test_hooks orelse off_target);
    _ = pb.addModule("ra8_devcfg", .{
        .root_source_file = pb.path("src/ra8_devcfg.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
    });
    const lib_mod = addMod(pb, "src/devcfg.zig", imps, true, null);
    lib_mod.addOptions("build_config", opts);
    _ = addLib(pb, "ra8_devcfg", lib_mod, false, !isFree(pb));
}

fn buildRa8DisplayPal(pb: *ws.PkgBuilder) void {
    const free = isFree(pb);
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const imps = &[_]Import{
        .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
        .{ .name = "ra8_hal", .module = pb.dependency("ra8_hal", dep_opts).module("ra8_hal") },
        .{ .name = "ra8_board_ek_ra8d2", .module = pb.dependency("ra8_board_ek_ra8d2", dep_opts).module("ra8_board_ek_ra8d2") },
    };
    const opts = pb.b.addOptions();
    opts.addOption(bool, "off_target", pb.opts.off_target orelse !free);
    opts.addOption(bool, "boot_enable_cache_mpu", pb.opts.boot_enable_cache_mpu orelse free);
    _ = pb.addModule("ra8_display_pal", .{ .root_source_file = pb.path("src/facade.zig") });
    const lib_mod = addMod(pb, "src/ra8_display_pal.zig", imps, true, null);
    lib_mod.addOptions("build_config", opts);
    const lib = addLib(pb, "ra8_display_pal", lib_mod, true, !free);
    const bl_obj = pb.b.addObject(.{
        .name = "ra8_display_pal_backlight",
        .root_module = addMod(pb, "src/ra8_display_pal_backlight.zig", imps, true, null),
    });
    bl_obj.link_function_sections = true;
    bl_obj.link_data_sections = true;
    lib.root_module.addObject(bl_obj);
    const test_step = pb.addStep("test", "Run Zig ra8_display_pal tests");
    addImportTest(pb, test_step, "tests/internal.zig", "implementation", addMod(pb, "src/internal/root.zig", &.{}, null, null));
    const abi = addMod(pb, "src/ra8_display_pal.zig", imps, null, null);
    abi.addOptions("build_config", opts);
    addImportTest(pb, test_step, "tests/abi.zig", "abi", abi);
    runModTest(pb, test_step, addMod(pb, "src/internal/lcd.zig", &.{}, null, null));
    runModTest(pb, test_step, addMod(pb, "src/internal/eink.zig", &.{}, null, null));
    runModTest(pb, test_step, addMod(pb, "src/internal/backlight.zig", &.{}, null, null));
    addImportTest(pb, test_step, "tests/backlight_abi.zig", "backlight_abi", addMod(pb, "src/ra8_display_pal_backlight.zig", imps, null, null));
}

fn buildC6CamServer(pb: *ws.PkgBuilder) void {
    const dep_opts: ws.Options = .{ .target = pb.target, .optimize = pb.optimize };
    const np_mod = pb.dependency("ra8_net_provision", dep_opts).module("network_provision");
    const console = pb.addModule("c6_cam_console", .{ .root_source_file = pb.path("src/console.zig"), .target = pb.target, .optimize = pb.optimize });
    const wav = pb.addModule("c6_cam_wav", .{ .root_source_file = pb.path("src/wav.zig"), .target = pb.target, .optimize = pb.optimize });
    const http = pb.addModule("c6_cam_http", .{
        .root_source_file = pb.path("src/http.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .imports = &.{.{ .name = "console", .module = console }},
    });
    if (isFree(pb)) {
        const lib_mod = pb.addModule("c6_camera_server", .{
            .root_source_file = pb.path("src/root.zig"),
            .target = pb.target,
            .optimize = pb.optimize,
            .pic = true,
            .unwind_tables = .none,
            .imports = &.{
                .{ .name = "network_provision", .module = np_mod },
                .{ .name = "console", .module = console },
                .{ .name = "wav", .module = wav },
                .{ .name = "http", .module = http },
                .{ .name = "fw_core", .module = pb.dependency("fw_core", dep_opts).module("fw_core") },
                .{ .name = "ra8_hal", .module = pb.dependency("ra8_hal", dep_opts).module("ra8_hal") },
                .{ .name = "ra8_board", .module = pb.dependency("ra8_board_ek_ra8d2", dep_opts).module("ra8_board_ek_ra8d2") },
                .{ .name = "ra8_board_ek_ra8d2", .module = pb.dependency("ra8_board_ek_ra8d2", dep_opts).module("ra8_board_ek_ra8d2") },
            },
        });
        _ = addLib(pb, "ra8_c6_camera_server", lib_mod, false, false);
    }
}

fn buildNetProvision(pb: *ws.PkgBuilder) void {
    const mod = pb.addModule("network_provision", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .pic = true,
        .unwind_tables = freeUnwind(pb),
    });
    _ = addLib(pb, "ra8_net_provision", mod, false, !isFree(pb));
}

fn buildExampleHelpers(pb: *ws.PkgBuilder) void {
    _ = pb.addModule("example_helpers", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = pb.target,
        .optimize = pb.optimize,
        .unwind_tables = freeUnwind(pb),
    });
}

fn buildBoxPairZig(pb: *ws.PkgBuilder) void {
    const arm_target = cm85Target(pb.b);
    const arm_helpers = pb.dependency("ra8_example_helpers", .{
        .target = arm_target,
        .optimize = .ReleaseSmall,
    }).module("example_helpers");
    const arm_mod = pb.b.createModule(.{
        .root_source_file = pb.path("src/lib.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
        .single_threaded = true,
        .imports = &.{.{ .name = "example_helpers", .module = arm_helpers }},
    });
    const arm_lib = addLib(pb, "ra8_box_pair_zig", arm_mod, false, true);
    const box_lib = pb.dependency("fw_box", .{ .target = pb.target, .optimize = pb.optimize }).artifact("fw_box");
    const host_helpers = pb.dependency("ra8_example_helpers", .{
        .target = pb.target,
        .optimize = pb.optimize,
    }).module("example_helpers");
    const host_mod = addMod(pb, "src/lib.zig", &.{.{ .name = "example_helpers", .module = host_helpers }}, null, null);
    const test_mod = addMod(pb, "tests/vectors.zig", &.{.{ .name = "ra8_box_pair_zig", .module = host_mod }}, null, null);
    test_mod.link_libc = true;
    test_mod.addAnonymousImport("vectors_json", .{ .root_source_file = pb.path("vectors.json") });
    test_mod.linkLibrary(box_lib);
    const test_step = pb.addStep("test", "Verify ra8_box_pair_zig vectors.json parity and libfw_box.a execution");
    runModTest(pb, test_step, test_mod);
    test_step.dependOn(&arm_lib.step);
}

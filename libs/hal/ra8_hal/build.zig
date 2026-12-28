//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_hal` (pure Zig RA8 peripheral HAL archive and module).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const fw_if_mod = b.dependency("if", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_if");
    const fw_audio_dep = b.dependency("fw_audio", .{
        .target = target,
        .optimize = optimize,
    });
    const audio_abi_types_mod = fw_audio_dep.module("audio_abi_types");
    const fw_audio_lib = fw_audio_dep.artifact("fw_audio");
    const camera_abi_types_mod = b.dependency("fw_camera", .{
        .target = target,
        .optimize = optimize,
    }).module("camera_abi_types");
    // A TrustZone Non-secure image reaches peripherals through the IDAU
    // bit[28]=1 alias (`periph_ns_alias`, RA8FW-833). Units read it
    // as `@import("ra8_hal_options").periph_ns_alias` at comptime, so the
    // default archive is unchanged.
    const ra8_ext_mod = b.addModule("ra8_ext", .{
        .root_source_file = b.path("src/ext/root.zig"),
    });
    const ra8_regs_mod = b.addModule("ra8_regs", .{
        .root_source_file = b.path("src/regs/root.zig"),
        .imports = &.{.{ .name = "ra8_ext", .module = ra8_ext_mod }},
    });
    _ = b.addModule("ra8_hal", .{
        .root_source_file = b.path("src/ra8_hal.zig"),
        .imports = &.{
            .{ .name = "fw_if", .module = fw_if_mod },
            .{ .name = "ra8_regs", .module = ra8_regs_mod },
        },
    });

    const ns_alias = b.option(bool, "periph_ns_alias", "Reach peripherals through the IDAU bit[28]=1 Non-secure alias") orelse false;
    // RA8FW-845: the ofs_words unit owns the .option_setting_* placement.
    const options = b.addOptions();
    options.addOption(bool, "periph_ns_alias", ns_alias);
    const off_target = b.option(bool, "off_target", "Use host stubs/shadows for guarded HAL paths") orelse (target.result.os.tag != .freestanding);
    const insecure_stub_crypto = b.option(bool, "insecure_stub_crypto", "Enable insecure dev/eval RSIP stubs; never for production") orelse false;
    options.addOption(bool, "off_target", off_target);
    options.addOption(bool, "insecure_stub_crypto", insecure_stub_crypto);
    // RA8FW-845 step 2: per-app OFS1 overrides. An app that used to pass
    // BSP_CFG_OPTION_SETTING_OFS1(_SEC) through target_compile_definitions
    // (bkup_survival_demo: 0xFFFFFFF0 so LVD0 reset enables VBATT backup)
    // passes the same value here instead. Empty string keeps the default
    // 0xFFFFFFFF; hex with a 0x prefix or decimal are accepted.
    const ofs1_raw = b.option([]const u8, "ofs1", "OFS1 value for this app's ra8_hal build (hex or decimal)") orelse "";
    const ofs1_sec_raw = b.option([]const u8, "ofs1_sec", "OFS1_SEC value for this app's ra8_hal build (hex or decimal)") orelse "";
    const ofs1_val = if (ofs1_raw.len == 0)
        0xFFFFFFFF
    else
        std.fmt.parseInt(u32, ofs1_raw, 0) catch {
            std.log.err("ra8_hal: -Dofs1={s} is not a 32-bit hex or decimal value", .{ofs1_raw});
            @panic("ra8_hal: invalid -Dofs1");
        };
    const ofs1_sec_val = if (ofs1_sec_raw.len == 0)
        0xFFFFFFFF
    else
        std.fmt.parseInt(u32, ofs1_sec_raw, 0) catch {
            std.log.err("ra8_hal: -Dofs1_sec={s} is not a 32-bit hex or decimal value", .{ofs1_sec_raw});
            @panic("ra8_hal: invalid -Dofs1_sec");
        };
    options.addOption(u32, "ofs1", ofs1_val);
    options.addOption(u32, "ofs1_sec", ofs1_sec_val);
    const dlm_opt_in = b.option(bool, "dlm_lockdown_opt_in", "Enable DLM debug-port lockdown opt-in") orelse false;
    options.addOption(bool, "dlm_lockdown_opt_in", dlm_opt_in);
    const options_module = options.createModule();
    // No unwind tables in a freestanding archive, as in fw_core's: an
    // .ARM.exidx entry names __aeabi_unwind_cpp_pr0, which a -nostdlib CPU1
    // link (no -lgcc) cannot resolve (RA8FW-571).
    const unwind: ?std.lang.UnwindTables = if (target.result.os.tag == .freestanding) .none else null;

    const library = b.addLibrary(.{
        .name = "ra8_hal",
        .linkage = .static,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/hal_root.zig"),
            .target = target,
            .optimize = optimize,
            .pic = true,
            .unwind_tables = unwind,
        }),
    });
    library.root_module.addImport("ra8_hal_options", options_module);
    library.root_module.addImport("fw_if", fw_if_mod);
    library.root_module.addImport("audio_abi_types", audio_abi_types_mod);
    library.root_module.addImport("camera_abi_types", camera_abi_types_mod);
    library.bundle_compiler_rt = false;
    // One archive member per HAL unit (RA8FW-542): the linker pulls only
    // the members an image references. Zig merges an object's string
    // literals into one .rodata.str1.1 that --gc-sections cannot split, so a
    // single shared object would carry every unit's log strings.
    const hal_units = [_][]const u8{ "ofs_words", "eth", "canfd", "layer3_switch", "icu", "iwdt", "npu_quant", "glcdc_gamma", "elc", "epaper_devinfo", "eth_coma", "bscan", "eth_mfwd", "fuelgauge", "sram_security", "bkup_security", "lpm_graphics", "lpm_ulpt", "i3c_i2c_peripheral", "ether_phy", "mpc", "doc", "cac", "epaper_geom", "pwr", "sau", "ethosu", "crc", "mipi_phy_ops", "spi_b_dma", "tsn", "acmphs", "sci_spi", "canfd_timing", "dotf_power", "usb_pvnd", "canfd_afl", "cgc_eswclk", "dac_b", "usb_pprn", "canfd_frame", "dtc", "eth_gptp", "etha_tas", "etha_stats", "sci_dma_isr", "ceu_init_regs", "usb_pmsc_scsi", "pdm", "spi_b_target", "ulpt", "poeg", "bkup_tamper", "bkup", "glcdc_layer", "ssie_stream", "ipc_sem_ring", "sdramc", "adc_selfdiag", "cache", "usb_paud", "eth_link", "smbus", "usb_cdc", "lvd_events", "mipi_csi_irq", "mipi_dsi_cmd", "mipi_csi_status", "mipi_csi_config", "mipi_csi_info", "mipi_csi_lifecycle", "mipi_dsi_lanes", "mipi_dsi_lifecycle", "mipi_dsi_status", "mipi_dsi_video", "mipi_dsi_dispatch", "fpu_probe", "mipi_dsi_command", "i3c_i2c_control", "i2c_status", "i2c_clock", "mstp_ids", "mstp", "isr_globals", "i2c_config", "exit_stop", "forwarders", "dma", "usb_phid", "lvd_runtime", "rmac_phy", "rmac_mgmt", "dmac", "eth_gwca_queue", "reset", "sci_lin", "usb_host_bulk", "flash_irq", "usb_pmsc", "ble", "gpio_pins", "isr", "rmac_phy_drv", "gpio", "dual_core", "i2c_target", "usb_hhub", "usb_composite", "vreg", "rsip_devsec", "rsip_protected", "touch", "sdcard", "lpm", "cnecc", "lvd", "sram", "pdg", "agt", "gpt", "flash_arc", "flash_ctl", "flash_cfgset", "etha_cfg", "etha_irq", "etha_cbs", "etha_life", "i3c_ctl", "i3c_life", "i3c_ccc", "i3c_xfer", "i3c_i2c_mode", "i3c_ibi", "dotf_status", "dotf_handler", "dotf_state", "dotf_life", "dotf_region", "dotf_ctrl", "dotf_key", "eth_gwca_events", "eth_gwca_mode", "eth_gwca_bringup", "eth_gwca_life", "rtc_events", "rtc_stop", "rtc_calendar", "rtc_init", "eth_gwca_rx", "eth_gwca_recv", "eth_gwca_send", "eth_gwca_open", "canfd_events", "canfd_ctrl", "canfd_filter", "canfd_mode", "canfd_init", "xspi_events", "xspi_xip", "xspi_reset", "xspi_init", "xspi_cmd", "xspi_read", "xspi_program", "i2c_xfer", "wdt_ofs", "wdt_timing", "wdt_subs", "wdt_ctrl", "spi_b_clock", "spi_b_events", "spi_b_setup", "spi_b_xfer", "sci_cfg", "sci_ctl", "drw", "drw_draw", "drw_mve", "drw_mve_blit", "cgc", "adc", "dlm", "npu", "npu_loader", "sdhi", "flash", "eth_core", "rmac", "glcdc", "mipi_phy", "mipi_phy_timing", "epaper", "sci", "i3c_i2c", "ssie", "ipc", "ceu", "vin", "rsip", "rsip_cipher", "rsip_asym", "rsip_ecc", "rsip_rsa", "rsip_key_injection", "cgc_usb", "usb_core", "usb_phy", "usb_device", "usb_xfer", "usb_irq", "usb_host_ctrl", "usb_hhid", "usb_hcdc", "usb_hcdc_ecm", "usb_hmsc", "usb_hmsc_enum", "usb_haud", "audio_source_pdm", "camera_source_ceu", "camera_ov5640_open" };
    for (hal_units) |unit| {
        const object = b.addObject(.{
            .name = b.fmt("ra8_hal_{s}", .{unit}),
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("src/{s}.zig", .{unit})),
                .target = target,
                .optimize = optimize,
                .pic = true,
                .unwind_tables = unwind,
            }),
        });
        object.root_module.addImport("ra8_hal_options", options_module);
        object.root_module.addImport("fw_if", fw_if_mod);
        object.root_module.addImport("audio_abi_types", audio_abi_types_mod);
        object.root_module.addImport("camera_abi_types", camera_abi_types_mod);
        object.bundle_compiler_rt = false;
        object.link_function_sections = true;
        object.link_data_sections = true;
        library.root_module.addObject(object);
    }
    library.link_function_sections = true;
    library.link_data_sections = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig ra8_hal tests");
    const units = [_]struct { name: []const u8, source: []const u8, root: ?[]const u8 }{
        .{ .name = "ofs_words", .source = "src/ofs_words.zig", .root = null },
        .{ .name = "eth", .source = "src/internal/eth.zig", .root = null },
        .{ .name = "eth_media", .source = "src/internal/eth_media.zig", .root = null },
        .{ .name = "canfd_tdc", .source = "src/internal/canfd_tdc.zig", .root = null },
        .{ .name = "layer3_switch", .source = "src/internal/layer3_switch.zig", .root = null },
        .{ .name = "icu", .source = "src/internal/icu.zig", .root = null },
        .{ .name = "iwdt", .source = "src/internal/iwdt.zig", .root = null },
        .{ .name = "npu_quant", .source = "src/internal/npu_quant.zig", .root = null },
        .{ .name = "glcdc_gamma", .source = "src/internal/glcdc_gamma.zig", .root = null },
        .{ .name = "elc", .source = "src/internal/elc.zig", .root = null },
        .{ .name = "epaper_devinfo", .source = "src/internal/epaper_devinfo.zig", .root = null },
        .{ .name = "eth_coma", .source = "src/internal/eth_coma.zig", .root = null },
        .{ .name = "bscan", .source = "src/internal/bscan.zig", .root = null },
        .{ .name = "eth_mfwd", .source = "src/internal/eth_mfwd.zig", .root = null },
        .{ .name = "fuelgauge", .source = "src/internal/fuelgauge.zig", .root = null },
        .{ .name = "sram_security", .source = "src/internal/sram_security.zig", .root = null },
        .{ .name = "bkup_security", .source = "src/internal/bkup_security.zig", .root = null },
        .{ .name = "lpm_graphics", .source = "src/internal/lpm_graphics.zig", .root = null },
        .{ .name = "lpm_ulpt", .source = "src/internal/lpm_ulpt.zig", .root = null },
        .{ .name = "i3c_i2c_peripheral", .source = "src/internal/i3c_i2c_peripheral.zig", .root = null },
        .{ .name = "i3c_i2c_errors", .source = "src/internal/i3c_i2c_errors.zig", .root = null },
        .{ .name = "i3c_i2c_scan", .source = "src/internal/i3c_i2c_scan.zig", .root = null },
        .{ .name = "i3c_i2c_abort", .source = "src/internal/i3c_i2c_abort.zig", .root = null },
        .{ .name = "i3c_i2c_irq", .source = "src/internal/i3c_i2c_irq.zig", .root = null },
        .{ .name = "mstp_ids", .source = "src/internal/mstp_ids.zig", .root = null },
        .{ .name = "mstp", .source = "src/internal/mstp.zig", .root = null },
        .{ .name = "periph_alias", .source = "src/internal/periph_alias.zig", .root = null },
        .{ .name = "isr_globals", .source = "src/internal/isr_globals.zig", .root = null },
        .{ .name = "exit_stop", .source = "src/internal/exit_stop.zig", .root = null },
        .{ .name = "ether_phy", .source = "src/internal/ether_phy.zig", .root = null },
        .{ .name = "mpc", .source = "src/internal/mpc.zig", .root = null },
        .{ .name = "doc", .source = "src/internal/doc.zig", .root = null },
        .{ .name = "cac", .source = "src/internal/cac.zig", .root = null },
        .{ .name = "epaper_geom", .source = "src/internal/epaper_geom.zig", .root = null },
        .{ .name = "pwr", .source = "src/internal/pwr.zig", .root = null },
        .{ .name = "sau", .source = "src/internal/sau.zig", .root = null },
        .{ .name = "ethosu", .source = "src/internal/ethosu.zig", .root = null },
        .{ .name = "crc", .source = "src/internal/crc.zig", .root = null },
        .{ .name = "mipi_phy_ops", .source = "src/internal/mipi_phy_ops.zig", .root = null },
        .{ .name = "spi_b_dma", .source = "src/internal/spi_b_dma.zig", .root = null },
        .{ .name = "tsn", .source = "src/internal/tsn.zig", .root = null },
        .{ .name = "mmio_bus", .source = "src/internal/mmio_bus.zig", .root = null },
        .{ .name = "acmphs", .source = "src/internal/acmphs.zig", .root = null },
        .{ .name = "sci_spi", .source = "src/internal/sci_spi.zig", .root = null },
        .{ .name = "canfd_timing", .source = "src/internal/canfd_timing.zig", .root = null },
        .{ .name = "dotf_power", .source = "src/internal/dotf_power.zig", .root = null },
        .{ .name = "dotf_status", .source = "src/internal/dotf_status.zig", .root = null },
        .{ .name = "dotf_handler", .source = "src/internal/dotf_handler.zig", .root = null },
        .{ .name = "dotf_state", .source = "src/internal/dotf_state.zig", .root = null },
        .{ .name = "dotf_life", .source = "src/internal/dotf_life.zig", .root = null },
        .{ .name = "dotf_region", .source = "src/internal/dotf_region.zig", .root = null },
        .{ .name = "dotf_ctrl", .source = "src/internal/dotf_ctrl.zig", .root = null },
        .{ .name = "dotf_key", .source = "src/internal/dotf_key.zig", .root = null },
        .{ .name = "eth_gwca_events", .source = "src/internal/eth_gwca_events.zig", .root = null },
        .{ .name = "eth_gwca_mode", .source = "src/internal/eth_gwca_mode.zig", .root = null },
        .{ .name = "eth_gwca_bringup", .source = "src/internal/eth_gwca_bringup.zig", .root = null },
        .{ .name = "eth_gwca_rx", .source = "src/internal/eth_gwca_rx.zig", .root = null },
        .{ .name = "eth_gwca_recv", .source = "src/internal/eth_gwca_recv.zig", .root = null },
        .{ .name = "eth_gwca_send", .source = "src/internal/eth_gwca_send.zig", .root = null },
        .{ .name = "eth_gwca_open", .source = "src/internal/eth_gwca_open.zig", .root = null },
        .{ .name = "eth_gwca_life", .source = "src/internal/eth_gwca_life.zig", .root = null },
        .{ .name = "rtc_events", .source = "src/internal/rtc_events.zig", .root = null },
        .{ .name = "rtc_stop", .source = "src/internal/rtc_stop.zig", .root = null },
        .{ .name = "rtc_calendar", .source = "src/internal/rtc_calendar.zig", .root = null },
        .{ .name = "rtc_init", .source = "src/internal/rtc_init.zig", .root = null },
        .{ .name = "usb_pvnd", .source = "src/internal/usb_pvnd.zig", .root = null },
        .{ .name = "canfd_afl", .source = "src/internal/canfd_afl.zig", .root = null },
        .{ .name = "cgc_eswclk", .source = "src/internal/cgc_eswclk.zig", .root = null },
        .{ .name = "cgc_usb", .source = "src/internal/cgc_usb.zig", .root = null },
        .{ .name = "usb_core", .source = "src/internal/usb_core.zig", .root = null },
        .{ .name = "usb_phy", .source = "src/internal/usb_phy.zig", .root = null },
        .{ .name = "usb_device", .source = "src/internal/usb_device.zig", .root = null },
        .{ .name = "usb_xfer", .source = "src/internal/usb_xfer.zig", .root = null },
        .{ .name = "usb_irq", .source = "src/internal/usb_irq.zig", .root = null },
        .{ .name = "dac_b", .source = "src/internal/dac_b.zig", .root = null },
        .{ .name = "usb_pprn", .source = "src/internal/usb_pprn.zig", .root = null },
        .{ .name = "usb_phid", .source = "src/internal/usb_phid.zig", .root = null },
        .{ .name = "rmac", .source = "src/internal/rmac.zig", .root = null },
        .{ .name = "rmac_phy", .source = "src/internal/rmac_phy.zig", .root = null },
        .{ .name = "rmac_mgmt", .source = "src/internal/rmac_mgmt.zig", .root = null },
        .{ .name = "canfd_frame", .source = "src/internal/canfd_frame.zig", .root = null },
        .{ .name = "canfd_events", .source = "src/internal/canfd_events.zig", .root = null },
        .{ .name = "canfd_ctrl", .source = "src/internal/canfd_ctrl.zig", .root = null },
        .{ .name = "canfd_filter", .source = "src/internal/canfd_filter.zig", .root = null },
        .{ .name = "canfd_mode", .source = "src/internal/canfd_mode.zig", .root = null },
        .{ .name = "canfd_init", .source = "src/internal/canfd_init.zig", .root = null },
        .{ .name = "xspi_events", .source = "src/internal/xspi_events.zig", .root = null },
        .{ .name = "xspi_xip", .source = "src/internal/xspi_xip.zig", .root = null },
        .{ .name = "xspi_reset", .source = "src/internal/xspi_reset.zig", .root = null },
        .{ .name = "xspi_init", .source = "src/internal/xspi_init.zig", .root = null },
        .{ .name = "xspi_cmd", .source = "src/internal/xspi_cmd.zig", .root = null },
        .{ .name = "xspi_read", .source = "src/internal/xspi_read.zig", .root = null },
        .{ .name = "xspi_program", .source = "src/internal/xspi_program.zig", .root = null },
        .{ .name = "i2c_bus", .source = "src/internal/i2c_bus.zig", .root = null },
        .{ .name = "i2c_xfer", .source = "src/internal/i2c_xfer.zig", .root = null },
        .{ .name = "wdt_ofs", .source = "src/internal/wdt_ofs.zig", .root = null },
        .{ .name = "wdt_timing", .source = "src/internal/wdt_timing.zig", .root = null },
        .{ .name = "wdt_subs", .source = "src/internal/wdt_subs.zig", .root = null },
        .{ .name = "wdt_ctrl", .source = "src/internal/wdt_ctrl.zig", .root = null },
        .{ .name = "spi_b_clock", .source = "src/internal/spi_b_clock.zig", .root = null },
        .{ .name = "spi_b_events", .source = "src/internal/spi_b_events.zig", .root = null },
        .{ .name = "spi_b_setup", .source = "src/internal/spi_b_setup.zig", .root = null },
        .{ .name = "spi_b_xfer", .source = "src/internal/spi_b_xfer.zig", .root = null },
        .{ .name = "sci_cfg", .source = "src/internal/sci_cfg.zig", .root = null },
        .{ .name = "sci_ctl", .source = "src/internal/sci_ctl.zig", .root = null },
        .{ .name = "dtc", .source = "src/internal/dtc.zig", .root = null },
        .{ .name = "eth_gptp", .source = "src/internal/eth_gptp.zig", .root = null },
        .{ .name = "etha_tas", .source = "src/internal/etha_tas.zig", .root = null },
        .{ .name = "etha_stats", .source = "src/internal/etha_stats.zig", .root = null },
        .{ .name = "etha_cfg", .source = "src/internal/etha_cfg.zig", .root = null },
        .{ .name = "etha_irq", .source = "src/internal/etha_irq.zig", .root = null },
        .{ .name = "etha_cbs", .source = "src/internal/etha_cbs.zig", .root = null },
        .{ .name = "etha_life", .source = "src/internal/etha_life.zig", .root = null },
        .{ .name = "i3c_ctl", .source = "src/internal/i3c_ctl.zig", .root = null },
        .{ .name = "i3c_life", .source = "src/internal/i3c_life.zig", .root = null },
        .{ .name = "i3c_ccc", .source = "src/internal/i3c_ccc.zig", .root = null },
        .{ .name = "i3c_xfer", .source = "src/internal/i3c_xfer.zig", .root = null },
        .{ .name = "i3c_i2c_mode", .source = "src/internal/i3c_i2c_mode.zig", .root = null },
        .{ .name = "i3c_ibi", .source = "src/internal/i3c_ibi.zig", .root = null },
        .{ .name = "sci_dma_isr", .source = "src/internal/sci_dma_isr.zig", .root = null },
        .{ .name = "ceu_init_regs", .source = "src/internal/ceu_init_regs.zig", .root = null },
        .{ .name = "usb_pmsc_scsi", .source = "src/internal/usb_pmsc_scsi.zig", .root = null },
        .{ .name = "pdm", .source = "src/internal/pdm.zig", .root = null },
        .{ .name = "spi_b_target", .source = "src/internal/spi_b_target.zig", .root = null },
        .{ .name = "ulpt", .source = "src/internal/ulpt.zig", .root = null },
        .{ .name = "poeg", .source = "src/internal/poeg.zig", .root = null },
        .{ .name = "bkup_tamper", .source = "src/internal/bkup_tamper.zig", .root = null },
        .{ .name = "bkup", .source = "src/internal/bkup.zig", .root = null },
        .{ .name = "glcdc_layer", .source = "src/internal/glcdc_layer.zig", .root = null },
        .{ .name = "ssie_stream", .source = "src/internal/ssie_stream.zig", .root = null },
        .{ .name = "ipc_sem_ring", .source = "src/internal/ipc_sem_ring.zig", .root = null },
        .{ .name = "sdramc", .source = "src/internal/sdramc.zig", .root = null },
        .{ .name = "adc_selfdiag", .source = "src/internal/adc_selfdiag.zig", .root = null },
        .{ .name = "cache", .source = "src/internal/cache.zig", .root = null },
        .{ .name = "usb_paud", .source = "src/internal/usb_paud.zig", .root = null },
        .{ .name = "eth_link", .source = "src/internal/eth_link.zig", .root = null },
        .{ .name = "smbus", .source = "src/internal/smbus.zig", .root = null },
        .{ .name = "usb_cdc", .source = "src/internal/usb_cdc.zig", .root = null },
        .{ .name = "lvd_events", .source = "src/internal/lvd_events.zig", .root = null },
        .{ .name = "lvd_runtime", .source = "src/internal/lvd_runtime.zig", .root = null },
        .{ .name = "dmac", .source = "src/internal/dmac.zig", .root = null },
        .{ .name = "eth_gwca_queue", .source = "src/internal/eth_gwca_queue.zig", .root = null },
        .{ .name = "reset", .source = "src/internal/reset.zig", .root = null },
        .{ .name = "sci_lin", .source = "src/internal/sci_lin.zig", .root = null },
        .{ .name = "dual_core", .source = "src/internal/dual_core.zig", .root = null },
        .{ .name = "usb_host_bulk", .source = "src/internal/usb_host_bulk.zig", .root = null },
        .{ .name = "usb_host_ctrl", .source = "src/internal/usb_host_ctrl.zig", .root = null },
        .{ .name = "usb_hhid", .source = "src/internal/usb_hhid.zig", .root = null },
        .{ .name = "usb_hcdc", .source = "src/internal/usb_hcdc.zig", .root = null },
        .{ .name = "usb_hcdc_ecm", .source = "src/internal/usb_hcdc_ecm.zig", .root = null },
        .{ .name = "usb_hmsc", .source = "src/internal/usb_hmsc.zig", .root = null },
        .{ .name = "usb_hmsc_enum", .source = "src/internal/usb_hmsc_enum.zig", .root = null },
        .{ .name = "usb_haud", .source = "src/internal/usb_haud.zig", .root = null },
        .{ .name = "flash_irq", .source = "src/internal/flash_irq.zig", .root = null },
        .{ .name = "usb_pmsc", .source = "src/internal/usb_pmsc.zig", .root = null },
        .{ .name = "ble", .source = "src/internal/ble.zig", .root = null },
        .{ .name = "gpio_pins", .source = "src/internal/gpio_pins.zig", .root = null },
        .{ .name = "isr", .source = "src/internal/isr.zig", .root = null },
        .{ .name = "rmac_phy_drv", .source = "src/internal/rmac_phy_drv.zig", .root = null },
        .{ .name = "mipi_csi_irq", .source = "src/internal/mipi_csi_irq.zig", .root = null },
        .{ .name = "mipi_dsi_cmd", .source = "src/internal/mipi_dsi_cmd.zig", .root = null },
        .{ .name = "mipi_csi_status", .source = "src/internal/mipi_csi_status.zig", .root = null },
        .{ .name = "mipi_csi_config", .source = "src/internal/mipi_csi_config.zig", .root = null },
        .{ .name = "mipi_csi_info", .source = "src/internal/mipi_csi_info.zig", .root = null },
        .{ .name = "mipi_csi_lifecycle", .source = "src/internal/mipi_csi_lifecycle.zig", .root = null },
        .{ .name = "mipi_dsi_lanes", .source = "src/internal/mipi_dsi_lanes.zig", .root = null },
        .{ .name = "mipi_dsi_lifecycle", .source = "src/internal/mipi_dsi_lifecycle.zig", .root = null },
        .{ .name = "mipi_dsi_status", .source = "src/internal/mipi_dsi_status.zig", .root = null },
        .{ .name = "mipi_dsi_video", .source = "src/internal/mipi_dsi_video.zig", .root = null },
        .{ .name = "mipi_dsi_dispatch", .source = "src/internal/mipi_dsi_dispatch.zig", .root = null },
        .{ .name = "fpu_probe", .source = "src/fpu_probe.zig", .root = null },
        .{ .name = "mipi_dsi_command", .source = "src/internal/mipi_dsi_command.zig", .root = null },
        .{ .name = "i2c_status", .source = "src/internal/i2c_status.zig", .root = null },
        .{ .name = "i2c_bitrate", .source = "src/internal/i2c_bitrate.zig", .root = null },
        .{ .name = "i2c_config", .source = "src/internal/i2c_config.zig", .root = null },
        .{ .name = "i2c_target", .source = "src/internal/i2c_target.zig", .root = null },
        .{ .name = "usb_hhub", .source = "src/internal/usb_hhub.zig", .root = null },
        .{ .name = "usb_composite", .source = "src/internal/usb_composite.zig", .root = null },
        .{ .name = "vreg", .source = "src/internal/vreg.zig", .root = null },
        .{ .name = "rsip_devsec", .source = "src/internal/rsip_devsec.zig", .root = null },
        .{ .name = "rsip_protected", .source = "src/internal/rsip_protected.zig", .root = null },
        .{ .name = "touch", .source = "src/internal/touch.zig", .root = null },
        .{ .name = "sdcard", .source = "src/internal/sdcard.zig", .root = null },
        .{ .name = "sdhi", .source = "src/internal/sdhi.zig", .root = null },
        .{ .name = "lpm", .source = "src/internal/lpm.zig", .root = null },
        .{ .name = "cnecc", .source = "src/internal/cnecc.zig", .root = null },
        .{ .name = "lvd", .source = "src/internal/lvd.zig", .root = null },
        .{ .name = "sram", .source = "src/internal/sram.zig", .root = null },
        .{ .name = "pdg", .source = "src/internal/pdg.zig", .root = null },
        .{ .name = "agt", .source = "src/internal/agt.zig", .root = null },
        .{ .name = "gpt", .source = "src/internal/gpt.zig", .root = null },
        .{ .name = "flash", .source = "src/internal/flash.zig", .root = null },
        .{ .name = "flash_arc", .source = "src/internal/flash_arc.zig", .root = null },
        .{ .name = "flash_ctl", .source = "src/internal/flash_ctl.zig", .root = null },
        .{ .name = "flash_cfgset", .source = "src/internal/flash_cfgset.zig", .root = null },
        .{ .name = "dma", .source = "src/internal/dma.zig", .root = null },
        .{ .name = "drw", .source = "src/internal/drw.zig", .root = null },
        .{ .name = "drw_draw", .source = "src/internal/drw_draw.zig", .root = null },
        .{ .name = "drw_mve", .source = "src/internal/drw_mve.zig", .root = null },
        .{ .name = "drw_mve_blit", .source = "src/internal/drw_mve_blit.zig", .root = null },
        .{ .name = "cgc", .source = "src/internal/cgc.zig", .root = null },
        .{ .name = "adc", .source = "src/internal/adc.zig", .root = null },
        .{ .name = "dlm", .source = "src/internal/dlm.zig", .root = null },
        .{ .name = "npu", .source = "src/internal/npu.zig", .root = null },
        .{ .name = "npu_loader", .source = "src/internal/npu_loader.zig", .root = null },
        .{ .name = "glcdc", .source = "src/internal/glcdc.zig", .root = null },
        .{ .name = "mipi_phy", .source = "src/internal/mipi_phy.zig", .root = null },
        .{ .name = "mipi_phy_timing", .source = "src/internal/mipi_phy_timing.zig", .root = null },
        .{ .name = "epaper", .source = "src/internal/epaper.zig", .root = null },
        .{ .name = "sci", .source = "src/internal/sci.zig", .root = null },
        .{ .name = "i3c_i2c", .source = "src/internal/i3c_i2c.zig", .root = null },
        .{ .name = "ssie", .source = "src/internal/ssie.zig", .root = null },
        .{ .name = "ipc", .source = "src/internal/ipc.zig", .root = null },
        .{ .name = "ceu", .source = "src/internal/ceu.zig", .root = null },
        .{ .name = "vin", .source = "src/internal/vin.zig", .root = null },
        .{ .name = "rsip", .source = "src/internal/rsip.zig", .root = null },
        .{ .name = "rsip_cipher", .source = "src/internal/rsip_cipher.zig", .root = null },
        .{ .name = "rsip_asym", .source = "src/internal/rsip_asym.zig", .root = null },
        .{ .name = "rsip_ecc", .source = "src/internal/rsip_ecc.zig", .root = null },
        .{ .name = "rsip_rsa", .source = "src/internal/rsip_rsa.zig", .root = null },
        .{ .name = "rsip_key_injection", .source = "src/internal/rsip_key_injection.zig", .root = null },
        .{ .name = "audio_source_pdm", .source = "src/audio_source_pdm.zig", .root = "tests/audio_source_pdm.zig" },
        .{ .name = "audio_source_pdm_policy", .source = "src/internal/audio_source_pdm.zig", .root = null },
        .{ .name = "camera_source_ceu", .source = "src/camera_source_ceu.zig", .root = "tests/camera_source_ceu.zig" },
        .{ .name = "camera_ov5640_open", .source = "src/camera_ov5640_open.zig", .root = "tests/camera_ov5640_open.zig" },
    };
    for (units) |unit| {
        const unit_module = b.createModule(.{
            .root_source_file = b.path(unit.source),
            .target = target,
            .optimize = optimize,
        });
        // Units read comptime options (periph_ns_alias, ofs1, ofs1_sec) through
        // this module; giving every test module and unit the same import keeps
        // the loop shape-agnostic.
        unit_module.addImport("ra8_hal_options", options_module);
        unit_module.addImport("fw_if", fw_if_mod);
        unit_module.addImport("audio_abi_types", audio_abi_types_mod);
        unit_module.addImport("camera_abi_types", camera_abi_types_mod);
        const test_module = if (unit.root) |test_root| blk: {
            const tm = b.createModule(.{
                .root_source_file = b.path(test_root),
                .target = target,
                .optimize = optimize,
            });
            tm.addImport(unit.name, unit_module);
            tm.addImport("ra8_hal_options", options_module);
            if (std.mem.eql(u8, unit.name, "audio_source_pdm")) {
                tm.linkLibrary(fw_audio_lib);
            }
            break :blk tm;
        } else unit_module;
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }
    addFpuLoweringCheck(b, test_step);

    // Pure-Zig register package unit and ABI/layout contract tests.
    const regs_unit_mod = b.createModule(.{
        .root_source_file = b.path("tests/regs.zig"),
        .target = target,
        .optimize = optimize,
    });
    regs_unit_mod.addImport("ra8_regs", ra8_regs_mod);
    const regs_unit_tests = b.addTest(.{ .root_module = regs_unit_mod });
    test_step.dependOn(&b.addRunArtifact(regs_unit_tests).step);

    const regs_parity_mod = b.createModule(.{
        .root_source_file = b.path("tests/regs_parity.zig"),
        .target = target,
        .optimize = optimize,
    });
    regs_parity_mod.addImport("ra8_regs", ra8_regs_mod);
    const regs_parity_tests = b.addTest(.{ .root_module = regs_parity_mod });
    test_step.dependOn(&b.addRunArtifact(regs_parity_tests).step);

    // Freestanding Cortex-M85 verification for ra8_regs: ensures zero @cImport / libc deps.
    const arm_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        .os_tag = .freestanding,
        .abi = .eabihf,
    });
    const regs_arm_mod = b.createModule(.{
        .root_source_file = b.path("tests/regs_freestanding_check.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    regs_arm_mod.addImport("ra8_regs", ra8_regs_mod);
    const regs_arm_lib = b.addLibrary(.{
        .name = "ra8_regs_freestanding_check",
        .linkage = .static,
        .root_module = regs_arm_mod,
    });
    regs_arm_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step(
        "freestanding-check",
        "Verify pure-Zig thumb-freestanding-eabihf Cortex-M85 compilation of ra8_regs",
    );
    freestanding_step.dependOn(&regs_arm_lib.step);
}

/// Compile the FPU probe for the default cortex_m85 target (single-precision
/// FPU, hard-float ABI) and require its f64 math to call __aeabi_d* helpers.
fn addFpuLoweringCheck(b: *std.Build, test_step: *std.Build.Step) void {
    const arm = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const probe = b.addObject(.{
        .name = "ra8_hal_fpu_probe_witness",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/fpu_probe.zig"),
            .target = arm,
            .optimize = .small,
        }),
    });
    probe.bundle_compiler_rt = false;
    const checker = b.addExecutable(.{
        .name = "fpu_lowering_check",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/fpu_lowering_check.zig"),
            .target = b.graph.host,
        }),
    });
    const run = b.addRunArtifact(checker);
    run.addFileArg(probe.getEmittedBin());
    test_step.dependOn(&run.step);
}

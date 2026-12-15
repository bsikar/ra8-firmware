//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_hal`'s Zig half (RA8FW-497).
//!
//! ra8_hal is mid-port: most of src/ is still C, globbed into the universal
//! set every app compiles. This archive carries the units that moved to Zig
//! and is linked beside those C objects as a universal archive, the same way
//! ra8_secure_app's is, so a unit joins the link by moving here and deleting
//! its .c with no other build edit. The headers in inc/ are unchanged.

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
    const ra8_audio_dep = b.dependency("ra8_audio", .{
        .target = target,
        .optimize = optimize,
    });
    const audio_abi_types_mod = ra8_audio_dep.module("audio_abi_types");
    const ra8_audio_lib = ra8_audio_dep.artifact("ra8_audio");
    const camera_abi_types_mod = b.dependency("ra8_camera", .{
        .target = target,
        .optimize = optimize,
    }).module("camera_abi_types");
    // A TrustZone Non-secure image reaches peripherals through the IDAU
    // bit[28]=1 alias, the C's RA8_PERIPH_NS_ALIAS (RA8FW-833). Units read it
    // as `@import("ra8_hal_options").periph_ns_alias` at comptime, so the
    // default archive is unchanged.
    _ = b.addModule("ra8_hal", .{
        .root_source_file = b.path("src/ra8_hal.zig"),
        .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
    });

    const ns_alias = b.option(bool, "periph_ns_alias", "Reach peripherals through the IDAU bit[28]=1 Non-secure alias") orelse false;
    // RA8FW-845: the ofs_words unit owns the .option_setting_* placement;
    // the former C emitter ra8_ofs.c is deleted, so there is no flip option.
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
    // No unwind tables in a freestanding archive, as in ra8_core's: an
    // .ARM.exidx entry names __aeabi_unwind_cpp_pr0, which a -nostdlib CPU1
    // link (no -lgcc) cannot resolve (RA8FW-571).
    const unwind: ?std.lang.UnwindTables = if (target.result.os.tag == .freestanding) .none else null;

    const library = b.addLibrary(.{
        .name = "ra8_hal",
        .linkage = .static,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/ra8_hal_abi.zig"),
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
    // One archive member per ported unit (RA8FW-542): the linker pulls only
    // the members an image references. Zig merges an object's string
    // literals into one .rodata.str1.1 that --gc-sections cannot split, so a
    // single shared object would carry every unit's log strings.
    const abi_units = [_][]const u8{ "ofs_words", "eth", "canfd", "layer3_switch", "icu", "iwdt", "npu_quant", "glcdc_gamma", "elc", "epaper_devinfo", "eth_coma", "bscan", "eth_mfwd", "fuelgauge", "sram_security", "bkup_security", "lpm_graphics", "lpm_ulpt", "i3c_i2c_peripheral", "ether_phy", "mpc", "doc", "cac", "epaper_geom", "pwr", "sau", "ethosu_shim", "crc", "mipi_phy_ops", "spi_b_dma", "tsn", "acmphs", "sci_spi", "canfd_timing", "dotf_power", "usb_pvnd", "canfd_afl", "cgc_eswclk", "dac_b", "usb_pprn", "canfd_frame", "dtc", "eth_gptp", "etha_tas", "etha_stats", "sci_dma_isr", "ceu_init_regs", "usb_pmsc_scsi", "pdm", "spi_b_target", "ulpt", "poeg", "bkup_tamper", "bkup", "glcdc_layer", "ssie_stream", "ipc_sem_ring", "sdramc", "adc_selfdiag", "cache", "usb_paud", "eth_link", "smbus", "usb_cdc", "lvd_events", "mipi_csi_irq", "mipi_dsi_cmd", "mipi_csi_status", "mipi_csi_config", "mipi_csi_info", "mipi_csi_lifecycle", "mipi_dsi_lanes", "mipi_dsi_lifecycle", "mipi_dsi_status", "mipi_dsi_video", "mipi_dsi_dispatch", "fpu_probe", "mipi_dsi_command", "i3c_i2c_control", "i2c_status", "i2c_clock", "mstp_ids", "mstp", "isr_globals", "i2c_config", "exit_stop", "forwarders", "dma", "usb_phid", "lvd_runtime", "rmac_phy", "rmac_mgmt", "dmac", "eth_gwca_queue", "reset", "sci_lin", "usb_host_bulk", "flash_irq", "usb_pmsc", "ble", "gpio_pins", "isr", "rmac_phy_drv", "gpio", "dual_core", "i2c_target", "usb_hhub", "usb_composite", "vreg", "rsip_devsec", "rsip_protected", "touch", "sdcard", "lpm", "cnecc", "lvd", "sram", "pdg", "agt", "gpt", "flash_arc", "flash_ctl", "flash_cfgset", "etha_cfg", "etha_irq", "etha_cbs", "etha_life", "i3c_ctl", "i3c_life", "i3c_ccc", "i3c_xfer", "i3c_compat", "i3c_ibi", "dotf_status", "dotf_handler", "dotf_state", "dotf_life", "dotf_region", "dotf_ctrl", "dotf_key", "eth_gwca_events", "eth_gwca_mode", "eth_gwca_bringup", "eth_gwca_life", "rtc_events", "rtc_stop", "rtc_calendar", "rtc_init", "eth_gwca_rx", "eth_gwca_recv", "eth_gwca_send", "eth_gwca_open", "canfd_events", "canfd_ctrl", "canfd_filter", "canfd_mode", "canfd_init", "xspi_events", "xspi_xip", "xspi_reset", "xspi_init", "xspi_cmd", "xspi_read", "xspi_program", "i2c_xfer", "wdt_ofs", "wdt_timing", "wdt_subs", "wdt_ctrl", "spi_b_clock", "spi_b_events", "spi_b_setup", "spi_b_xfer", "sci_cfg", "sci_ctl", "drw", "drw_draw", "drw_mve", "drw_mve_blit", "cgc", "adc", "dlm", "npu", "npu_loader", "sdhi", "flash", "eth_core", "rmac", "glcdc", "mipi_phy", "mipi_phy_timing", "epaper", "sci", "i3c_i2c", "ssie", "ipc", "ceu", "vin", "rsip", "rsip_cipher", "rsip_asym", "rsip_ecc", "rsip_rsa", "rsip_key_injection", "cgc_usb", "usb_core", "usb_phy", "usb_device", "usb_xfer", "usb_irq", "usb_host_ctrl", "usb_hhid", "usb_hcdc", "usb_hcdc_ecm", "usb_hmsc", "usb_hmsc_enum", "usb_haud", "audio_source_pdm", "camera_source_ceu", "camera_ov5640_open" };
    for (abi_units) |unit| {
        const object = b.addObject(.{
            .name = b.fmt("ra8_hal_{s}", .{unit}),
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("src/{s}_abi.zig", .{unit})),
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
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig ra8_hal tests");
    const units = [_]struct { name: []const u8, source: []const u8, root: []const u8 }{
        .{ .name = "ofs_words", .source = "src/ofs_words_abi.zig", .root = "tests/ofs_words_test.zig" },
        .{ .name = "eth", .source = "src/internal/eth.zig", .root = "tests/eth_test.zig" },
        .{ .name = "eth_media", .source = "src/internal/eth_media.zig", .root = "tests/eth_media_test.zig" },
        .{ .name = "canfd_tdc", .source = "src/internal/canfd_tdc.zig", .root = "tests/canfd_tdc_test.zig" },
        .{ .name = "layer3_switch", .source = "src/internal/layer3_switch.zig", .root = "tests/layer3_switch_test.zig" },
        .{ .name = "icu", .source = "src/internal/icu.zig", .root = "tests/icu_test.zig" },
        .{ .name = "iwdt", .source = "src/internal/iwdt.zig", .root = "tests/iwdt_test.zig" },
        .{ .name = "npu_quant", .source = "src/internal/npu_quant.zig", .root = "tests/npu_quant_test.zig" },
        .{ .name = "glcdc_gamma", .source = "src/internal/glcdc_gamma.zig", .root = "tests/glcdc_gamma_test.zig" },
        .{ .name = "elc", .source = "src/internal/elc.zig", .root = "tests/elc_test.zig" },
        .{ .name = "epaper_devinfo", .source = "src/internal/epaper_devinfo.zig", .root = "tests/epaper_devinfo_test.zig" },
        .{ .name = "eth_coma", .source = "src/internal/eth_coma.zig", .root = "tests/eth_coma_test.zig" },
        .{ .name = "bscan", .source = "src/internal/bscan.zig", .root = "tests/bscan_test.zig" },
        .{ .name = "eth_mfwd", .source = "src/internal/eth_mfwd.zig", .root = "tests/eth_mfwd_test.zig" },
        .{ .name = "fuelgauge", .source = "src/internal/fuelgauge.zig", .root = "tests/fuelgauge_test.zig" },
        .{ .name = "sram_security", .source = "src/internal/sram_security.zig", .root = "tests/sram_security_test.zig" },
        .{ .name = "bkup_security", .source = "src/internal/bkup_security.zig", .root = "tests/bkup_security_test.zig" },
        .{ .name = "lpm_graphics", .source = "src/internal/lpm_graphics.zig", .root = "tests/lpm_graphics_test.zig" },
        .{ .name = "lpm_ulpt", .source = "src/internal/lpm_ulpt.zig", .root = "tests/lpm_ulpt_test.zig" },
        .{ .name = "i3c_i2c_peripheral", .source = "src/internal/i3c_i2c_peripheral.zig", .root = "tests/i3c_i2c_peripheral_test.zig" },
        .{ .name = "i3c_i2c_errors", .source = "src/internal/i3c_i2c_errors.zig", .root = "tests/i3c_i2c_errors_test.zig" },
        .{ .name = "i3c_i2c_scan", .source = "src/internal/i3c_i2c_scan.zig", .root = "tests/i3c_i2c_scan_test.zig" },
        .{ .name = "i3c_i2c_abort", .source = "src/internal/i3c_i2c_abort.zig", .root = "tests/i3c_i2c_abort_test.zig" },
        .{ .name = "i3c_i2c_irq", .source = "src/internal/i3c_i2c_irq.zig", .root = "tests/i3c_i2c_irq_test.zig" },
        .{ .name = "mstp_ids", .source = "src/internal/mstp_ids.zig", .root = "tests/mstp_ids_test.zig" },
        .{ .name = "mstp", .source = "src/internal/mstp.zig", .root = "tests/mstp_test.zig" },
        .{ .name = "periph_alias", .source = "src/internal/periph_alias.zig", .root = "tests/periph_alias_test.zig" },
        .{ .name = "isr_globals", .source = "src/internal/isr_globals.zig", .root = "tests/isr_globals_test.zig" },
        .{ .name = "exit_stop", .source = "src/internal/exit_stop.zig", .root = "tests/exit_stop_test.zig" },
        .{ .name = "ether_phy", .source = "src/internal/ether_phy.zig", .root = "tests/ether_phy_test.zig" },
        .{ .name = "mpc", .source = "src/internal/mpc.zig", .root = "tests/mpc_test.zig" },
        .{ .name = "doc", .source = "src/internal/doc.zig", .root = "tests/doc_test.zig" },
        .{ .name = "cac", .source = "src/internal/cac.zig", .root = "tests/cac_test.zig" },
        .{ .name = "epaper_geom", .source = "src/internal/epaper_geom.zig", .root = "tests/epaper_geom_test.zig" },
        .{ .name = "pwr", .source = "src/internal/pwr.zig", .root = "tests/pwr_test.zig" },
        .{ .name = "sau", .source = "src/internal/sau.zig", .root = "tests/sau_test.zig" },
        .{ .name = "ethosu_shim", .source = "src/internal/ethosu_shim.zig", .root = "tests/ethosu_shim_test.zig" },
        .{ .name = "crc", .source = "src/internal/crc.zig", .root = "tests/crc_test.zig" },
        .{ .name = "mipi_phy_ops", .source = "src/internal/mipi_phy_ops.zig", .root = "tests/mipi_phy_ops_test.zig" },
        .{ .name = "spi_b_dma", .source = "src/internal/spi_b_dma.zig", .root = "tests/spi_b_dma_test.zig" },
        .{ .name = "tsn", .source = "src/internal/tsn.zig", .root = "tests/tsn_test.zig" },
        .{ .name = "acmphs", .source = "src/internal/acmphs.zig", .root = "tests/acmphs_test.zig" },
        .{ .name = "sci_spi", .source = "src/internal/sci_spi.zig", .root = "tests/sci_spi_test.zig" },
        .{ .name = "canfd_timing", .source = "src/internal/canfd_timing.zig", .root = "tests/canfd_timing_test.zig" },
        .{ .name = "dotf_power", .source = "src/internal/dotf_power.zig", .root = "tests/dotf_power_test.zig" },
        .{ .name = "dotf_status", .source = "src/internal/dotf_status.zig", .root = "tests/dotf_status_test.zig" },
        .{ .name = "dotf_handler", .source = "src/internal/dotf_handler.zig", .root = "tests/dotf_handler_test.zig" },
        .{ .name = "dotf_state", .source = "src/internal/dotf_state.zig", .root = "tests/dotf_state_test.zig" },
        .{ .name = "dotf_life", .source = "src/internal/dotf_life.zig", .root = "tests/dotf_life_test.zig" },
        .{ .name = "dotf_region", .source = "src/internal/dotf_region.zig", .root = "tests/dotf_region_test.zig" },
        .{ .name = "dotf_ctrl", .source = "src/internal/dotf_ctrl.zig", .root = "tests/dotf_ctrl_test.zig" },
        .{ .name = "dotf_key", .source = "src/internal/dotf_key.zig", .root = "tests/dotf_key_test.zig" },
        .{ .name = "eth_gwca_events", .source = "src/internal/eth_gwca_events.zig", .root = "tests/eth_gwca_events_test.zig" },
        .{ .name = "eth_gwca_mode", .source = "src/internal/eth_gwca_mode.zig", .root = "tests/eth_gwca_mode_test.zig" },
        .{ .name = "eth_gwca_bringup", .source = "src/internal/eth_gwca_bringup.zig", .root = "tests/eth_gwca_bringup_test.zig" },
        .{ .name = "eth_gwca_rx", .source = "src/internal/eth_gwca_rx.zig", .root = "tests/eth_gwca_rx_test.zig" },
        .{ .name = "eth_gwca_recv", .source = "src/internal/eth_gwca_recv.zig", .root = "tests/eth_gwca_recv_test.zig" },
        .{ .name = "eth_gwca_send", .source = "src/internal/eth_gwca_send.zig", .root = "tests/eth_gwca_send_test.zig" },
        .{ .name = "eth_gwca_open", .source = "src/internal/eth_gwca_open.zig", .root = "tests/eth_gwca_open_test.zig" },
        .{ .name = "eth_gwca_life", .source = "src/internal/eth_gwca_life.zig", .root = "tests/eth_gwca_life_test.zig" },
        .{ .name = "rtc_events", .source = "src/internal/rtc_events.zig", .root = "tests/rtc_events_test.zig" },
        .{ .name = "rtc_stop", .source = "src/internal/rtc_stop.zig", .root = "tests/rtc_stop_test.zig" },
        .{ .name = "rtc_calendar", .source = "src/internal/rtc_calendar.zig", .root = "tests/rtc_calendar_test.zig" },
        .{ .name = "rtc_init", .source = "src/internal/rtc_init.zig", .root = "tests/rtc_init_test.zig" },
        .{ .name = "usb_pvnd", .source = "src/internal/usb_pvnd.zig", .root = "tests/usb_pvnd_test.zig" },
        .{ .name = "canfd_afl", .source = "src/internal/canfd_afl.zig", .root = "tests/canfd_afl_test.zig" },
        .{ .name = "cgc_eswclk", .source = "src/internal/cgc_eswclk.zig", .root = "tests/cgc_eswclk_test.zig" },
        .{ .name = "cgc_usb", .source = "src/internal/cgc_usb.zig", .root = "tests/cgc_usb_test.zig" },
        .{ .name = "usb_core", .source = "src/internal/usb_core.zig", .root = "tests/usb_core_test.zig" },
        .{ .name = "usb_phy", .source = "src/internal/usb_phy.zig", .root = "tests/usb_phy_test.zig" },
        .{ .name = "usb_device", .source = "src/internal/usb_device.zig", .root = "tests/usb_device_test.zig" },
        .{ .name = "usb_xfer", .source = "src/internal/usb_xfer.zig", .root = "tests/usb_xfer_test.zig" },
        .{ .name = "usb_irq", .source = "src/internal/usb_irq.zig", .root = "tests/usb_irq_test.zig" },
        .{ .name = "dac_b", .source = "src/internal/dac_b.zig", .root = "tests/dac_b_test.zig" },
        .{ .name = "usb_pprn", .source = "src/internal/usb_pprn.zig", .root = "tests/usb_pprn_test.zig" },
        .{ .name = "usb_phid", .source = "src/internal/usb_phid.zig", .root = "tests/usb_phid_test.zig" },
        .{ .name = "rmac", .source = "src/internal/rmac.zig", .root = "tests/rmac_test.zig" },
        .{ .name = "rmac_phy", .source = "src/internal/rmac_phy.zig", .root = "tests/rmac_phy_test.zig" },
        .{ .name = "rmac_mgmt", .source = "src/internal/rmac_mgmt.zig", .root = "tests/rmac_mgmt_test.zig" },
        .{ .name = "canfd_frame", .source = "src/internal/canfd_frame.zig", .root = "tests/canfd_frame_test.zig" },
        .{ .name = "canfd_events", .source = "src/internal/canfd_events.zig", .root = "tests/canfd_events_test.zig" },
        .{ .name = "canfd_ctrl", .source = "src/internal/canfd_ctrl.zig", .root = "tests/canfd_ctrl_test.zig" },
        .{ .name = "canfd_filter", .source = "src/internal/canfd_filter.zig", .root = "tests/canfd_filter_test.zig" },
        .{ .name = "canfd_mode", .source = "src/internal/canfd_mode.zig", .root = "tests/canfd_mode_test.zig" },
        .{ .name = "canfd_init", .source = "src/internal/canfd_init.zig", .root = "tests/canfd_init_test.zig" },
        .{ .name = "xspi_events", .source = "src/internal/xspi_events.zig", .root = "tests/xspi_events_test.zig" },
        .{ .name = "xspi_xip", .source = "src/internal/xspi_xip.zig", .root = "tests/xspi_xip_test.zig" },
        .{ .name = "xspi_reset", .source = "src/internal/xspi_reset.zig", .root = "tests/xspi_reset_test.zig" },
        .{ .name = "xspi_init", .source = "src/internal/xspi_init.zig", .root = "tests/xspi_init_test.zig" },
        .{ .name = "xspi_cmd", .source = "src/internal/xspi_cmd.zig", .root = "tests/xspi_cmd_test.zig" },
        .{ .name = "xspi_read", .source = "src/internal/xspi_read.zig", .root = "tests/xspi_read_test.zig" },
        .{ .name = "xspi_program", .source = "src/internal/xspi_program.zig", .root = "tests/xspi_program_test.zig" },
        .{ .name = "i2c_bus", .source = "src/internal/i2c_bus.zig", .root = "tests/i2c_bus_test.zig" },
        .{ .name = "i2c_xfer", .source = "src/internal/i2c_xfer.zig", .root = "tests/i2c_xfer_test.zig" },
        .{ .name = "wdt_ofs", .source = "src/internal/wdt_ofs.zig", .root = "tests/wdt_ofs_test.zig" },
        .{ .name = "wdt_timing", .source = "src/internal/wdt_timing.zig", .root = "tests/wdt_timing_test.zig" },
        .{ .name = "wdt_subs", .source = "src/internal/wdt_subs.zig", .root = "tests/wdt_subs_test.zig" },
        .{ .name = "wdt_ctrl", .source = "src/internal/wdt_ctrl.zig", .root = "tests/wdt_ctrl_test.zig" },
        .{ .name = "spi_b_clock", .source = "src/internal/spi_b_clock.zig", .root = "tests/spi_b_clock_test.zig" },
        .{ .name = "spi_b_events", .source = "src/internal/spi_b_events.zig", .root = "tests/spi_b_events_test.zig" },
        .{ .name = "spi_b_setup", .source = "src/internal/spi_b_setup.zig", .root = "tests/spi_b_setup_test.zig" },
        .{ .name = "spi_b_xfer", .source = "src/internal/spi_b_xfer.zig", .root = "tests/spi_b_xfer_test.zig" },
        .{ .name = "sci_cfg", .source = "src/internal/sci_cfg.zig", .root = "tests/sci_cfg_test.zig" },
        .{ .name = "sci_ctl", .source = "src/internal/sci_ctl.zig", .root = "tests/sci_ctl_test.zig" },
        .{ .name = "dtc", .source = "src/internal/dtc.zig", .root = "tests/dtc_test.zig" },
        .{ .name = "eth_gptp", .source = "src/internal/eth_gptp.zig", .root = "tests/eth_gptp_test.zig" },
        .{ .name = "etha_tas", .source = "src/internal/etha_tas.zig", .root = "tests/etha_tas_test.zig" },
        .{ .name = "etha_stats", .source = "src/internal/etha_stats.zig", .root = "tests/etha_stats_test.zig" },
        .{ .name = "etha_cfg", .source = "src/internal/etha_cfg.zig", .root = "tests/etha_cfg_test.zig" },
        .{ .name = "etha_irq", .source = "src/internal/etha_irq.zig", .root = "tests/etha_irq_test.zig" },
        .{ .name = "etha_cbs", .source = "src/internal/etha_cbs.zig", .root = "tests/etha_cbs_test.zig" },
        .{ .name = "etha_life", .source = "src/internal/etha_life.zig", .root = "tests/etha_life_test.zig" },
        .{ .name = "i3c_ctl", .source = "src/internal/i3c_ctl.zig", .root = "tests/i3c_ctl_test.zig" },
        .{ .name = "i3c_life", .source = "src/internal/i3c_life.zig", .root = "tests/i3c_life_test.zig" },
        .{ .name = "i3c_ccc", .source = "src/internal/i3c_ccc.zig", .root = "tests/i3c_ccc_test.zig" },
        .{ .name = "i3c_xfer", .source = "src/internal/i3c_xfer.zig", .root = "tests/i3c_xfer_test.zig" },
        .{ .name = "i3c_compat", .source = "src/internal/i3c_compat.zig", .root = "tests/i3c_compat_test.zig" },
        .{ .name = "i3c_ibi", .source = "src/internal/i3c_ibi.zig", .root = "tests/i3c_ibi_test.zig" },
        .{ .name = "sci_dma_isr", .source = "src/internal/sci_dma_isr.zig", .root = "tests/sci_dma_isr_test.zig" },
        .{ .name = "ceu_init_regs", .source = "src/internal/ceu_init_regs.zig", .root = "tests/ceu_init_regs_test.zig" },
        .{ .name = "usb_pmsc_scsi", .source = "src/internal/usb_pmsc_scsi.zig", .root = "tests/usb_pmsc_scsi_test.zig" },
        .{ .name = "pdm", .source = "src/internal/pdm.zig", .root = "tests/pdm_test.zig" },
        .{ .name = "spi_b_target", .source = "src/internal/spi_b_target.zig", .root = "tests/spi_b_target_test.zig" },
        .{ .name = "ulpt", .source = "src/internal/ulpt.zig", .root = "tests/ulpt_test.zig" },
        .{ .name = "poeg", .source = "src/internal/poeg.zig", .root = "tests/poeg_test.zig" },
        .{ .name = "bkup_tamper", .source = "src/internal/bkup_tamper.zig", .root = "tests/bkup_tamper_test.zig" },
        .{ .name = "bkup", .source = "src/internal/bkup.zig", .root = "tests/bkup_test.zig" },
        .{ .name = "glcdc_layer", .source = "src/internal/glcdc_layer.zig", .root = "tests/glcdc_layer_test.zig" },
        .{ .name = "ssie_stream", .source = "src/internal/ssie_stream.zig", .root = "tests/ssie_stream_test.zig" },
        .{ .name = "ipc_sem_ring", .source = "src/internal/ipc_sem_ring.zig", .root = "tests/ipc_sem_ring_test.zig" },
        .{ .name = "sdramc", .source = "src/internal/sdramc.zig", .root = "tests/sdramc_test.zig" },
        .{ .name = "adc_selfdiag", .source = "src/internal/adc_selfdiag.zig", .root = "tests/adc_selfdiag_test.zig" },
        .{ .name = "cache", .source = "src/internal/cache.zig", .root = "tests/cache_test.zig" },
        .{ .name = "usb_paud", .source = "src/internal/usb_paud.zig", .root = "tests/usb_paud_test.zig" },
        .{ .name = "eth_link", .source = "src/internal/eth_link.zig", .root = "tests/eth_link_test.zig" },
        .{ .name = "smbus", .source = "src/internal/smbus.zig", .root = "tests/smbus_test.zig" },
        .{ .name = "usb_cdc", .source = "src/internal/usb_cdc.zig", .root = "tests/usb_cdc_test.zig" },
        .{ .name = "lvd_events", .source = "src/internal/lvd_events.zig", .root = "tests/lvd_events_test.zig" },
        .{ .name = "lvd_runtime", .source = "src/internal/lvd_runtime.zig", .root = "tests/lvd_runtime_test.zig" },
        .{ .name = "dmac", .source = "src/internal/dmac.zig", .root = "tests/dmac_test.zig" },
        .{ .name = "eth_gwca_queue", .source = "src/internal/eth_gwca_queue.zig", .root = "tests/eth_gwca_queue_test.zig" },
        .{ .name = "reset", .source = "src/internal/reset.zig", .root = "tests/reset_test.zig" },
        .{ .name = "sci_lin", .source = "src/internal/sci_lin.zig", .root = "tests/sci_lin_test.zig" },
        .{ .name = "dual_core", .source = "src/internal/dual_core.zig", .root = "tests/dual_core_test.zig" },
        .{ .name = "usb_host_bulk", .source = "src/internal/usb_host_bulk.zig", .root = "tests/usb_host_bulk_test.zig" },
        .{ .name = "usb_host_ctrl", .source = "src/internal/usb_host_ctrl.zig", .root = "tests/usb_host_ctrl_test.zig" },
        .{ .name = "usb_hhid", .source = "src/internal/usb_hhid.zig", .root = "tests/usb_hhid_test.zig" },
        .{ .name = "usb_hcdc", .source = "src/internal/usb_hcdc.zig", .root = "tests/usb_hcdc_test.zig" },
        .{ .name = "usb_hcdc_ecm", .source = "src/internal/usb_hcdc_ecm.zig", .root = "tests/usb_hcdc_ecm_test.zig" },
        .{ .name = "usb_hmsc", .source = "src/internal/usb_hmsc.zig", .root = "tests/usb_hmsc_test.zig" },
        .{ .name = "usb_hmsc_enum", .source = "src/internal/usb_hmsc_enum.zig", .root = "tests/usb_hmsc_enum_test.zig" },
        .{ .name = "usb_haud", .source = "src/internal/usb_haud.zig", .root = "tests/usb_haud_test.zig" },
        .{ .name = "flash_irq", .source = "src/internal/flash_irq.zig", .root = "tests/flash_irq_test.zig" },
        .{ .name = "usb_pmsc", .source = "src/internal/usb_pmsc.zig", .root = "tests/usb_pmsc_test.zig" },
        .{ .name = "ble", .source = "src/internal/ble.zig", .root = "tests/ble_test.zig" },
        .{ .name = "gpio_pins", .source = "src/internal/gpio_pins.zig", .root = "tests/gpio_pins_test.zig" },
        .{ .name = "isr", .source = "src/internal/isr.zig", .root = "tests/isr_test.zig" },
        .{ .name = "rmac_phy_drv", .source = "src/internal/rmac_phy_drv.zig", .root = "tests/rmac_phy_drv_test.zig" },
        .{ .name = "mipi_csi_irq", .source = "src/internal/mipi_csi_irq.zig", .root = "tests/mipi_csi_irq_test.zig" },
        .{ .name = "mipi_dsi_cmd", .source = "src/internal/mipi_dsi_cmd.zig", .root = "tests/mipi_dsi_cmd_test.zig" },
        .{ .name = "mipi_csi_status", .source = "src/internal/mipi_csi_status.zig", .root = "tests/mipi_csi_status_test.zig" },
        .{ .name = "mipi_csi_config", .source = "src/internal/mipi_csi_config.zig", .root = "tests/mipi_csi_config_test.zig" },
        .{ .name = "mipi_csi_info", .source = "src/internal/mipi_csi_info.zig", .root = "tests/mipi_csi_info_test.zig" },
        .{ .name = "mipi_csi_lifecycle", .source = "src/internal/mipi_csi_lifecycle.zig", .root = "tests/mipi_csi_lifecycle_test.zig" },
        .{ .name = "mipi_dsi_lanes", .source = "src/internal/mipi_dsi_lanes.zig", .root = "tests/mipi_dsi_lanes_test.zig" },
        .{ .name = "mipi_dsi_lifecycle", .source = "src/internal/mipi_dsi_lifecycle.zig", .root = "tests/mipi_dsi_lifecycle_test.zig" },
        .{ .name = "mipi_dsi_status", .source = "src/internal/mipi_dsi_status.zig", .root = "tests/mipi_dsi_status_test.zig" },
        .{ .name = "mipi_dsi_video", .source = "src/internal/mipi_dsi_video.zig", .root = "tests/mipi_dsi_video_test.zig" },
        .{ .name = "mipi_dsi_dispatch", .source = "src/internal/mipi_dsi_dispatch.zig", .root = "tests/mipi_dsi_dispatch_test.zig" },
        .{ .name = "fpu_probe", .source = "src/fpu_probe_abi.zig", .root = "tests/fpu_probe_test.zig" },
        .{ .name = "mipi_dsi_command", .source = "src/internal/mipi_dsi_command.zig", .root = "tests/mipi_dsi_command_test.zig" },
        .{ .name = "i2c_status", .source = "src/internal/i2c_status.zig", .root = "tests/i2c_status_test.zig" },
        .{ .name = "i2c_bitrate", .source = "src/internal/i2c_bitrate.zig", .root = "tests/i2c_bitrate_test.zig" },
        .{ .name = "i2c_config", .source = "src/internal/i2c_config.zig", .root = "tests/i2c_config_test.zig" },
        .{ .name = "i2c_target", .source = "src/internal/i2c_target.zig", .root = "tests/i2c_target_test.zig" },
        .{ .name = "usb_hhub", .source = "src/internal/usb_hhub.zig", .root = "tests/usb_hhub_test.zig" },
        .{ .name = "usb_composite", .source = "src/internal/usb_composite.zig", .root = "tests/usb_composite_test.zig" },
        .{ .name = "vreg", .source = "src/internal/vreg.zig", .root = "tests/vreg_test.zig" },
        .{ .name = "rsip_devsec", .source = "src/internal/rsip_devsec.zig", .root = "tests/rsip_devsec_test.zig" },
        .{ .name = "rsip_protected", .source = "src/internal/rsip_protected.zig", .root = "tests/rsip_protected_test.zig" },
        .{ .name = "touch", .source = "src/internal/touch.zig", .root = "tests/touch_test.zig" },
        .{ .name = "sdcard", .source = "src/internal/sdcard.zig", .root = "tests/sdcard_test.zig" },
        .{ .name = "sdhi", .source = "src/internal/sdhi.zig", .root = "tests/sdhi_test.zig" },
        .{ .name = "lpm", .source = "src/internal/lpm.zig", .root = "tests/lpm_test.zig" },
        .{ .name = "cnecc", .source = "src/internal/cnecc.zig", .root = "tests/cnecc_test.zig" },
        .{ .name = "lvd", .source = "src/internal/lvd.zig", .root = "tests/lvd_test.zig" },
        .{ .name = "sram", .source = "src/internal/sram.zig", .root = "tests/sram_test.zig" },
        .{ .name = "pdg", .source = "src/internal/pdg.zig", .root = "tests/pdg_test.zig" },
        .{ .name = "agt", .source = "src/internal/agt.zig", .root = "tests/agt_test.zig" },
        .{ .name = "gpt", .source = "src/internal/gpt.zig", .root = "tests/gpt_test.zig" },
        .{ .name = "flash", .source = "src/internal/flash.zig", .root = "tests/flash_test.zig" },
        .{ .name = "flash_arc", .source = "src/internal/flash_arc.zig", .root = "tests/flash_arc_test.zig" },
        .{ .name = "flash_ctl", .source = "src/internal/flash_ctl.zig", .root = "tests/flash_ctl_test.zig" },
        .{ .name = "flash_cfgset", .source = "src/internal/flash_cfgset.zig", .root = "tests/flash_cfgset_test.zig" },
        .{ .name = "dma", .source = "src/internal/dma.zig", .root = "tests/dma_test.zig" },
        .{ .name = "drw", .source = "src/internal/drw.zig", .root = "tests/drw_test.zig" },
        .{ .name = "drw_draw", .source = "src/internal/drw_draw.zig", .root = "tests/drw_draw_test.zig" },
        .{ .name = "drw_mve", .source = "src/internal/drw_mve.zig", .root = "tests/drw_mve_test.zig" },
        .{ .name = "drw_mve_blit", .source = "src/internal/drw_mve_blit.zig", .root = "tests/drw_mve_blit_test.zig" },
        .{ .name = "cgc", .source = "src/internal/cgc.zig", .root = "tests/cgc_test.zig" },
        .{ .name = "adc", .source = "src/internal/adc.zig", .root = "tests/adc_test.zig" },
        .{ .name = "dlm", .source = "src/internal/dlm.zig", .root = "tests/dlm_test.zig" },
        .{ .name = "npu", .source = "src/internal/npu.zig", .root = "tests/npu_test.zig" },
        .{ .name = "npu_loader", .source = "src/internal/npu_loader.zig", .root = "tests/npu_loader_test.zig" },
        .{ .name = "glcdc", .source = "src/internal/glcdc.zig", .root = "tests/glcdc_test.zig" },
        .{ .name = "mipi_phy", .source = "src/internal/mipi_phy.zig", .root = "tests/mipi_phy_test.zig" },
        .{ .name = "mipi_phy_timing", .source = "src/internal/mipi_phy_timing.zig", .root = "tests/mipi_phy_timing_test.zig" },
        .{ .name = "epaper", .source = "src/internal/epaper.zig", .root = "tests/epaper_test.zig" },
        .{ .name = "sci", .source = "src/internal/sci.zig", .root = "tests/sci_test.zig" },
        .{ .name = "i3c_i2c", .source = "src/internal/i3c_i2c.zig", .root = "tests/i3c_i2c_test.zig" },
        .{ .name = "ssie", .source = "src/internal/ssie.zig", .root = "tests/ssie_test.zig" },
        .{ .name = "ipc", .source = "src/internal/ipc.zig", .root = "tests/ipc_test.zig" },
        .{ .name = "ceu", .source = "src/internal/ceu.zig", .root = "tests/ceu_test.zig" },
        .{ .name = "vin", .source = "src/internal/vin.zig", .root = "tests/vin_test.zig" },
        .{ .name = "rsip", .source = "src/internal/rsip.zig", .root = "tests/rsip_test.zig" },
        .{ .name = "rsip_cipher", .source = "src/internal/rsip_cipher.zig", .root = "tests/rsip_cipher_test.zig" },
        .{ .name = "rsip_asym", .source = "src/internal/rsip_asym.zig", .root = "tests/rsip_asym_test.zig" },
        .{ .name = "rsip_ecc", .source = "src/internal/rsip_ecc.zig", .root = "tests/rsip_ecc_test.zig" },
        .{ .name = "rsip_rsa", .source = "src/internal/rsip_rsa.zig", .root = "tests/rsip_rsa_test.zig" },
        .{ .name = "rsip_key_injection", .source = "src/internal/rsip_key_injection.zig", .root = "tests/rsip_key_injection_test.zig" },
        .{ .name = "audio_source_pdm", .source = "src/audio_source_pdm_abi.zig", .root = "tests/audio_source_pdm_test.zig" },
        .{ .name = "audio_source_pdm_policy", .source = "src/internal/audio_source_pdm.zig", .root = "tests/audio_source_pdm_policy_test.zig" },
        .{ .name = "camera_source_ceu", .source = "src/camera_source_ceu_abi.zig", .root = "tests/camera_source_ceu_test.zig" },
        .{ .name = "camera_ov5640_open", .source = "src/camera_ov5640_open_abi.zig", .root = "tests/camera_ov5640_open_test.zig" },
    };
    for (units) |unit| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(unit.root),
            .target = target,
            .optimize = optimize,
        });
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
        test_module.addImport(unit.name, unit_module);
        test_module.addImport("ra8_hal_options", options_module);
        if (std.mem.eql(u8, unit.name, "audio_source_pdm")) {
            test_module.linkLibrary(ra8_audio_lib);
        }
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }
    addFpuLoweringCheck(b, test_step);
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
            .root_source_file = b.path("src/fpu_probe_abi.zig"),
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

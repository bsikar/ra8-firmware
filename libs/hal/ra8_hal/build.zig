//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_hal` (Zig RA8 peripheral HAL archive and module).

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
    const fw_audio_mod = fw_audio_dep.module("fw_audio");
    const camera_abi_types_mod = b.dependency("fw_camera", .{
        .target = target,
        .optimize = optimize,
    }).module("camera_abi_types");
    const npu_vela_mod = b.dependency("fw_npu", .{
        .target = target,
        .optimize = optimize,
    }).module("npu_vela");
    // A TrustZone Non-secure image reaches peripherals through the IDAU
    // bit[28]=1 alias (`periph_ns_alias`, RA8FW-833). Units read it
    // as `@import("ra8_hal_options").periph_ns_alias` at comptime, so the
    // default archive is unchanged.
    const ra8_regs_mod = b.addModule("ra8_regs", .{
        .root_source_file = b.path("src/regs/root.zig"),
    });

    const McuVariant = enum { ra8d2, ra8p1, ra8e1, ra4t1 };
    const mcu_variant = b.option(McuVariant, "mcu_variant", "Target Renesas RA MCU variant (ra8d2, ra8p1, ra8e1, ra4t1)") orelse .ra8d2;
    const ns_alias = b.option(bool, "periph_ns_alias", "Reach peripherals through the IDAU bit[28]=1 Non-secure alias") orelse false;
    // RA8FW-845: the ofs_words unit owns the .option_setting_* placement.
    const options = b.addOptions();
    options.addOption(McuVariant, "mcu_variant", mcu_variant);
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
    options.addOption(bool, "has_core_arch", false);
    const options_module = options.createModule();
    const ra8_hal_mod = b.addModule("ra8_hal", .{
        .root_source_file = b.path("src/ra8_hal.zig"),
        .imports = &.{
            .{ .name = "ra8_hal_options", .module = options_module },
            .{ .name = "fw_if", .module = fw_if_mod },
            .{ .name = "ra8_regs", .module = ra8_regs_mod },
            .{ .name = "audio_abi_types", .module = audio_abi_types_mod },
            .{ .name = "camera_abi_types", .module = camera_abi_types_mod },
            .{ .name = "npu_vela", .module = npu_vela_mod },
        },
    });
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
    library.root_module.addImport("ra8_regs", ra8_regs_mod);
    library.root_module.addImport("audio_abi_types", audio_abi_types_mod);
    library.root_module.addImport("camera_abi_types", camera_abi_types_mod);
    library.root_module.addImport("npu_vela", npu_vela_mod);
    library.bundle_compiler_rt = false;
    const ofs_obj = b.addObject(.{
        .name = "ra8_hal_ofs_words",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/ofs_words.zig"),
            .target = target,
            .optimize = optimize,
            .pic = true,
            .unwind_tables = unwind,
        }),
    });
    ofs_obj.root_module.addImport("ra8_hal_options", options_module);
    ofs_obj.bundle_compiler_rt = false;
    ofs_obj.link_function_sections = true;
    ofs_obj.link_data_sections = true;
    library.root_module.addObject(ofs_obj);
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
        .{ .name = "eth_coma", .source = "src/internal/eth_coma.zig", .root = null },
        .{ .name = "bscan", .source = "src/internal/bscan.zig", .root = null },
        .{ .name = "eth_mfwd", .source = "src/internal/eth_mfwd.zig", .root = null },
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
        .{ .name = "mpc", .source = "src/internal/mpc.zig", .root = null },
        .{ .name = "doc", .source = "src/internal/doc.zig", .root = null },
        .{ .name = "cac", .source = "src/internal/cac.zig", .root = null },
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
        .{ .name = "gpio_pins", .source = "src/internal/gpio_pins.zig", .root = null },
        .{ .name = "isr", .source = "src/internal/isr.zig", .root = null },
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
        .{ .name = "audio_source_pdm", .source = "src/audio_source_pdm.zig", .root = null },
        .{ .name = "audio_source_pdm_policy", .source = "src/internal/audio_source_pdm.zig", .root = null },
        .{ .name = "camera_source_ceu", .source = "src/camera_source_ceu.zig", .root = null },
        .{ .name = "rmpu", .source = "src/internal/rmpu.zig", .root = null },
        .{ .name = "bus", .source = "src/internal/bus.zig", .root = null },
        .{ .name = "cache_m33", .source = "src/internal/cache_m33.zig", .root = null },
        .{ .name = "tcm", .source = "src/internal/tcm.zig", .root = null },
        .{ .name = "cpu_ocd", .source = "src/internal/cpu_ocd.zig", .root = null },
        .{ .name = "periph_dma", .source = "src/internal/periph_dma.zig", .root = null },
        .{ .name = "faci", .source = "src/internal/faci.zig", .root = null },
        .{ .name = "sci_classic", .source = "src/internal/sci_classic.zig", .root = null },
        .{ .name = "adc12", .source = "src/internal/adc12.zig", .root = null },
        .{ .name = "etherc0", .source = "src/internal/etherc0.zig", .root = null },
        .{ .name = "tfu", .source = "src/internal/tfu.zig", .root = null },
        .{ .name = "fcache", .source = "src/internal/fcache.zig", .root = null },
        .{ .name = "ra8_hal", .source = "src/ra8_hal.zig", .root = null },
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
        unit_module.addImport("ra8_regs", ra8_regs_mod);
        unit_module.addImport("audio_abi_types", audio_abi_types_mod);
        unit_module.addImport("camera_abi_types", camera_abi_types_mod);
        unit_module.addImport("npu_vela", npu_vela_mod);
        if (std.mem.eql(u8, unit.name, "audio_source_pdm")) {
            unit_module.addImport("fw_audio", fw_audio_mod);
        }
        const test_module = if (unit.root) |test_root| blk: {
            const tm = b.createModule(.{
                .root_source_file = b.path(test_root),
                .target = target,
                .optimize = optimize,
            });
            tm.addImport(unit.name, unit_module);
            tm.addImport("ra8_hal_options", options_module);
            break :blk tm;
        } else unit_module;
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }
    addFpuLoweringCheck(b, test_step);

    // Zig register package inline unit and ABI/layout contract tests.
    const regs_test_mod = b.createModule(.{
        .root_source_file = b.path("src/regs/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const regs_tests = b.addTest(.{ .root_module = regs_test_mod });
    test_step.dependOn(&b.addRunArtifact(regs_tests).step);

    // Multi-MCU boot & driver contract tests (host, zero circular dep on ra8_mpu).
    const boot_mocks = b.addWriteFiles();
    const mock_mpu_src = boot_mocks.add("mock_ra8_mpu.zig",
        \\pub const BootProfile = enum(u8) { ra8d2, ra8p1, ra8e1, ra4t1, cpu1_m33 };
        \\pub fn applyBootMap() u16 { return 0; }
        \\pub fn applyBootMapFor(_: BootProfile) u16 { return 0; }
        \\
    );
    const mock_tz_src = boot_mocks.add("mock_trustzone_init.zig",
        \\pub fn trustzoneInit() void {}
        \\
    );
    const mock_arch_src = boot_mocks.add("mock_fw_arch_armv8m.zig",
        \\pub const exception = struct {
        \\    pub fn ra8_exception_report_nmi(_: *const anyopaque, _: u32) noreturn {
        \\        unreachable;
        \\    }
        \\};
        \\
    );
    const boot_opts_test = b.addOptions();
    boot_opts_test.addOption(bool, "trust_zone", false);
    boot_opts_test.addOption(bool, "cache_mpu", false);
    boot_opts_test.addOption(bool, "mpu_via_hal", false);
    boot_opts_test.addOption(bool, "cache_via_hal", false);
    boot_opts_test.addOption(bool, "cgc_before_tz", false);
    boot_opts_test.addOption(bool, "ns_xip", false);
    boot_opts_test.addOption(bool, "is_ra8p1", mcu_variant == .ra8p1);
    boot_opts_test.addOption(bool, "is_cpu1", false);
    boot_opts_test.addOption(McuVariant, "mcu_variant", mcu_variant);
    const boot_opts_test_mod = boot_opts_test.createModule();

    const mock_mpu_mod = b.createModule(.{ .root_source_file = mock_mpu_src, .target = target, .optimize = optimize });
    const mock_tz_mod = b.createModule(.{ .root_source_file = mock_tz_src, .target = target, .optimize = optimize });
    const mock_arch_mod = b.createModule(.{ .root_source_file = mock_arch_src, .target = target, .optimize = optimize });

    const vt_test_mod = b.createModule(.{
        .root_source_file = b.path("src/boot/vector_table.zig"),
        .target = target,
        .optimize = optimize,
    });
    const sys_test_mod = b.createModule(.{
        .root_source_file = b.path("src/boot/system_init.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "boot_options", .module = boot_opts_test_mod },
            .{ .name = "ra8_mpu", .module = mock_mpu_mod },
            .{ .name = "ra8_hal", .module = ra8_hal_mod },
            .{ .name = "trustzone_init", .module = mock_tz_mod },
        },
    });
    const nmi_test_mod = b.createModule(.{
        .root_source_file = b.path("src/boot/nmi_exception.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_arch_armv8m", .module = mock_arch_mod },
            .{ .name = "ra8_hal", .module = ra8_hal_mod },
        },
    });
    const multi_mcu_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/multi_mcu_boot_test.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "ra8_hal_options", .module = options_module },
            .{ .name = "ra8_regs", .module = ra8_regs_mod },
            .{ .name = "ra8_hal", .module = ra8_hal_mod },
            .{ .name = "vector_table", .module = vt_test_mod },
            .{ .name = "system_init", .module = sys_test_mod },
            .{ .name = "nmi_exception", .module = nmi_test_mod },
        },
    });
    const multi_mcu_tests = b.addTest(.{ .root_module = multi_mcu_test_mod });
    test_step.dependOn(&b.addRunArtifact(multi_mcu_tests).step);

    // Freestanding Cortex-M85 and Cortex-M33 verification for ra8_regs, all ra8_hal facades,
    // and all 6 MCU/core boot profiles.
    const freestanding_step = b.step(
        "freestanding-check",
        "Verify thumb-freestanding-eabihf Cortex-M85 and Cortex-M33 compilation of ra8_regs, ra8_hal, and boot units",
    );
    const fs_targets = [_]struct {
        name: []const u8,
        cpu: *const std.Target.Cpu.Model,
    }{
        .{ .name = "m85", .cpu = &std.Target.arm.cpu.cortex_m85 },
        .{ .name = "m33", .cpu = &std.Target.arm.cpu.cortex_m33 },
    };
    for (fs_targets) |ft| {
        const arm_target = b.resolveTargetQuery(.{
            .cpu_arch = .thumb,
            .cpu_model = .{ .explicit = ft.cpu },
            .os_tag = .freestanding,
            .abi = .eabihf,
        });
        const fs_opts = b.addOptions();
        fs_opts.addOption(McuVariant, "mcu_variant", mcu_variant);
        fs_opts.addOption(bool, "periph_ns_alias", ns_alias);
        fs_opts.addOption(bool, "off_target", false);
        fs_opts.addOption(bool, "insecure_stub_crypto", false);
        fs_opts.addOption(u32, "ofs1", ofs1_val);
        fs_opts.addOption(u32, "ofs1_sec", ofs1_sec_val);
        fs_opts.addOption(bool, "dlm_lockdown_opt_in", dlm_opt_in);
        fs_opts.addOption(bool, "has_core_arch", false);
        const fs_opts_mod = fs_opts.createModule();

        const fs_fw_if = b.dependency("if", .{
            .target = arm_target,
            .optimize = .ReleaseSmall,
        }).module("fw_if");
        const fs_audio_abi = b.dependency("fw_audio", .{
            .target = arm_target,
            .optimize = .ReleaseSmall,
        }).module("audio_abi_types");
        const fs_camera_abi = b.dependency("fw_camera", .{
            .target = arm_target,
            .optimize = .ReleaseSmall,
        }).module("camera_abi_types");
        const fs_npu_vela = b.dependency("fw_npu", .{
            .target = arm_target,
            .optimize = .ReleaseSmall,
        }).module("npu_vela");

        const fs_hal_mod = b.createModule(.{
            .root_source_file = b.path("src/ra8_hal.zig"),
            .target = arm_target,
            .optimize = .ReleaseSmall,
            .unwind_tables = .none,
            .imports = &.{
                .{ .name = "ra8_hal_options", .module = fs_opts_mod },
                .{ .name = "fw_if", .module = fs_fw_if },
                .{ .name = "ra8_regs", .module = ra8_regs_mod },
                .{ .name = "audio_abi_types", .module = fs_audio_abi },
                .{ .name = "camera_abi_types", .module = fs_camera_abi },
                .{ .name = "npu_vela", .module = fs_npu_vela },
            },
        });
        const regs_arm_mod = b.createModule(.{
            .root_source_file = b.path("tests/regs_freestanding_check.zig"),
            .target = arm_target,
            .optimize = .ReleaseSmall,
            .unwind_tables = .none,
        });
        regs_arm_mod.addImport("ra8_regs", ra8_regs_mod);
        regs_arm_mod.addImport("ra8_hal", fs_hal_mod);
        const regs_arm_lib = b.addLibrary(.{
            .name = b.fmt("ra8_regs_freestanding_check_{s}", .{ft.name}),
            .linkage = .static,
            .root_module = regs_arm_mod,
        });
        regs_arm_lib.bundle_compiler_rt = false;
        freestanding_step.dependOn(&regs_arm_lib.step);
    }

    // Verify freestanding ReleaseSmall compilation of boot/* across all 6 MCU/core profiles:
    // RA8D2 (M85 + CPU1 M33), RA8P1 (M85 + CPU1 M33), RA8E1 (M85), and RA4T1 (M33).
    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        .os_tag = .freestanding,
        .abi = .eabihf,
    });
    const m33_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m33 },
        .os_tag = .freestanding,
        .abi = .eabihf,
    });
    const BootProfileCheck = struct {
        label: []const u8,
        mcu: McuVariant,
        cpu1: bool,
        use_m33: bool,
    };
    const boot_profiles = [_]BootProfileCheck{
        .{ .label = "ra8d2_m85", .mcu = .ra8d2, .cpu1 = false, .use_m33 = false },
        .{ .label = "ra8d2_m33", .mcu = .ra8d2, .cpu1 = true, .use_m33 = true },
        .{ .label = "ra8p1_m85", .mcu = .ra8p1, .cpu1 = false, .use_m33 = false },
        .{ .label = "ra8p1_m33", .mcu = .ra8p1, .cpu1 = true, .use_m33 = true },
        .{ .label = "ra8e1_m85", .mcu = .ra8e1, .cpu1 = false, .use_m33 = false },
        .{ .label = "ra4t1_m33", .mcu = .ra4t1, .cpu1 = false, .use_m33 = true },
    };
    const boot_smoke_src = boot_mocks.add("boot_freestanding_smoke.zig",
        \\const vt = @import("vector_table");
        \\const sys = @import("system_init");
        \\const nmi = @import("nmi_exception");
        \\const hal = @import("ra8_hal");
        \\const App = struct {
        \\    pub fn main() noreturn {
        \\        while (true) {}
        \\    }
        \\};
        \\const dev_map = hal.regs.device_map.mapFor(sys.active_device);
        \\const Startup = vt.BindStartupFor(dev_map, App, sys.systemInit, .{});
        \\comptime {
        \\    _ = nmi;
        \\    Startup.exportVectors();
        \\}
        \\export fn _boot_smoke_keep() usize {
        \\    return nmi.nmisr_addr +% hal.bus.base_addr +% hal.cpu_ocd.base_addr;
        \\}
        \\
    );
    for (boot_profiles) |prof| {
        const prof_target = if (prof.use_m33) m33_target else m85_target;
        const prof_hal_opts = b.addOptions();
        prof_hal_opts.addOption(McuVariant, "mcu_variant", prof.mcu);
        prof_hal_opts.addOption(bool, "periph_ns_alias", ns_alias);
        prof_hal_opts.addOption(bool, "off_target", false);
        prof_hal_opts.addOption(bool, "insecure_stub_crypto", false);
        prof_hal_opts.addOption(u32, "ofs1", 0xFFFFFFFF);
        prof_hal_opts.addOption(u32, "ofs1_sec", 0xFFFFFFFF);
        prof_hal_opts.addOption(bool, "dlm_lockdown_opt_in", false);
        prof_hal_opts.addOption(bool, "has_core_arch", false);
        const prof_hal_opts_mod = prof_hal_opts.createModule();

        const prof_fw_if = b.dependency("if", .{ .target = prof_target, .optimize = .ReleaseSmall }).module("fw_if");
        const prof_audio = b.dependency("fw_audio", .{ .target = prof_target, .optimize = .ReleaseSmall }).module("audio_abi_types");
        const prof_cam = b.dependency("fw_camera", .{ .target = prof_target, .optimize = .ReleaseSmall }).module("camera_abi_types");
        const prof_npu = b.dependency("fw_npu", .{ .target = prof_target, .optimize = .ReleaseSmall }).module("npu_vela");
        const prof_hal_mod = b.createModule(.{
            .root_source_file = b.path("src/ra8_hal.zig"),
            .target = prof_target,
            .optimize = .ReleaseSmall,
            .unwind_tables = .none,
            .imports = &.{
                .{ .name = "ra8_hal_options", .module = prof_hal_opts_mod },
                .{ .name = "fw_if", .module = prof_fw_if },
                .{ .name = "ra8_regs", .module = ra8_regs_mod },
                .{ .name = "audio_abi_types", .module = prof_audio },
                .{ .name = "camera_abi_types", .module = prof_cam },
                .{ .name = "npu_vela", .module = prof_npu },
            },
        });
        const prof_boot_opts = b.addOptions();
        prof_boot_opts.addOption(bool, "trust_zone", false);
        prof_boot_opts.addOption(bool, "cache_mpu", true);
        prof_boot_opts.addOption(bool, "mpu_via_hal", true);
        prof_boot_opts.addOption(bool, "cache_via_hal", false);
        prof_boot_opts.addOption(bool, "cgc_before_tz", false);
        prof_boot_opts.addOption(bool, "ns_xip", false);
        prof_boot_opts.addOption(bool, "is_ra8p1", prof.mcu == .ra8p1);
        prof_boot_opts.addOption(bool, "is_cpu1", prof.cpu1);
        prof_boot_opts.addOption(McuVariant, "mcu_variant", prof.mcu);
        const prof_boot_opts_mod = prof_boot_opts.createModule();

        const prof_mpu_mod = b.createModule(.{ .root_source_file = mock_mpu_src, .target = prof_target, .optimize = .ReleaseSmall, .unwind_tables = .none });
        const prof_tz_mod = b.createModule(.{ .root_source_file = mock_tz_src, .target = prof_target, .optimize = .ReleaseSmall, .unwind_tables = .none });
        const prof_arch_mod = b.createModule(.{ .root_source_file = mock_arch_src, .target = prof_target, .optimize = .ReleaseSmall, .unwind_tables = .none });
        const prof_vt_mod = b.createModule(.{ .root_source_file = b.path("src/boot/vector_table.zig"), .target = prof_target, .optimize = .ReleaseSmall, .unwind_tables = .none });
        const prof_sys_mod = b.createModule(.{
            .root_source_file = b.path("src/boot/system_init.zig"),
            .target = prof_target,
            .optimize = .ReleaseSmall,
            .unwind_tables = .none,
            .imports = &.{
                .{ .name = "boot_options", .module = prof_boot_opts_mod },
                .{ .name = "ra8_mpu", .module = prof_mpu_mod },
                .{ .name = "ra8_hal", .module = prof_hal_mod },
                .{ .name = "trustzone_init", .module = prof_tz_mod },
            },
        });
        const prof_nmi_mod = b.createModule(.{
            .root_source_file = b.path("src/boot/nmi_exception.zig"),
            .target = prof_target,
            .optimize = .ReleaseSmall,
            .unwind_tables = .none,
            .imports = &.{
                .{ .name = "fw_arch_armv8m", .module = prof_arch_mod },
                .{ .name = "ra8_hal", .module = prof_hal_mod },
            },
        });
        const prof_smoke_mod = b.createModule(.{
            .root_source_file = boot_smoke_src,
            .target = prof_target,
            .optimize = .ReleaseSmall,
            .unwind_tables = .none,
            .imports = &.{
                .{ .name = "vector_table", .module = prof_vt_mod },
                .{ .name = "system_init", .module = prof_sys_mod },
                .{ .name = "nmi_exception", .module = prof_nmi_mod },
                .{ .name = "ra8_hal", .module = prof_hal_mod },
            },
        });
        const prof_obj = b.addObject(.{
            .name = b.fmt("ra8_boot_check_{s}", .{prof.label}),
            .root_module = prof_smoke_mod,
        });
        prof_obj.bundle_compiler_rt = false;
        freestanding_step.dependOn(&prof_obj.step);
    }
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
    const witness_src = b.addWriteFiles().add("fpu_probe_witness.zig",
        \\const probe = @import("fpu_probe");
        \\export fn ra8_fpu_dp_madd_witness(a: f64, b: f64, c: f64) f64 {
        \\    return probe.ra8_fpu_dp_madd(a, b, c);
        \\}
        \\
    );
    const probe_mod = b.createModule(.{
        .root_source_file = witness_src,
        .target = arm,
        .optimize = .small,
        .imports = &.{.{ .name = "fpu_probe", .module = b.createModule(.{
            .root_source_file = b.path("src/fpu_probe.zig"),
            .target = arm,
            .optimize = .small,
        }) }},
    });
    const probe = b.addObject(.{
        .name = "ra8_hal_fpu_probe_witness",
        .root_module = probe_mod,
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

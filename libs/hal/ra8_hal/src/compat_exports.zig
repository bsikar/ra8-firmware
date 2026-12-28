//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility exports for `ra8_hal`.
//! Isolates ONLY the still-externally-referenced C-ABI symbols (needed by
//! `tests/support/zig/*`, `src/boot/*`, and not-yet-migrated callers until
//! W5B/W5C). Core HAL units in `src/*.zig` are 100% pure Zig with zero
//! `export fn` and zero internal `extern fn`.

const builtin = @import("builtin");

const sram_text = if (builtin.os.tag == .freestanding and builtin.cpu.arch.isArm()) ".sram_text" else ".text";

fn Param(comptime func: anytype, comptime idx: usize) type {
    return @typeInfo(@TypeOf(func)).@"fn".param_types[idx].?;
}

fn Ret(comptime func: anytype) type {
    return @typeInfo(@TypeOf(func)).@"fn".return_type.?;
}

fn exportCompat(comptime func: anytype, comptime name: []const u8, comptime section: ?[]const u8) void {
    const n = @typeInfo(@TypeOf(func)).@"fn".param_types.len;
    const W = switch (n) {
        0 => struct {
            fn w() callconv(.c) Ret(func) {
                return func();
            }
        },
        1 => struct {
            fn w(a0: Param(func, 0)) callconv(.c) Ret(func) {
                return func(a0);
            }
        },
        2 => struct {
            fn w(a0: Param(func, 0), a1: Param(func, 1)) callconv(.c) Ret(func) {
                return func(a0, a1);
            }
        },
        3 => struct {
            fn w(a0: Param(func, 0), a1: Param(func, 1), a2: Param(func, 2)) callconv(.c) Ret(func) {
                return func(a0, a1, a2);
            }
        },
        4 => struct {
            fn w(a0: Param(func, 0), a1: Param(func, 1), a2: Param(func, 2), a3: Param(func, 3)) callconv(.c) Ret(func) {
                return func(a0, a1, a2, a3);
            }
        },
        5 => struct {
            fn w(a0: Param(func, 0), a1: Param(func, 1), a2: Param(func, 2), a3: Param(func, 3), a4: Param(func, 4)) callconv(.c) Ret(func) {
                return func(a0, a1, a2, a3, a4);
            }
        },
        6 => struct {
            fn w(a0: Param(func, 0), a1: Param(func, 1), a2: Param(func, 2), a3: Param(func, 3), a4: Param(func, 4), a5: Param(func, 5)) callconv(.c) Ret(func) {
                return func(a0, a1, a2, a3, a4, a5);
            }
        },
        7 => struct {
            fn w(a0: Param(func, 0), a1: Param(func, 1), a2: Param(func, 2), a3: Param(func, 3), a4: Param(func, 4), a5: Param(func, 5), a6: Param(func, 6)) callconv(.c) Ret(func) {
                return func(a0, a1, a2, a3, a4, a5, a6);
            }
        },
        8 => struct {
            fn w(a0: Param(func, 0), a1: Param(func, 1), a2: Param(func, 2), a3: Param(func, 3), a4: Param(func, 4), a5: Param(func, 5), a6: Param(func, 6), a7: Param(func, 7)) callconv(.c) Ret(func) {
                return func(a0, a1, a2, a3, a4, a5, a6, a7);
            }
        },
        9 => struct {
            fn w(a0: Param(func, 0), a1: Param(func, 1), a2: Param(func, 2), a3: Param(func, 3), a4: Param(func, 4), a5: Param(func, 5), a6: Param(func, 6), a7: Param(func, 7), a8: Param(func, 8)) callconv(.c) Ret(func) {
                return func(a0, a1, a2, a3, a4, a5, a6, a7, a8);
            }
        },
        else => @compileError("unsupported arity in compat_exports"),
    };
    if (section) |sec| {
        @export(&W.w, .{ .name = name, .section = sec });
    } else {
        @export(&W.w, .{ .name = name });
    }
}

comptime {
    // Keep shared singleton storage & externally-referenced globals emitted in libra8_hal.a.
    @export(&@import("gpio.zig").g_ra8_gpio_pin_interface, .{ .name = "g_ra8_gpio_pin_interface", .linkage = .weak });
    @export(&@import("lvd.zig").ra8_lvd_map, .{ .name = "ra8_lvd_map", .linkage = .weak });
    _ = @import("acmphs.zig").handler_slot;
    _ = @import("acmphs.zig").handler_ctx_slot;
    _ = @import("agt.zig").held_slot;
    _ = @import("agt.zig").event_fn_slot;
    _ = @import("agt.zig").event_ctx_slot;
    _ = @import("bkup.zig").ra8_bkup_initialized_slot;
    _ = @import("bkup.zig").bkup_fn_slot;
    _ = @import("bkup.zig").bkup_ctx_slot;
    _ = @import("ble.zig").state_slot;
    _ = @import("ble.zig").bound_slot;
    _ = @import("ble.zig").loopback_slot;
    _ = @import("ble.zig").evt_fn_slot;
    _ = @import("ble.zig").evt_ctx_slot;
    _ = @import("ble.zig").acl_fn_slot;
    _ = @import("ble.zig").acl_ctx_slot;
    _ = @import("bscan.zig").state_slot;
    _ = @import("cac.zig").handler_slot;
    _ = @import("cac.zig").handler_ctx_slot;
    _ = @import("canfd_init.zig").clock_inited_slot;
    _ = @import("ceu.zig").state_slot;
    _ = @import("cgc_eswclk.zig").hz_slot;
    _ = @import("cgc_usb.zig").usb60ckcr_probe_slot;
    _ = @import("cgc_usb.zig").pll2_status_probe_slot;
    _ = @import("cnecc.zig").st_slot;
    _ = @import("direct/adc.zig").state_slot;
    _ = @import("direct/canfd_events.zig").handler_slot;
    _ = @import("direct/cgc.zig").state_slot;
    _ = @import("direct/dac_b.zig").handler_slot;
    _ = @import("direct/dac_b.zig").handler_ctx_slot;
    _ = @import("direct/dmac.zig").slots_slot;
    _ = @import("direct/ether_phy.zig").state_slot;
    _ = @import("direct/glcdc.zig").state_slot;
    _ = @import("direct/gpt.zig").state_slot;
    _ = @import("direct/gpt.zig").phase_slot;
    _ = @import("direct/gpt.zig").clock_on_slot;
    _ = @import("direct/i3c_life.zig").handler_fn_slot;
    _ = @import("direct/i3c_life.zig").handler_ctx_slot;
    _ = @import("direct/ipc_sem_ring.zig").nmi_slot_slot;
    _ = @import("direct/iwdt.zig").iwdt_handler_slot;
    _ = @import("direct/mipi_csi_irq.zig").state_slot;
    _ = @import("direct/mipi_phy_ops.zig").dual_mode_slot;
    _ = @import("direct/pdg.zig").event_fn_slot;
    _ = @import("direct/pdg.zig").event_ctx_slot;
    _ = @import("direct/poeg.zig").slots_slot;
    _ = @import("direct/reset.zig").initialized_slot;
    _ = @import("direct/reset.zig").cached_cause_slot;
    _ = @import("direct/reset.zig").cached_raw_slot;
    _ = @import("direct/spi_b_dma.zig").rx_ctx_slot;
    _ = @import("direct/usb_hcdc.zig").state_slot;
    _ = @import("direct/wdt_ofs.zig").reader_slot;
    _ = @import("direct/wdt_subs.zig").table_slot;
    _ = @import("direct/xspi_init.zig").clock_inited_slot;
    _ = @import("dma.zig").state_slot;
    _ = @import("dotf_handler.zig").ra8_dotf_fn_slot;
    _ = @import("dotf_handler.zig").ra8_dotf_ctx_slot;
    _ = @import("dotf_state.zig").ra8_dotf_state_slot;
    _ = @import("drw.zig").state_slot;
    _ = @import("dtc.zig").state_slot;
    _ = @import("dual_core.zig").fake_slot;
    _ = @import("epaper.zig").panel_slot;
    _ = @import("eth_coma.zig").handler_fn_slot;
    _ = @import("eth_coma.zig").handler_ctx_slot;
    _ = @import("eth_core.zig").eth_fn_slot;
    _ = @import("eth_core.zig").eth_ctx_slot;
    _ = @import("eth_core.zig").linkfix_storage_slot;
    _ = @import("eth_core.zig").rx_chain_storage_slot;
    _ = @import("eth_core.zig").tx_chain_storage_slot;
    _ = @import("eth_core.zig").rx_pool_storage_slot;
    _ = @import("eth_core.zig").tx_pool_storage_slot;
    _ = @import("eth_core.zig").gwca_state_slot;
    _ = @import("eth_core.zig").ra8_eth_state_slot;
    _ = @import("eth_core.zig").ra8_eth_mac_speed_resynced_slot;
    _ = @import("eth_core.zig").ra8_eth_open_step_slot;
    _ = @import("eth_gptp.zig").state_slot;
    _ = @import("eth_gwca_bringup.zig").g_ra8_eth_gwca_open_step_slot;
    _ = @import("eth_gwca_bringup.zig").g_ra8_eth_gwca_pre_step_slot;
    _ = @import("eth_gwca_bringup.zig").g_ra8_eth_gwca_bring_up_step_slot;
    _ = @import("eth_gwca_events.zig").ra8_gwca_fn_slot;
    _ = @import("eth_gwca_events.zig").ra8_gwca_ctx_slot;
    _ = @import("eth_link.zig").ra8_eth_phy_bmsr_after_wait_slot;
    _ = @import("eth_link.zig").ra8_eth_anlpar_slot;
    _ = @import("eth_link.zig").ra8_eth_gbsr_slot;
    _ = @import("eth_link.zig").ra8_eth_resync_speed_lsc_slot;
    _ = @import("eth_link.zig").ra8_eth_resync_duplex_slot;
    _ = @import("eth_mfwd.zig").handler_fn_slot;
    _ = @import("eth_mfwd.zig").handler_ctx_slot;
    _ = @import("etha_life.zig").ra8_etha_slots_slot;
    _ = @import("etha_life.zig").ra8_etha_diag_last_eams_slot;
    _ = @import("flash.zig").ra8_flash_rt_slot;
    _ = @import("flash.zig").maci_cmd8_log_slot;
    _ = @import("flash.zig").maci_cmd8_len_slot;
    _ = @import("flash.zig").maci_cmd16_log_slot;
    _ = @import("flash.zig").maci_cmd16_len_slot;
    _ = @import("i2c_xfer.zig").ra8_i2c_state_slot;
    _ = @import("i3c_i2c.zig").ra8_iic_b_state_slot;
    _ = @import("i3c_life.zig").ra8_i3c_chan_slot;
    _ = @import("isr.zig").pool_slot;
    _ = @import("layer3_switch.zig").l3sw_state_slot;
    _ = @import("lvd_events.zig").state_slot;
    _ = @import("mipi_dsi_lanes.zig").ra8_mipi_dsi_continuous_clock_slot;
    _ = @import("mipi_dsi_lanes.zig").ra8_mipi_dsi_clock_lanes_in_ulps_slot;
    _ = @import("mipi_dsi_lanes.zig").ra8_mipi_dsi_data_lanes_in_ulps_slot;
    _ = @import("mipi_dsi_lifecycle.zig").ra8_mipi_dsi_event_fn_slot;
    _ = @import("mipi_dsi_lifecycle.zig").ra8_mipi_dsi_event_ctx_slot;
    _ = @import("mipi_dsi_lifecycle.zig").ra8_mipi_dsi_pending_rx_buffer_slot;
    _ = @import("mipi_dsi_lifecycle.zig").ra8_mipi_dsi_pending_rx_len_slot;
    _ = @import("mipi_dsi_lifecycle.zig").ra8_mipi_dsi_mod_initialized_slot;
    _ = @import("mstp.zig").mod_gate_slot;
    _ = @import("npu.zig").state_slot;
    _ = @import("pdm.zig").streams_slot;
    _ = @import("rmac.zig").slots_slot;
    _ = @import("rmac_phy_drv.zig").state_slot;
    _ = @import("rsip.zig").state_slot;
    _ = @import("rsip_protected.zig").aes_handle_slot;
    _ = @import("rsip_protected.zig").aes_iv_slot;
    _ = @import("rsip_protected.zig").aes_iv_set_slot;
    _ = @import("rsip_protected.zig").aes_mode_slot;
    _ = @import("rsip_protected.zig").aes_active_slot;
    _ = @import("rtc_events.zig").handler_slot;
    _ = @import("sci.zig").ra8_sci_state_slot;
    _ = @import("sdcard.zig").state_slot;
    _ = @import("smbus.zig").state_slot;
    _ = @import("spi_b_events.zig").ra8_spi_state_slot;
    _ = @import("sram_security.zig").ra8_sram_on_error_slot;
    _ = @import("sram_security.zig").ra8_sram_on_error_ctx_slot;
    _ = @import("sram_security.zig").ra8_sram_on_error_bank_slot;
    _ = @import("sram_security.zig").ra8_sram_on_error_bank_ctx_slot;
    _ = @import("ssie.zig").ra8_ssie_runtime_slot;
    _ = @import("ssie.zig").ssie_slot_slot;
    _ = @import("touch.zig").state_slot;
    _ = @import("tsn.zig").initialized_slot;
    _ = @import("tsn.zig").high_ref_slot;
    _ = @import("tsn.zig").low_ref_slot;
    _ = @import("ulpt.zig").mod_fn_slot;
    _ = @import("ulpt.zig").mod_ctx_slot;
    _ = @import("usb_cdc.zig").state_slot;
    _ = @import("usb_composite.zig").mux_slot;
    _ = @import("usb_device.zig").ra8_syscfg_after_phy_bringup_slot;
    _ = @import("usb_device.zig").ra8_lpsts_after_phy_bringup_slot;
    _ = @import("usb_device.zig").ra8_syscfg_after_attach_slot;
    _ = @import("usb_device.zig").ra8_lpsts_after_attach_slot;
    _ = @import("usb_device.zig").ra8_syssts0_after_attach_slot;
    _ = @import("usb_device.zig").ra8_syscfg_before_dprpu_slot;
    _ = @import("usb_device.zig").probes_slot;
    _ = @import("usb_haud.zig").state_slot;
    _ = @import("usb_hcdc_ecm.zig").state_slot;
    _ = @import("usb_hhid.zig").state_slot;
    _ = @import("usb_hhub.zig").state_slot;
    _ = @import("usb_hmsc.zig").g_usb_hmsc_state_slot;
    _ = @import("usb_host_ctrl.zig").host_ctrl_stage_slot;
    _ = @import("usb_irq.zig").handlers_slot;
    _ = @import("usb_paud.zig").state_slot;
    _ = @import("usb_phid.zig").state_slot;
    _ = @import("usb_pmsc.zig").g_usb_pmsc_state_slot;
    _ = @import("usb_pprn.zig").state_slot;
    _ = @import("usb_pvnd.zig").state_slot;
    _ = @import("usb_xfer.zig").ra8_dcp_push_count_slot;
    _ = @import("usb_xfer.zig").ra8_dcp_dcpctr_pre_push_slot;
    _ = @import("usb_xfer.zig").ra8_dcp_dcpctr_post_push_slot;
    _ = @import("usb_xfer.zig").ra8_dcp_cfifoctr_pre_slot;
    _ = @import("usb_xfer.zig").ra8_dcp_cfifoctr_post_slot;
    _ = @import("usb_xfer.zig").ra8_dcp_last_len_slot;
    _ = @import("usb_xfer.zig").g_dcp_last_err_slot;
    _ = @import("usb_xfer.zig").probes_slot;
    _ = @import("vin.zig").state_slot;
    _ = @import("vreg.zig").state_slot;
    _ = @import("vreg.zig").handler_slot;
    _ = @import("vreg.zig").handler_ctx_slot;
    _ = @import("xspi_events.zig").s_xspi_state_slot;

    // acmphs.zig
    exportCompat(@import("acmphs.zig").ra8_acmphs_attach_handler, "ra8_acmphs_attach_handler", null);
    exportCompat(@import("acmphs.zig").ra8_acmphs_channel_deinit, "ra8_acmphs_channel_deinit", null);
    exportCompat(@import("acmphs.zig").ra8_acmphs_channel_enable, "ra8_acmphs_channel_enable", null);
    exportCompat(@import("acmphs.zig").ra8_acmphs_channel_init, "ra8_acmphs_channel_init", null);
    exportCompat(@import("acmphs.zig").ra8_acmphs_clear_status, "ra8_acmphs_clear_status", null);
    exportCompat(@import("acmphs.zig").ra8_acmphs_dispatch, "ra8_acmphs_dispatch", null);
    exportCompat(@import("acmphs.zig").ra8_acmphs_enter_stop, "ra8_acmphs_enter_stop", null);
    exportCompat(@import("acmphs.zig").ra8_acmphs_exit_stop, "ra8_acmphs_exit_stop", null);
    exportCompat(@import("acmphs.zig").ra8_acmphs_get_status, "ra8_acmphs_get_status", null);
    exportCompat(@import("acmphs.zig").ra8_acmphs_init, "ra8_acmphs_init", null);
    exportCompat(@import("acmphs.zig").ra8_acmphs_read_output, "ra8_acmphs_read_output", null);
    exportCompat(@import("acmphs.zig").ra8_acmphs_set_inputs, "ra8_acmphs_set_inputs", null);
    // adc.zig
    exportCompat(@import("adc.zig").ra8_adc_configure_scan_group, "ra8_adc_configure_scan_group", null);
    exportCompat(@import("adc.zig").ra8_adc_init, "ra8_adc_init", null);
    exportCompat(@import("adc.zig").ra8_adc_init_configured, "ra8_adc_init_configured", null);
    exportCompat(@import("adc.zig").ra8_adc_read_channel, "ra8_adc_read_channel", null);
    // adc_selfdiag.zig
    exportCompat(@import("adc_selfdiag.zig").ra8_adc_read_internal_channel, "ra8_adc_read_internal_channel", null);
    exportCompat(@import("adc_selfdiag.zig").ra8_adc_self_diagnose, "ra8_adc_self_diagnose", null);
    // audio_source_pdm.zig
    exportCompat(@import("audio_source_pdm.zig").fw_audio_source_pdm_init, "fw_audio_source_pdm_init", null);
    // ble.zig
    exportCompat(@import("ble.zig").ra8_ble_attach_acl_handler, "ra8_ble_attach_acl_handler", null);
    exportCompat(@import("ble.zig").ra8_ble_attach_event_handler, "ra8_ble_attach_event_handler", null);
    exportCompat(@import("ble.zig").ra8_ble_bind_transport, "ra8_ble_bind_transport", null);
    exportCompat(@import("ble.zig").ra8_ble_close, "ra8_ble_close", null);
    exportCompat(@import("ble.zig").ra8_ble_dispatch, "ra8_ble_dispatch", null);
    exportCompat(@import("ble.zig").ra8_ble_hci_send_acl_data, "ra8_ble_hci_send_acl_data", null);
    exportCompat(@import("ble.zig").ra8_ble_hci_send_command, "ra8_ble_hci_send_command", null);
    exportCompat(@import("ble.zig").ra8_ble_open, "ra8_ble_open", null);
    exportCompat(@import("ble.zig").ra8_ble_rx_push, "ra8_ble_rx_push", null);
    exportCompat(@import("ble.zig").ra8_ble_scan_start, "ra8_ble_scan_start", null);
    exportCompat(@import("ble.zig").ra8_ble_set_advertising_data, "ra8_ble_set_advertising_data", null);
    exportCompat(@import("ble.zig").ra8_ble_set_advertising_enable, "ra8_ble_set_advertising_enable", null);
    exportCompat(@import("ble.zig").ra8_ble_set_random_address, "ra8_ble_set_random_address", null);
    exportCompat(@import("ble.zig").ra8_ble_unbind_transport, "ra8_ble_unbind_transport", null);
    // cache.zig
    exportCompat(@import("cache.zig").ra8_cache_dcache_clean_by_addr, "ra8_cache_dcache_clean_by_addr", null);
    exportCompat(@import("cache.zig").ra8_cache_dcache_enable, "ra8_cache_dcache_enable", null);
    exportCompat(@import("cache.zig").ra8_cache_dcache_invalidate_all, "ra8_cache_dcache_invalidate_all", null);
    exportCompat(@import("cache.zig").ra8_cache_icache_enable, "ra8_cache_icache_enable", null);
    // camera_source_ceu.zig
    exportCompat(@import("camera_source_ceu.zig").fw_camera_source_ceu_get_last_events, "fw_camera_source_ceu_get_last_events", null);
    exportCompat(@import("camera_source_ceu.zig").fw_camera_source_ceu_init, "fw_camera_source_ceu_init", null);
    exportCompat(@import("camera_source_ceu.zig").waitForFrameCeu, "priv_cam_ceu_wait_for_frame", null);
    // canfd_ctrl.zig
    exportCompat(@import("canfd_ctrl.zig").ra8_canfd_set_test_mode, "ra8_canfd_set_test_mode", null);
    // canfd_filter.zig
    exportCompat(@import("canfd_filter.zig").ra8_canfd_filter_set, "ra8_canfd_filter_set", null);
    // canfd_frame.zig
    exportCompat(@import("canfd_frame.zig").ra8_canfd_receive, "ra8_canfd_receive", null);
    exportCompat(@import("canfd_frame.zig").ra8_canfd_transmit, "ra8_canfd_transmit", null);
    // canfd_init.zig
    exportCompat(@import("canfd_init.zig").ra8_canfd_deinit, "ra8_canfd_deinit", null);
    exportCompat(@import("canfd_init.zig").ra8_canfd_init, "ra8_canfd_init", null);
    // canfd_timing.zig
    exportCompat(@import("canfd_timing.zig").ra8_canfd_set_bitrate, "ra8_canfd_set_bitrate", null);
    // ceu.zig
    exportCompat(@import("ceu.zig").ra8_ceu_attach_handler, "ra8_ceu_attach_handler", null);
    exportCompat(@import("ceu.zig").ra8_ceu_bundle_size_set, "ra8_ceu_bundle_size_set", null);
    exportCompat(@import("ceu.zig").ra8_ceu_byte_swap_set, "ra8_ceu_byte_swap_set", null);
    exportCompat(@import("ceu.zig").ra8_ceu_capture_arm, "ra8_ceu_capture_arm", null);
    exportCompat(@import("ceu.zig").ra8_ceu_capture_disarm, "ra8_ceu_capture_disarm", null);
    exportCompat(@import("ceu.zig").ra8_ceu_capture_mode_set, "ra8_ceu_capture_mode_set", null);
    exportCompat(@import("ceu.zig").ra8_ceu_capture_start, "ra8_ceu_capture_start", null);
    exportCompat(@import("ceu.zig").ra8_ceu_capture_start_ex, "ra8_ceu_capture_start_ex", null);
    exportCompat(@import("ceu.zig").ra8_ceu_clear_status, "ra8_ceu_clear_status", null);
    exportCompat(@import("ceu.zig").ra8_ceu_data_size_get, "ra8_ceu_data_size_get", null);
    exportCompat(@import("ceu.zig").ra8_ceu_deinit, "ra8_ceu_deinit", null);
    exportCompat(@import("ceu.zig").ra8_ceu_dispatch, "ra8_ceu_dispatch", null);
    exportCompat(@import("ceu.zig").ra8_ceu_dma_pump, "ra8_ceu_dma_pump", null);
    exportCompat(@import("ceu.zig").ra8_ceu_enter_stop, "ra8_ceu_enter_stop", null);
    exportCompat(@import("ceu.zig").ra8_ceu_firewall_set, "ra8_ceu_firewall_set", null);
    exportCompat(@import("ceu.zig").ra8_ceu_frame_drop_set, "ra8_ceu_frame_drop_set", null);
    exportCompat(@import("ceu.zig").ra8_ceu_get_status, "ra8_ceu_get_status", null);
    exportCompat(@import("ceu.zig").ra8_ceu_init, "ra8_ceu_init", null);
    exportCompat(@import("ceu.zig").ra8_ceu_interrupts_set, "ra8_ceu_interrupts_set", null);
    exportCompat(@import("ceu.zig").ra8_ceu_low_pass_set, "ra8_ceu_low_pass_set", null);
    exportCompat(@import("ceu.zig").ra8_ceu_plane_b_program, "ra8_ceu_plane_b_program", null);
    exportCompat(@import("ceu.zig").ra8_ceu_plane_swap_force, "ra8_ceu_plane_swap_force", null);
    exportCompat(@import("ceu.zig").ra8_ceu_reset, "ra8_ceu_reset", null);
    exportCompat(@import("ceu.zig").ra8_ceu_set_dma_buffer, "ra8_ceu_set_dma_buffer", null);
    exportCompat(@import("ceu.zig").ra8_ceu_status_snapshot, "ra8_ceu_status_snapshot", null);
    // cgc.zig
    exportCompat(@import("cgc.zig").ra8_cgc_get_clock_hz, "ra8_cgc_get_clock_hz", null);
    exportCompat(@import("cgc.zig").ra8_cgc_init, "ra8_cgc_init", null);
    exportCompat(@import("cgc.zig").ra8_cgc_npuclk_init, "ra8_cgc_npuclk_init", null);
    // cgc_eswclk.zig
    exportCompat(@import("cgc_eswclk.zig").ra8_cgc_eswclk_init, "ra8_cgc_eswclk_init", null);
    // cgc_usb.zig
    exportCompat(@import("cgc_usb.zig").ra8_cgc_usbhs_pll_enable, "ra8_cgc_usbhs_pll_enable", null);
    // crc.zig
    exportCompat(@import("crc.zig").ra8_crc_compute, "ra8_crc_compute", null);
    exportCompat(@import("crc.zig").ra8_crc_deinit, "ra8_crc_deinit", null);
    exportCompat(@import("crc.zig").ra8_crc_enter_stop, "ra8_crc_enter_stop", null);
    exportCompat(@import("crc.zig").ra8_crc_exit_stop, "ra8_crc_exit_stop", null);
    exportCompat(@import("crc.zig").ra8_crc_get_status, "ra8_crc_get_status", null);
    exportCompat(@import("crc.zig").ra8_crc_init, "ra8_crc_init", null);
    exportCompat(@import("crc.zig").ra8_crc_reset, "ra8_crc_reset", null);
    exportCompat(@import("crc.zig").ra8_crc_set_poly, "ra8_crc_set_poly", null);
    // dac_b.zig
    exportCompat(@import("dac_b.zig").ra8_dac_b_init_configured, "ra8_dac_b_init_configured", null);
    exportCompat(@import("dac_b.zig").ra8_dac_b_set_output_enable, "ra8_dac_b_set_output_enable", null);
    exportCompat(@import("dac_b.zig").ra8_dac_b_write, "ra8_dac_b_write", null);
    // dma.zig
    exportCompat(@import("dma.zig").ra8_dma_channel_is_busy, "ra8_dma_channel_is_busy", null);
    exportCompat(@import("dma.zig").ra8_dma_deinit, "ra8_dma_deinit", null);
    exportCompat(@import("dma.zig").ra8_dma_dispatch_complete, "ra8_dma_dispatch_complete", null);
    if (builtin.os.tag != .freestanding) exportCompat(@import("dma.zig").fakePeek, "ra8_dma_fake_peek_request", null);
    exportCompat(@import("dma.zig").ra8_dma_init, "ra8_dma_init", null);
    exportCompat(@import("dma.zig").ra8_dma_release, "ra8_dma_release", null);
    exportCompat(@import("dma.zig").ra8_dma_request, "ra8_dma_request", null);
    // dmac.zig
    exportCompat(@import("dmac.zig").ra8_dmac_software_trigger, "ra8_dmac_software_trigger", null);
    exportCompat(@import("dmac.zig").ra8_dmac_start, "ra8_dmac_start", null);
    exportCompat(@import("dmac.zig").ra8_dmac_start_block, "ra8_dmac_start_block", null);
    exportCompat(@import("dmac.zig").ra8_dmac_stop, "ra8_dmac_stop", null);
    exportCompat(@import("dmac.zig").ra8_dmac_wait_idle, "ra8_dmac_wait_idle", null);
    // drw.zig
    exportCompat(@import("drw.zig").ra8_drw_attach_handler, "ra8_drw_attach_handler", null);
    exportCompat(@import("drw.zig").ra8_drw_blit_textured_rect, "ra8_drw_blit_textured_rect", null);
    exportCompat(@import("drw.zig").ra8_drw_blit_textured_subrect, "ra8_drw_blit_textured_subrect", null);
    exportCompat(@import("drw.zig").ra8_drw_cache_flush, "ra8_drw_cache_flush", null);
    exportCompat(@import("drw.zig").ra8_drw_clear_status, "ra8_drw_clear_status", null);
    exportCompat(@import("drw.zig").ra8_drw_clear_texture, "ra8_drw_clear_texture", null);
    exportCompat(@import("drw.zig").ra8_drw_deinit, "ra8_drw_deinit", null);
    exportCompat(@import("drw.zig").ra8_drw_dispatch, "ra8_drw_dispatch", null);
    exportCompat(@import("drw.zig").ra8_drw_draw_line, "ra8_drw_draw_line", null);
    exportCompat(@import("drw.zig").ra8_drw_draw_triangle, "ra8_drw_draw_triangle", null);
    exportCompat(@import("drw.zig").ra8_drw_enter_stop, "ra8_drw_enter_stop", null);
    exportCompat(@import("drw.zig").ra8_drw_exit_stop, "ra8_drw_exit_stop", null);
    exportCompat(@import("drw.zig").ra8_drw_fill_rect, "ra8_drw_fill_rect", null);
    exportCompat(@import("drw.zig").ra8_drw_get_hwrevision, "ra8_drw_get_hwrevision", null);
    exportCompat(@import("drw.zig").ra8_drw_get_status, "ra8_drw_get_status", null);
    exportCompat(@import("drw.zig").ra8_drw_init, "ra8_drw_init", null);
    exportCompat(@import("drw.zig").ra8_drw_load_clut, "ra8_drw_load_clut", null);
    exportCompat(@import("drw.zig").ra8_drw_perf_arm, "ra8_drw_perf_arm", null);
    exportCompat(@import("drw.zig").ra8_drw_perf_read, "ra8_drw_perf_read", null);
    exportCompat(@import("drw.zig").ra8_drw_perf_reset, "ra8_drw_perf_reset", null);
    exportCompat(@import("drw.zig").ra8_drw_reset, "ra8_drw_reset", null);
    exportCompat(@import("drw.zig").ra8_drw_run_dlist, "ra8_drw_run_dlist", null);
    exportCompat(@import("drw.zig").ra8_drw_set_blend, "ra8_drw_set_blend", null);
    exportCompat(@import("drw.zig").ra8_drw_set_color_key, "ra8_drw_set_color_key", null);
    exportCompat(@import("drw.zig").ra8_drw_set_gradient, "ra8_drw_set_gradient", null);
    exportCompat(@import("drw.zig").ra8_drw_set_irq_enables, "ra8_drw_set_irq_enables", null);
    exportCompat(@import("drw.zig").ra8_drw_set_pattern, "ra8_drw_set_pattern", null);
    exportCompat(@import("drw.zig").ra8_drw_set_pattern_enable, "ra8_drw_set_pattern_enable", null);
    exportCompat(@import("drw.zig").ra8_drw_set_texture, "ra8_drw_set_texture", null);
    exportCompat(@import("drw.zig").ra8_drw_wait_idle, "ra8_drw_wait_idle", null);
    // dual_core.zig
    exportCompat(@import("dual_core.zig").ra8_cpu1_halt, "ra8_cpu1_halt", null);
    exportCompat(@import("dual_core.zig").ra8_cpu1_is_running, "ra8_cpu1_is_running", null);
    exportCompat(@import("dual_core.zig").ra8_cpu1_release, "ra8_cpu1_release", null);
    if (builtin.os.tag != .freestanding) exportCompat(@import("dual_core.zig").actcsrTestKey, "ra8_dual_core_test_actcsr_key", null);
    // eth.zig
    exportCompat(@import("eth.zig").ra8_eth_rgmii_select, "ra8_eth_rgmii_select", null);
    // eth_core.zig
    exportCompat(@import("eth_core.zig").ra8_eth_attach_handler, "ra8_eth_attach_handler", null);
    exportCompat(@import("eth_core.zig").ra8_eth_clear_status, "ra8_eth_clear_status", null);
    exportCompat(@import("eth_core.zig").ra8_eth_close, "ra8_eth_close", null);
    exportCompat(@import("eth_core.zig").ra8_eth_deinit, "ra8_eth_deinit", null);
    exportCompat(@import("eth_core.zig").ra8_eth_dispatch, "ra8_eth_dispatch", null);
    exportCompat(@import("eth_core.zig").ra8_eth_enter_stop, "ra8_eth_enter_stop", null);
    exportCompat(@import("eth_core.zig").ra8_eth_get_stats, "ra8_eth_get_stats", null);
    exportCompat(@import("eth_core.zig").ra8_eth_get_status, "ra8_eth_get_status", null);
    exportCompat(@import("eth_core.zig").ra8_eth_init, "ra8_eth_init", null);
    exportCompat(@import("eth_core.zig").ra8_eth_open, "ra8_eth_open", null);
    exportCompat(@import("eth_core.zig").ra8_eth_read, "ra8_eth_read", null);
    if (builtin.os.tag != .freestanding) exportCompat(@import("eth_core.zig").testInjectRx, "ra8_eth_test_inject_rx", null);
    exportCompat(@import("eth_core.zig").ra8_eth_write, "ra8_eth_write", null);
    // eth_link.zig
    exportCompat(@import("eth_link.zig").ra8_eth_link_status, "ra8_eth_link_status", null);
    // ether_phy.zig
    exportCompat(@import("ether_phy.zig").ra8_ether_phy_link_status_get, "ra8_ether_phy_link_status_get", null);
    // ethosu.zig
    exportCompat(@import("ethosu.zig").ethosu_invoke_v3, "ethosu_invoke_v3", null);
    exportCompat(@import("ethosu.zig").ethosu_release_driver, "ethosu_release_driver", null);
    exportCompat(@import("ethosu.zig").ethosu_reserve_driver, "ethosu_reserve_driver", null);
    // exit_stop.zig
    exportCompat(@import("exit_stop.zig").ra8_adc_exit_stop, "ra8_adc_exit_stop", null);
    exportCompat(@import("exit_stop.zig").ra8_ceu_exit_stop, "ra8_ceu_exit_stop", null);
    exportCompat(@import("exit_stop.zig").ra8_eth_exit_stop, "ra8_eth_exit_stop", null);
    // flash.zig
    exportCompat(@import("flash.zig").ra8_flash_arc_increment, "ra8_flash_arc_increment", null);
    exportCompat(@import("flash.zig").ra8_flash_arc_read, "ra8_flash_arc_read", null);
    exportCompat(@import("flash.zig").ra8_flash_block_protect_set, "ra8_flash_block_protect_set", null);
    exportCompat(@import("flash.zig").ra8_flash_clear_status, "ra8_flash_clear_status", null);
    exportCompat(@import("flash.zig").ra8_flash_config_set_write, "ra8_flash_config_set_write", null);
    exportCompat(@import("flash.zig").ra8_flash_deinit, "ra8_flash_deinit", null);
    exportCompat(@import("flash.zig").ra8_flash_enter_pe_mode, "ra8_flash_enter_pe_mode", null);
    exportCompat(@import("flash.zig").ra8_flash_erase_block, "ra8_flash_erase_block", sram_text);
    exportCompat(@import("flash.zig").ra8_flash_exit_pe_mode, "ra8_flash_exit_pe_mode", null);
    exportCompat(@import("flash.zig").ra8_flash_extra_mram_erase, "ra8_flash_extra_mram_erase", null);
    exportCompat(@import("flash.zig").ra8_flash_extra_mram_write, "ra8_flash_extra_mram_write", null);
    exportCompat(@import("flash.zig").ra8_flash_force_stop, "ra8_flash_force_stop", null);
    exportCompat(@import("flash.zig").ra8_flash_get_extended_status, "ra8_flash_get_extended_status", null);
    exportCompat(@import("flash.zig").ra8_flash_get_startup_area, "ra8_flash_get_startup_area", null);
    exportCompat(@import("flash.zig").ra8_flash_get_status, "ra8_flash_get_status", null);
    exportCompat(@import("flash.zig").ra8_flash_init, "ra8_flash_init", null);
    exportCompat(@import("flash.zig").ra8_flash_lock_set, "ra8_flash_lock_set", null);
    exportCompat(@import("flash.zig").ra8_flash_reset, "ra8_flash_reset", null);
    exportCompat(@import("flash.zig").ra8_flash_resume, "ra8_flash_resume", null);
    exportCompat(@import("flash.zig").ra8_flash_set_rww_disable, "ra8_flash_set_rww_disable", null);
    exportCompat(@import("flash.zig").ra8_flash_set_startup_area, "ra8_flash_set_startup_area", null);
    exportCompat(@import("flash.zig").ra8_flash_suspend, "ra8_flash_suspend", null);
    exportCompat(@import("flash.zig").ra8_flash_write_block, "ra8_flash_write_block", sram_text);
    // flash_ctl.zig
    exportCompat(@import("flash_ctl.zig").ra8_flash_get_ecc_error_addr, "ra8_flash_get_ecc_error_addr", null);
    exportCompat(@import("flash_ctl.zig").ra8_flash_get_program_error_addr, "ra8_flash_get_program_error_addr", null);
    exportCompat(@import("flash_ctl.zig").ra8_flash_get_update_status, "ra8_flash_get_update_status", null);
    exportCompat(@import("flash_ctl.zig").ra8_flash_msuinitr_kick, "ra8_flash_msuinitr_kick", null);
    exportCompat(@import("flash_ctl.zig").ra8_flash_set_ecc_decoder_enable, "ra8_flash_set_ecc_decoder_enable", null);
    exportCompat(@import("flash_ctl.zig").ra8_flash_set_ecc_encoder_enable, "ra8_flash_set_ecc_encoder_enable", null);
    exportCompat(@import("flash_ctl.zig").ra8_flash_set_security_attribution, "ra8_flash_set_security_attribution", null);
    exportCompat(@import("flash_ctl.zig").ra8_flash_set_update_transfer, "ra8_flash_set_update_transfer", null);
    exportCompat(@import("flash_ctl.zig").ra8_flash_update_clock_freq, "ra8_flash_update_clock_freq", null);
    exportCompat(@import("flash_ctl.zig").ra8_flash_zeroize_huk, "ra8_flash_zeroize_huk", null);
    // flash_irq.zig
    exportCompat(@import("flash_irq.zig").ra8_flash_blank_check, "ra8_flash_blank_check", null);
    exportCompat(@import("flash_irq.zig").ra8_flash_callback_set, "ra8_flash_callback_set", null);
    exportCompat(@import("flash_irq.zig").ra8_flash_dispatch_isr, "ra8_flash_dispatch_isr", null);
    exportCompat(@import("flash_irq.zig").ra8_flash_erase, "ra8_flash_erase", null);
    exportCompat(@import("flash_irq.zig").ra8_flash_set_irq_enable, "ra8_flash_set_irq_enable", null);
    exportCompat(@import("flash_irq.zig").ra8_flash_set_window, "ra8_flash_set_window", null);
    exportCompat(@import("flash_irq.zig").ra8_flash_status, "ra8_flash_status", null);
    exportCompat(@import("flash_irq.zig").ra8_flash_write, "ra8_flash_write", null);
    // forwarders.zig
    exportCompat(@import("forwarders.zig").ra8_ceu_capture_stop, "ra8_ceu_capture_stop", null);
    exportCompat(@import("forwarders.zig").ra8_flash_close, "ra8_flash_close", null);
    exportCompat(@import("forwarders.zig").ra8_flash_open, "ra8_flash_open", null);
    exportCompat(@import("forwarders.zig").ra8_gpio_release, "ra8_gpio_release", null);
    exportCompat(@import("forwarders.zig").ra8_ssie_set_fifo_threshold, "ra8_ssie_set_fifo_threshold", null);
    // fuelgauge.zig
    exportCompat(@import("fuelgauge.zig").ra8_fuelgauge_open, "ra8_fuelgauge_open", null);
    exportCompat(@import("fuelgauge.zig").ra8_fuelgauge_read, "ra8_fuelgauge_read", null);
    // glcdc.zig
    exportCompat(@import("glcdc.zig").ra8_glcdc_get_status, "ra8_glcdc_get_status", null);
    exportCompat(@import("glcdc.zig").ra8_glcdc_init, "ra8_glcdc_init", null);
    exportCompat(@import("glcdc.zig").ra8_glcdc_start, "ra8_glcdc_start", null);
    // glcdc_layer.zig
    exportCompat(@import("glcdc_layer.zig").ra8_glcdc_layer1_show, "ra8_glcdc_layer1_show", null);
    exportCompat(@import("glcdc_layer.zig").ra8_glcdc_set_background_color, "ra8_glcdc_set_background_color", null);
    exportCompat(@import("glcdc_layer.zig").ra8_glcdc_set_blend, "ra8_glcdc_set_blend", null);
    exportCompat(@import("glcdc_layer.zig").ra8_glcdc_set_layer2, "ra8_glcdc_set_layer2", null);
    // gpio.zig
    exportCompat(@import("gpio.zig").ra8_gpio_attach_irq, "ra8_gpio_attach_irq", null);
    exportCompat(@import("gpio.zig").ra8_gpio_detach_irq, "ra8_gpio_detach_irq", null);
    exportCompat(@import("gpio.zig").ra8_gpio_output_init, "ra8_gpio_output_init", null);
    exportCompat(@import("gpio.zig").ra8_pfs_route_peripheral, "ra8_pfs_route_peripheral", null);
    exportCompat(@import("gpio.zig").ra8_pin_interface_default, "ra8_pin_interface_default", null);
    // gpt.zig
    exportCompat(@import("gpt.zig").ra8_gpt_capture_configure, "ra8_gpt_capture_configure", null);
    exportCompat(@import("gpt.zig").ra8_gpt_capture_read, "ra8_gpt_capture_read", null);
    exportCompat(@import("gpt.zig").ra8_gpt_event_count_configure, "ra8_gpt_event_count_configure", null);
    exportCompat(@import("gpt.zig").ra8_gpt_init, "ra8_gpt_init", null);
    exportCompat(@import("gpt.zig").ra8_gpt_read, "ra8_gpt_read", null);
    exportCompat(@import("gpt.zig").ra8_gpt_set_duty, "ra8_gpt_set_duty", null);
    exportCompat(@import("gpt.zig").ra8_gpt_start_free_run, "ra8_gpt_start_free_run", null);
    exportCompat(@import("gpt.zig").ra8_gpt_stop, "ra8_gpt_stop", null);
    exportCompat(@import("gpt.zig").ra8_gpt_three_phase_open, "ra8_gpt_three_phase_open", null);
    exportCompat(@import("gpt.zig").ra8_gpt_three_phase_set_duty, "ra8_gpt_three_phase_set_duty", null);
    exportCompat(@import("gpt.zig").ra8_gpt_write_dma, "ra8_gpt_write_dma", null);
    // i2c_config.zig
    exportCompat(@import("i2c_config.zig").ra8_i2c_deinit, "ra8_i2c_deinit", null);
    exportCompat(@import("i2c_config.zig").ra8_i2c_init, "ra8_i2c_init", null);
    // i2c_target.zig
    exportCompat(@import("i2c_target.zig").peripheralPollDone, "priv_ra8_i2c_internal_peripheral_poll_done", null);
    exportCompat(@import("i2c_target.zig").peripheralRxContinue, "priv_ra8_i2c_internal_peripheral_rx_continue", null);
    exportCompat(@import("i2c_target.zig").peripheralTxContinue, "priv_ra8_i2c_internal_peripheral_tx_continue", null);
    exportCompat(@import("i2c_target.zig").peripheralTxDone, "priv_ra8_i2c_internal_peripheral_tx_done", null);
    exportCompat(@import("i2c_target.zig").targetDrainRx, "priv_ra8_i2c_internal_target_drain_rx", null);
    exportCompat(@import("i2c_target.zig").ra8_i2c_peripheral_attach_handler, "ra8_i2c_peripheral_attach_handler", null);
    exportCompat(@import("i2c_target.zig").ra8_i2c_peripheral_deinit, "ra8_i2c_peripheral_deinit", null);
    exportCompat(@import("i2c_target.zig").ra8_i2c_peripheral_dispatch, "ra8_i2c_peripheral_dispatch", null);
    exportCompat(@import("i2c_target.zig").ra8_i2c_peripheral_init, "ra8_i2c_peripheral_init", null);
    exportCompat(@import("i2c_target.zig").ra8_i2c_peripheral_poll, "ra8_i2c_peripheral_poll", null);
    exportCompat(@import("i2c_target.zig").ra8_i2c_peripheral_receive, "ra8_i2c_peripheral_receive", null);
    exportCompat(@import("i2c_target.zig").ra8_i2c_peripheral_transmit, "ra8_i2c_peripheral_transmit", null);
    // i2c_xfer.zig
    exportCompat(@import("i2c_xfer.zig").ra8_i2c_read, "ra8_i2c_read", null);
    exportCompat(@import("i2c_xfer.zig").ra8_i2c_scan, "ra8_i2c_scan", null);
    exportCompat(@import("i2c_xfer.zig").ra8_i2c_transfer, "ra8_i2c_transfer", null);
    exportCompat(@import("i2c_xfer.zig").ra8_i2c_write, "ra8_i2c_write", null);
    // i3c_i2c.zig
    exportCompat(@import("i3c_i2c.zig").ra8_i3c_i2c_deinit, "ra8_i3c_i2c_deinit", null);
    exportCompat(@import("i3c_i2c.zig").ra8_i3c_i2c_init, "ra8_i3c_i2c_init", null);
    exportCompat(@import("i3c_i2c.zig").ra8_i3c_i2c_read, "ra8_i3c_i2c_read", null);
    exportCompat(@import("i3c_i2c.zig").ra8_i3c_i2c_set_clock, "ra8_i3c_i2c_set_clock", null);
    exportCompat(@import("i3c_i2c.zig").ra8_i3c_i2c_transfer, "ra8_i3c_i2c_transfer", null);
    exportCompat(@import("i3c_i2c.zig").ra8_i3c_i2c_write, "ra8_i3c_i2c_write", null);
    // i3c_i2c_mode.zig
    exportCompat(@import("i3c_i2c_mode.zig").ra8_i3c_peripheral_open, "ra8_i3c_peripheral_open", null);
    exportCompat(@import("i3c_i2c_mode.zig").ra8_i3c_peripheral_receive, "ra8_i3c_peripheral_receive", null);
    exportCompat(@import("i3c_i2c_mode.zig").ra8_i3c_peripheral_send, "ra8_i3c_peripheral_send", null);
    exportCompat(@import("i3c_i2c_mode.zig").ra8_i3c_peripheral_status, "ra8_i3c_peripheral_status", null);
    exportCompat(@import("i3c_i2c_mode.zig").ra8_i3c_scan, "ra8_i3c_scan", null);
    // i3c_life.zig
    exportCompat(@import("i3c_life.zig").ra8_i3c_deinit, "ra8_i3c_deinit", null);
    exportCompat(@import("i3c_life.zig").ra8_i3c_init, "ra8_i3c_init", null);
    // i3c_xfer.zig
    exportCompat(@import("i3c_xfer.zig").ra8_i3c_read, "ra8_i3c_read", null);
    exportCompat(@import("i3c_xfer.zig").ra8_i3c_transfer, "ra8_i3c_transfer", null);
    exportCompat(@import("i3c_xfer.zig").ra8_i3c_write, "ra8_i3c_write", null);
    // icu.zig
    exportCompat(@import("icu.zig").ra8_icu_configure_irq_pin, "ra8_icu_configure_irq_pin", null);
    exportCompat(@import("icu.zig").ra8_icu_init, "ra8_icu_init", null);
    exportCompat(@import("icu.zig").ra8_icu_read_irqcr, "ra8_icu_read_irqcr", null);
    // ipc.zig
    exportCompat(@import("ipc.zig").ra8_ipc_attach_event_handler, "ra8_ipc_attach_event_handler", null);
    exportCompat(@import("ipc.zig").ra8_ipc_channel_for_recv, "ra8_ipc_channel_for_recv", null);
    exportCompat(@import("ipc.zig").ra8_ipc_channel_for_send, "ra8_ipc_channel_for_send", null);
    exportCompat(@import("ipc.zig").ra8_ipc_deinit, "ra8_ipc_deinit", null);
    exportCompat(@import("ipc.zig").ra8_ipc_dispatch, "ra8_ipc_dispatch", null);
    exportCompat(@import("ipc.zig").ra8_ipc_init, "ra8_ipc_init", null);
    exportCompat(@import("ipc.zig").ra8_ipc_install_isr, "ra8_ipc_install_isr", null);
    exportCompat(@import("ipc.zig").ra8_ipc_recv_message, "ra8_ipc_recv_message", null);
    exportCompat(@import("ipc.zig").ra8_ipc_send_event, "ra8_ipc_send_event", null);
    exportCompat(@import("ipc.zig").ra8_ipc_send_message, "ra8_ipc_send_message", null);
    exportCompat(@import("ipc.zig").ra8_ipc_send_message_retry, "ra8_ipc_send_message_retry", null);
    exportCompat(@import("ipc.zig").ra8_ipc_uninstall_isr, "ra8_ipc_uninstall_isr", null);
    // isr.zig
    exportCompat(@import("isr.zig").ra8_isr_dispatch, "ra8_isr_dispatch", null);
    exportCompat(@import("isr.zig").ra8_isr_init, "ra8_isr_init", null);
    exportCompat(@import("isr.zig").ra8_isr_lookup_slot, "ra8_isr_lookup_slot", null);
    exportCompat(@import("isr.zig").ra8_isr_register, "ra8_isr_register", null);
    exportCompat(@import("isr.zig").ra8_isr_set_dtc, "ra8_isr_set_dtc", null);
    exportCompat(@import("isr.zig").ra8_isr_set_priority, "ra8_isr_set_priority", null);
    exportCompat(@import("isr.zig").ra8_isr_unregister, "ra8_isr_unregister", null);
    // isr_globals.zig
    exportCompat(@import("isr_globals.zig").ra8_isr_globals_disable, "ra8_isr_globals_disable", null);
    exportCompat(@import("isr_globals.zig").ra8_isr_globals_enable, "ra8_isr_globals_enable", null);
    // iwdt.zig
    exportCompat(@import("iwdt.zig").ra8_iwdt_clear_status, "ra8_iwdt_clear_status", null);
    exportCompat(@import("iwdt.zig").ra8_iwdt_get_counter, "ra8_iwdt_get_counter", null);
    exportCompat(@import("iwdt.zig").ra8_iwdt_get_status, "ra8_iwdt_get_status", null);
    exportCompat(@import("iwdt.zig").ra8_iwdt_init, "ra8_iwdt_init", null);
    exportCompat(@import("iwdt.zig").ra8_iwdt_refresh_deferred, "ra8_iwdt_refresh_deferred", null);
    // layer3_switch.zig
    exportCompat(@import("layer3_switch.zig").ra8_layer3_switch_close, "ra8_layer3_switch_close", null);
    exportCompat(@import("layer3_switch.zig").ra8_layer3_switch_open, "ra8_layer3_switch_open", null);
    exportCompat(@import("layer3_switch.zig").ra8_layer3_switch_route_add, "ra8_layer3_switch_route_add", null);
    exportCompat(@import("layer3_switch.zig").ra8_layer3_switch_route_delete, "ra8_layer3_switch_route_delete", null);
    exportCompat(@import("layer3_switch.zig").ra8_layer3_switch_status_get, "ra8_layer3_switch_status_get", null);
    // lpm.zig
    exportCompat(@import("lpm.zig").ra8_lpm_arm_dpsier, "ra8_lpm_arm_dpsier", null);
    exportCompat(@import("lpm.zig").ra8_lpm_arm_wupen0_bits, "ra8_lpm_arm_wupen0_bits", null);
    exportCompat(@import("lpm.zig").ra8_lpm_arm_wupen1_bits, "ra8_lpm_arm_wupen1_bits", null);
    exportCompat(@import("lpm.zig").ra8_lpm_clear_wupen0_bits, "ra8_lpm_clear_wupen0_bits", null);
    exportCompat(@import("lpm.zig").ra8_lpm_clear_wupen1_bits, "ra8_lpm_clear_wupen1_bits", null);
    exportCompat(@import("lpm.zig").ra8_lpm_enter_sleep, "ra8_lpm_enter_sleep", null);
    exportCompat(@import("lpm.zig").ra8_lpm_get_clock_stop, "ra8_lpm_get_clock_stop", null);
    exportCompat(@import("lpm.zig").ra8_lpm_get_exit_cause, "ra8_lpm_get_exit_cause", null);
    exportCompat(@import("lpm.zig").ra8_lpm_get_status, "ra8_lpm_get_status", null);
    exportCompat(@import("lpm.zig").ra8_lpm_init, "ra8_lpm_init", null);
    exportCompat(@import("lpm.zig").ra8_lpm_prcr_relock, "ra8_lpm_prcr_relock", null);
    exportCompat(@import("lpm.zig").ra8_lpm_prcr_unlock, "ra8_lpm_prcr_unlock", null);
    exportCompat(@import("lpm.zig").ra8_lpm_set_clock_stop, "ra8_lpm_set_clock_stop", null);
    // lpm_ulpt.zig
    exportCompat(@import("lpm_ulpt.zig").ra8_lpm_ulpt_standby_ms, "ra8_lpm_ulpt_standby_ms", null);
    exportCompat(@import("lpm_ulpt.zig").ra8_lpm_ulpt_wake_disarm, "ra8_lpm_ulpt_wake_disarm", null);
    exportCompat(@import("lpm_ulpt.zig").ra8_lpm_ulpt_wake_prepare, "ra8_lpm_ulpt_wake_prepare", null);
    // lvd.zig
    exportCompat(@import("lvd.zig").ra8_lvd_channel_deinit, "ra8_lvd_channel_deinit", null);
    exportCompat(@import("lvd.zig").ra8_lvd_channel_init, "ra8_lvd_channel_init", null);
    exportCompat(@import("lvd.zig").ra8_lvd_set_irq_edge, "ra8_lvd_set_irq_edge", null);
    exportCompat(@import("lvd.zig").ra8_lvd_set_irq_kind, "ra8_lvd_set_irq_kind", null);
    exportCompat(@import("lvd.zig").ra8_lvd_set_threshold, "ra8_lvd_set_threshold", null);
    // lvd_events.zig
    exportCompat(@import("lvd_events.zig").ra8_lvd_attach_channel_handler, "ra8_lvd_attach_channel_handler", null);
    exportCompat(@import("lvd_events.zig").ra8_lvd_attach_handler, "ra8_lvd_attach_handler", null);
    exportCompat(@import("lvd_events.zig").ra8_lvd_cancel_deep_standby_path, "ra8_lvd_cancel_deep_standby_path", null);
    exportCompat(@import("lvd_events.zig").ra8_lvd_configure_for_standby, "ra8_lvd_configure_for_standby", null);
    exportCompat(@import("lvd_events.zig").ra8_lvd_disable_elc_event, "ra8_lvd_disable_elc_event", null);
    exportCompat(@import("lvd_events.zig").ra8_lvd_dispatch, "ra8_lvd_dispatch", null);
    exportCompat(@import("lvd_events.zig").ra8_lvd_enable_elc_event, "ra8_lvd_enable_elc_event", null);
    exportCompat(@import("lvd_events.zig").ra8_lvd_filter_delay_us, "ra8_lvd_filter_delay_us", null);
    exportCompat(@import("lvd_events.zig").ra8_lvd_relock_n_channels, "ra8_lvd_relock_n_channels", null);
    exportCompat(@import("lvd_events.zig").ra8_lvd_set_security, "ra8_lvd_set_security", null);
    exportCompat(@import("lvd_events.zig").ra8_lvd_unlock_n_channels, "ra8_lvd_unlock_n_channels", null);
    // lvd_runtime.zig
    exportCompat(@import("lvd_runtime.zig").ra8_lvd_clear_status, "ra8_lvd_clear_status", null);
    exportCompat(@import("lvd_runtime.zig").ra8_lvd_disable_cmpe, "ra8_lvd_disable_cmpe", null);
    exportCompat(@import("lvd_runtime.zig").ra8_lvd_disable_irq, "ra8_lvd_disable_irq", null);
    exportCompat(@import("lvd_runtime.zig").ra8_lvd_disable_reset, "ra8_lvd_disable_reset", null);
    exportCompat(@import("lvd_runtime.zig").ra8_lvd_enable_cmpe, "ra8_lvd_enable_cmpe", null);
    exportCompat(@import("lvd_runtime.zig").ra8_lvd_enable_irq, "ra8_lvd_enable_irq", null);
    exportCompat(@import("lvd_runtime.zig").ra8_lvd_enable_reset, "ra8_lvd_enable_reset", null);
    exportCompat(@import("lvd_runtime.zig").ra8_lvd_get_status, "ra8_lvd_get_status", null);
    exportCompat(@import("lvd_runtime.zig").ra8_lvd_set_filter, "ra8_lvd_set_filter", null);
    exportCompat(@import("lvd_runtime.zig").ra8_lvd_set_hysteresis_mode, "ra8_lvd_set_hysteresis_mode", null);
    exportCompat(@import("lvd_runtime.zig").ra8_lvd_set_negate_mode, "ra8_lvd_set_negate_mode", null);
    // mpc.zig
    exportCompat(@import("mpc.zig").ra8_mpc_read_pfs, "ra8_mpc_read_pfs", null);
    exportCompat(@import("mpc.zig").ra8_mpc_route_peripheral, "ra8_mpc_route_peripheral", null);
    exportCompat(@import("mpc.zig").ra8_mpc_set_analog, "ra8_mpc_set_analog", null);
    exportCompat(@import("mpc.zig").ra8_mpc_set_gpio, "ra8_mpc_set_gpio", null);
    exportCompat(@import("mpc.zig").ra8_mpc_set_irq, "ra8_mpc_set_irq", null);
    exportCompat(@import("mpc.zig").ra8_mpc_set_open_drain, "ra8_mpc_set_open_drain", null);
    exportCompat(@import("mpc.zig").ra8_mpc_set_pull, "ra8_mpc_set_pull", null);
    // mstp.zig
    exportCompat(@import("mstp.zig").ra8_mstp_disable, "ra8_mstp_disable", null);
    exportCompat(@import("mstp.zig").ra8_mstp_enable, "ra8_mstp_enable", null);
    exportCompat(@import("mstp.zig").ra8_mstp_get_refcount, "ra8_mstp_get_refcount", null);
    exportCompat(@import("mstp.zig").ra8_mstp_init, "ra8_mstp_init", null);
    exportCompat(@import("mstp.zig").ra8_mstp_is_stopped, "ra8_mstp_is_stopped", null);
    // npu.zig
    exportCompat(@import("npu.zig").ra8_npu_clear_irq, "ra8_npu_clear_irq", null);
    exportCompat(@import("npu.zig").ra8_npu_deinit, "ra8_npu_deinit", null);
    exportCompat(@import("npu.zig").ra8_npu_init, "ra8_npu_init", null);
    exportCompat(@import("npu.zig").ra8_npu_irq_arm, "ra8_npu_irq_arm", null);
    exportCompat(@import("npu.zig").ra8_npu_irq_handler, "ra8_npu_irq_handler", null);
    exportCompat(@import("npu.zig").ra8_npu_poll, "ra8_npu_poll", null);
    exportCompat(@import("npu.zig").ra8_npu_read_config, "ra8_npu_read_config", null);
    exportCompat(@import("npu.zig").ra8_npu_read_id, "ra8_npu_read_id", null);
    exportCompat(@import("npu.zig").ra8_npu_read_prot, "ra8_npu_read_prot", null);
    exportCompat(@import("npu.zig").ra8_npu_read_qread, "ra8_npu_read_qread", null);
    exportCompat(@import("npu.zig").ra8_npu_read_status, "ra8_npu_read_status", null);
    exportCompat(@import("npu.zig").ra8_npu_reset, "ra8_npu_reset", null);
    exportCompat(@import("npu.zig").ra8_npu_run, "ra8_npu_run", null);
    exportCompat(@import("npu.zig").ra8_npu_submit, "ra8_npu_submit", null);
    exportCompat(@import("npu.zig").ra8_npu_wait, "ra8_npu_wait", null);
    exportCompat(@import("npu.zig").ra8_npu_wait_irq, "ra8_npu_wait_irq", null);
    // npu_loader.zig
    exportCompat(@import("npu_loader.zig").ra8_npu_arena_bytes, "ra8_npu_arena_bytes", null);
    exportCompat(@import("npu_loader.zig").ra8_npu_load, "ra8_npu_load", null);
    exportCompat(@import("npu_loader.zig").ra8_npu_model_from_flash, "ra8_npu_model_from_flash", null);
    exportCompat(@import("npu_loader.zig").ra8_npu_shared_arena_bytes, "ra8_npu_shared_arena_bytes", null);
    exportCompat(@import("npu_loader.zig").ra8_npu_table_load, "ra8_npu_table_load", null);
    // npu_quant.zig
    exportCompat(@import("npu_quant.zig").ra8_npu_dequantize_i8, "ra8_npu_dequantize_i8", null);
    exportCompat(@import("npu_quant.zig").ra8_npu_dequantize_u8, "ra8_npu_dequantize_u8", null);
    exportCompat(@import("npu_quant.zig").ra8_npu_quantize_i8, "ra8_npu_quantize_i8", null);
    exportCompat(@import("npu_quant.zig").ra8_npu_quantize_u8, "ra8_npu_quantize_u8", null);
    // pdg.zig
    exportCompat(@import("pdg.zig").ra8_pdg_get_delay, "ra8_pdg_get_delay", null);
    exportCompat(@import("pdg.zig").ra8_pdg_get_status_full, "ra8_pdg_get_status_full", null);
    exportCompat(@import("pdg.zig").ra8_pdg_init, "ra8_pdg_init", null);
    exportCompat(@import("pdg.zig").ra8_pdg_set_delay, "ra8_pdg_set_delay", null);
    // pdm.zig
    exportCompat(@import("pdm.zig").ra8_pdm_configure, "ra8_pdm_configure", null);
    exportCompat(@import("pdm.zig").ra8_pdm_start, "ra8_pdm_start", null);
    exportCompat(@import("pdm.zig").ra8_pdm_read_enable, "ra8_pdm_read_enable", null);
    exportCompat(@import("pdm.zig").ra8_pdm_stop, "ra8_pdm_stop", null);
    exportCompat(@import("pdm.zig").ra8_pdm_read, "ra8_pdm_read", null);
    exportCompat(@import("pdm.zig").ra8_pdm_deinit, "ra8_pdm_deinit", null);
    exportCompat(@import("pdm.zig").ra8_pdm_init, "ra8_pdm_init", null);
    exportCompat(@import("pdm.zig").ra8_pdm_stream_disable, "ra8_pdm_stream_disable", null);
    exportCompat(@import("pdm.zig").ra8_pdm_stream_enable, "ra8_pdm_stream_enable", null);
    // poeg.zig
    exportCompat(@import("poeg.zig").ra8_poeg_clear_status, "ra8_poeg_clear_status", null);
    exportCompat(@import("poeg.zig").ra8_poeg_get_status, "ra8_poeg_get_status", null);
    exportCompat(@import("poeg.zig").ra8_poeg_init, "ra8_poeg_init", null);
    exportCompat(@import("poeg.zig").ra8_poeg_trigger_stop, "ra8_poeg_trigger_stop", null);
    // pwr.zig
    exportCompat(@import("pwr.zig").ra8_pwr_get_clock_hz, "ra8_pwr_get_clock_hz", null);
    exportCompat(@import("pwr.zig").ra8_pwr_init, "ra8_pwr_init", null);
    // reset.zig
    exportCompat(@import("reset.zig").ra8_reset_clear_cause, "ra8_reset_clear_cause", null);
    exportCompat(@import("reset.zig").ra8_reset_get_cause, "ra8_reset_get_cause", null);
    exportCompat(@import("reset.zig").ra8_reset_get_raw, "ra8_reset_get_raw", null);
    exportCompat(@import("reset.zig").ra8_reset_init, "ra8_reset_init", null);
    exportCompat(@import("reset.zig").ra8_reset_software_reset, "ra8_reset_software_reset", null);
    exportCompat(@import("reset.zig").ra8_reset_test_only_reset_state, "ra8_reset_test_only_reset_state", null);
    // rmac.zig
    exportCompat(@import("rmac.zig").ra8_rmac_attach_handler, "ra8_rmac_attach_handler", null);
    exportCompat(@import("rmac.zig").ra8_rmac_deinit, "ra8_rmac_deinit", null);
    exportCompat(@import("rmac.zig").ra8_rmac_dispatch, "ra8_rmac_dispatch", null);
    exportCompat(@import("rmac.zig").ra8_rmac_enter_stop, "ra8_rmac_enter_stop", null);
    exportCompat(@import("rmac.zig").ra8_rmac_exit_stop, "ra8_rmac_exit_stop", null);
    exportCompat(@import("rmac.zig").ra8_rmac_init, "ra8_rmac_init", null);
    exportCompat(@import("rmac.zig").ra8_rmac_mdio_c22_read, "ra8_rmac_mdio_c22_read", null);
    exportCompat(@import("rmac.zig").ra8_rmac_mdio_c22_write, "ra8_rmac_mdio_c22_write", null);
    exportCompat(@import("rmac.zig").ra8_rmac_mdio_c45_read, "ra8_rmac_mdio_c45_read", null);
    exportCompat(@import("rmac.zig").ra8_rmac_mdio_c45_write, "ra8_rmac_mdio_c45_write", null);
    exportCompat(@import("rmac.zig").ra8_rmac_set_frame_size, "ra8_rmac_set_frame_size", null);
    exportCompat(@import("rmac.zig").ra8_rmac_set_link, "ra8_rmac_set_link", null);
    exportCompat(@import("rmac.zig").ra8_rmac_set_loopback, "ra8_rmac_set_loopback", null);
    exportCompat(@import("rmac.zig").ra8_rmac_set_lpi, "ra8_rmac_set_lpi", null);
    exportCompat(@import("rmac.zig").ra8_rmac_set_mac_address, "ra8_rmac_set_mac_address", null);
    exportCompat(@import("rmac.zig").ra8_rmac_set_magic_packet, "ra8_rmac_set_magic_packet", null);
    exportCompat(@import("rmac.zig").ra8_rmac_set_pause_frame, "ra8_rmac_set_pause_frame", null);
    exportCompat(@import("rmac.zig").ra8_rmac_set_pfc_group, "ra8_rmac_set_pfc_group", null);
    exportCompat(@import("rmac.zig").ra8_rmac_set_ptp_filter, "ra8_rmac_set_ptp_filter", null);
    exportCompat(@import("rmac.zig").ra8_rmac_set_rx_filter, "ra8_rmac_set_rx_filter", null);
    exportCompat(@import("rmac.zig").ra8_rmac_set_vlan_framing, "ra8_rmac_set_vlan_framing", null);
    // rmac_mgmt.zig
    exportCompat(@import("rmac_mgmt.zig").ra8_rmac_clear_status, "ra8_rmac_clear_status", null);
    exportCompat(@import("rmac_mgmt.zig").ra8_rmac_get_status, "ra8_rmac_get_status", null);
    exportCompat(@import("rmac_mgmt.zig").ra8_rmac_read_stats, "ra8_rmac_read_stats", null);
    // rmac_phy.zig
    exportCompat(@import("rmac_phy.zig").ra8_rmac_phy_auto_neg_start, "ra8_rmac_phy_auto_neg_start", null);
    exportCompat(@import("rmac_phy.zig").ra8_rmac_phy_auto_neg_wait, "ra8_rmac_phy_auto_neg_wait", null);
    exportCompat(@import("rmac_phy.zig").ra8_rmac_phy_link_status, "ra8_rmac_phy_link_status", null);
    exportCompat(@import("rmac_phy.zig").ra8_rmac_phy_reset, "ra8_rmac_phy_reset", null);
    exportCompat(@import("rmac_phy.zig").ra8_rmac_phy_set_advertise, "ra8_rmac_phy_set_advertise", null);
    // rmac_phy_drv.zig
    exportCompat(@import("rmac_phy_drv.zig").ra8_rmac_phy_auto_negotiate_start, "ra8_rmac_phy_auto_negotiate_start", null);
    exportCompat(@import("rmac_phy_drv.zig").ra8_rmac_phy_close, "ra8_rmac_phy_close", null);
    exportCompat(@import("rmac_phy_drv.zig").ra8_rmac_phy_link_status_get, "ra8_rmac_phy_link_status_get", null);
    exportCompat(@import("rmac_phy_drv.zig").ra8_rmac_phy_lsi_get, "ra8_rmac_phy_lsi_get", null);
    exportCompat(@import("rmac_phy_drv.zig").ra8_rmac_phy_mdio_read, "ra8_rmac_phy_mdio_read", null);
    exportCompat(@import("rmac_phy_drv.zig").ra8_rmac_phy_mdio_write, "ra8_rmac_phy_mdio_write", null);
    exportCompat(@import("rmac_phy_drv.zig").ra8_rmac_phy_open, "ra8_rmac_phy_open", null);
    // rsip.zig
    exportCompat(@import("rsip.zig").ra8_rsip_attach_handler, "ra8_rsip_attach_handler", null);
    exportCompat(@import("rsip.zig").ra8_rsip_backend_name, "ra8_rsip_backend_name", null);
    exportCompat(@import("rsip.zig").ra8_rsip_clear_status, "ra8_rsip_clear_status", null);
    exportCompat(@import("rsip.zig").ra8_rsip_deinit, "ra8_rsip_deinit", null);
    exportCompat(@import("rsip.zig").ra8_rsip_dispatch, "ra8_rsip_dispatch", null);
    exportCompat(@import("rsip.zig").ra8_rsip_enter_stop, "ra8_rsip_enter_stop", null);
    exportCompat(@import("rsip.zig").ra8_rsip_exit_stop, "ra8_rsip_exit_stop", null);
    exportCompat(@import("rsip.zig").ra8_rsip_get_backend, "ra8_rsip_get_backend", null);
    exportCompat(@import("rsip.zig").ra8_rsip_get_status, "ra8_rsip_get_status", null);
    exportCompat(@import("rsip.zig").ra8_rsip_hmac_sha256_final, "ra8_rsip_hmac_sha256_final", null);
    exportCompat(@import("rsip.zig").ra8_rsip_hmac_sha256_init, "ra8_rsip_hmac_sha256_init", null);
    exportCompat(@import("rsip.zig").ra8_rsip_hmac_sha256_update, "ra8_rsip_hmac_sha256_update", null);
    exportCompat(@import("rsip.zig").ra8_rsip_init, "ra8_rsip_init", null);
    exportCompat(@import("rsip.zig").ra8_rsip_sha256, "ra8_rsip_sha256", null);
    exportCompat(@import("rsip.zig").ra8_rsip_sha256_final, "ra8_rsip_sha256_final", null);
    exportCompat(@import("rsip.zig").ra8_rsip_sha256_init, "ra8_rsip_sha256_init", null);
    exportCompat(@import("rsip.zig").ra8_rsip_sha256_update, "ra8_rsip_sha256_update", null);
    exportCompat(@import("rsip.zig").ra8_rsip_trng_read, "ra8_rsip_trng_read", null);
    // rsip_asym.zig
    exportCompat(@import("rsip_asym.zig").ra8_rsip_dotf_route, "ra8_rsip_dotf_route", null);
    exportCompat(@import("rsip_asym.zig").ra8_rsip_hash, "ra8_rsip_hash", null);
    exportCompat(@import("rsip_asym.zig").ra8_rsip_hmac, "ra8_rsip_hmac", null);
    exportCompat(@import("rsip_asym.zig").ra8_rsip_kdf, "ra8_rsip_kdf", null);
    exportCompat(@import("rsip_asym.zig").ra8_rsip_key_unwrap, "ra8_rsip_key_unwrap", null);
    exportCompat(@import("rsip_asym.zig").ra8_rsip_key_wrap, "ra8_rsip_key_wrap", null);
    exportCompat(@import("rsip_asym.zig").ra8_rsip_kv_count, "ra8_rsip_kv_count", null);
    exportCompat(@import("rsip_asym.zig").ra8_rsip_kv_erase, "ra8_rsip_kv_erase", null);
    exportCompat(@import("rsip_asym.zig").ra8_rsip_kv_read, "ra8_rsip_kv_read", null);
    exportCompat(@import("rsip_asym.zig").ra8_rsip_kv_write, "ra8_rsip_kv_write", null);
    exportCompat(@import("rsip_asym.zig").ra8_rsip_oem_bl_version_get, "ra8_rsip_oem_bl_version_get", null);
    exportCompat(@import("rsip_asym.zig").ra8_rsip_oem_bl_version_increment, "ra8_rsip_oem_bl_version_increment", null);
    exportCompat(@import("rsip_asym.zig").ra8_rsip_oem_bl_version_lock, "ra8_rsip_oem_bl_version_lock", null);
    // rsip_cipher.zig
    exportCompat(@import("rsip_cipher.zig").ra8_rsip_aes128_install_plain, "ra8_rsip_aes128_install_plain", null);
    exportCompat(@import("rsip_cipher.zig").ra8_rsip_aes192_install_plain, "ra8_rsip_aes192_install_plain", null);
    exportCompat(@import("rsip_cipher.zig").ra8_rsip_aes256_install_plain, "ra8_rsip_aes256_install_plain", null);
    exportCompat(@import("rsip_cipher.zig").ra8_rsip_aes_ccm, "ra8_rsip_aes_ccm", null);
    exportCompat(@import("rsip_cipher.zig").ra8_rsip_aes_cipher, "ra8_rsip_aes_cipher", null);
    exportCompat(@import("rsip_cipher.zig").ra8_rsip_aes_gcm, "ra8_rsip_aes_gcm", null);
    exportCompat(@import("rsip_cipher.zig").ra8_rsip_chacha20, "ra8_rsip_chacha20", null);
    exportCompat(@import("rsip_cipher.zig").ra8_rsip_chacha20_install_plain, "ra8_rsip_chacha20_install_plain", null);
    exportCompat(@import("rsip_cipher.zig").ra8_rsip_chacha20_poly1305, "ra8_rsip_chacha20_poly1305", null);
    exportCompat(@import("rsip_cipher.zig").ra8_rsip_hmac_install_plain, "ra8_rsip_hmac_install_plain", null);
    exportCompat(@import("rsip_cipher.zig").ra8_rsip_oem_install, "ra8_rsip_oem_install", null);
    exportCompat(@import("rsip_cipher.zig").ra8_rsip_poly1305, "ra8_rsip_poly1305", null);
    // rsip_devsec.zig
    exportCompat(@import("rsip_devsec.zig").ra8_rsip_debug_level_get, "ra8_rsip_debug_level_get", null);
    exportCompat(@import("rsip_devsec.zig").ra8_rsip_debug_level_set, "ra8_rsip_debug_level_set", null);
    exportCompat(@import("rsip_devsec.zig").ra8_rsip_dpa_arm, "ra8_rsip_dpa_arm", null);
    exportCompat(@import("rsip_devsec.zig").ra8_rsip_life_advance, "ra8_rsip_life_advance", null);
    exportCompat(@import("rsip_devsec.zig").ra8_rsip_life_get, "ra8_rsip_life_get", null);
    exportCompat(@import("rsip_devsec.zig").ra8_rsip_tamper_ack, "ra8_rsip_tamper_ack", null);
    exportCompat(@import("rsip_devsec.zig").ra8_rsip_tamper_enable, "ra8_rsip_tamper_enable", null);
    exportCompat(@import("rsip_devsec.zig").ra8_rsip_tamper_status, "ra8_rsip_tamper_status", null);
    // rsip_ecc.zig
    exportCompat(@import("rsip_ecc.zig").ra8_rsip_ecdh_compute, "ra8_rsip_ecdh_compute", null);
    exportCompat(@import("rsip_ecc.zig").ra8_rsip_ecdsa_sign, "ra8_rsip_ecdsa_sign", null);
    exportCompat(@import("rsip_ecc.zig").ra8_rsip_ecdsa_verify, "ra8_rsip_ecdsa_verify", null);
    exportCompat(@import("rsip_ecc.zig").ra8_rsip_eddsa_sign, "ra8_rsip_eddsa_sign", null);
    exportCompat(@import("rsip_ecc.zig").ra8_rsip_eddsa_verify, "ra8_rsip_eddsa_verify", null);
    // rsip_key_injection.zig
    exportCompat(@import("rsip_key_injection.zig").ra8_rsip_key_inject_aes, "ra8_rsip_key_inject_aes", null);
    exportCompat(@import("rsip_key_injection.zig").ra8_rsip_key_inject_ecc, "ra8_rsip_key_inject_ecc", null);
    exportCompat(@import("rsip_key_injection.zig").ra8_rsip_key_inject_rsa, "ra8_rsip_key_inject_rsa", null);
    exportCompat(@import("rsip_key_injection.zig").ra8_rsip_key_validate, "ra8_rsip_key_validate", null);
    // rsip_protected.zig
    exportCompat(@import("rsip_protected.zig").ra8_rsip_protected_aes_decrypt, "ra8_rsip_protected_aes_decrypt", null);
    exportCompat(@import("rsip_protected.zig").ra8_rsip_protected_aes_encrypt, "ra8_rsip_protected_aes_encrypt", null);
    exportCompat(@import("rsip_protected.zig").ra8_rsip_protected_aes_finish, "ra8_rsip_protected_aes_finish", null);
    exportCompat(@import("rsip_protected.zig").ra8_rsip_protected_aes_init, "ra8_rsip_protected_aes_init", null);
    exportCompat(@import("rsip_protected.zig").ra8_rsip_protected_ecdsa_sign, "ra8_rsip_protected_ecdsa_sign", null);
    exportCompat(@import("rsip_protected.zig").ra8_rsip_protected_rsa_decrypt, "ra8_rsip_protected_rsa_decrypt", null);
    // rsip_rsa.zig
    exportCompat(@import("rsip_rsa.zig").ra8_rsip_rsa_decrypt, "ra8_rsip_rsa_decrypt", null);
    exportCompat(@import("rsip_rsa.zig").ra8_rsip_rsa_encrypt, "ra8_rsip_rsa_encrypt", null);
    exportCompat(@import("rsip_rsa.zig").ra8_rsip_rsa_sign, "ra8_rsip_rsa_sign", null);
    exportCompat(@import("rsip_rsa.zig").ra8_rsip_rsa_verify, "ra8_rsip_rsa_verify", null);
    // rtc_calendar.zig
    exportCompat(@import("rtc_calendar.zig").ra8_rtc_get, "ra8_rtc_get", null);
    exportCompat(@import("rtc_calendar.zig").ra8_rtc_set, "ra8_rtc_set", null);
    exportCompat(@import("rtc_calendar.zig").ra8_rtc_set_alarm, "ra8_rtc_set_alarm", null);
    // rtc_events.zig
    exportCompat(@import("rtc_events.zig").ra8_rtc_attach_handler, "ra8_rtc_attach_handler", null);
    exportCompat(@import("rtc_events.zig").ra8_rtc_clear_status, "ra8_rtc_clear_status", null);
    exportCompat(@import("rtc_events.zig").ra8_rtc_deinit, "ra8_rtc_deinit", null);
    exportCompat(@import("rtc_events.zig").ra8_rtc_dispatch, "ra8_rtc_dispatch", null);
    exportCompat(@import("rtc_events.zig").ra8_rtc_get_status, "ra8_rtc_get_status", null);
    exportCompat(@import("rtc_events.zig").ra8_rtc_set_irq_enable, "ra8_rtc_set_irq_enable", null);
    // rtc_init.zig
    exportCompat(@import("rtc_init.zig").ra8_rtc_clock_init, "ra8_rtc_clock_init", null);
    exportCompat(@import("rtc_init.zig").ra8_rtc_init, "ra8_rtc_init", null);
    // rtc_stop.zig
    exportCompat(@import("rtc_stop.zig").ra8_rtc_enter_stop, "ra8_rtc_enter_stop", null);
    exportCompat(@import("rtc_stop.zig").ra8_rtc_exit_stop, "ra8_rtc_exit_stop", null);
    // sau.zig
    exportCompat(@import("sau.zig").ra8_sau_is_enabled, "ra8_sau_is_enabled", null);
    // sci.zig
    exportCompat(@import("sci.zig").ra8_sci_flush, "ra8_sci_flush", null);
    exportCompat(@import("sci.zig").ra8_sci_init, "ra8_sci_init", null);
    exportCompat(@import("sci.zig").ra8_sci_read, "ra8_sci_read", null);
    exportCompat(@import("sci.zig").ra8_sci_write, "ra8_sci_write", null);
    exportCompat(@import("sci.zig").ra8_sci_write_polling, "ra8_sci_write_polling", null);
    // sci_ctl.zig
    exportCompat(@import("sci_ctl.zig").ra8_sci_attach_rx_handler, "ra8_sci_attach_rx_handler", null);
    // sci_dma_isr.zig
    exportCompat(@import("sci_dma_isr.zig").ra8_sci_dispatch_eri, "ra8_sci_dispatch_eri", null);
    exportCompat(@import("sci_dma_isr.zig").ra8_sci_dispatch_rxi, "ra8_sci_dispatch_rxi", null);
    exportCompat(@import("sci_dma_isr.zig").ra8_sci_dispatch_txi, "ra8_sci_dispatch_txi", null);
    // sci_lin.zig
    exportCompat(@import("sci_lin.zig").ra8_sci_lin_init, "ra8_sci_lin_init", null);
    exportCompat(@import("sci_lin.zig").ra8_sci_lin_pid, "ra8_sci_lin_pid", null);
    exportCompat(@import("sci_lin.zig").ra8_sci_lin_send_header, "ra8_sci_lin_send_header", null);
    exportCompat(@import("sci_lin.zig").ra8_sci_lin_send_response, "ra8_sci_lin_send_response", null);
    // sci_spi.zig
    exportCompat(@import("sci_spi.zig").ra8_sci_spi_deinit, "ra8_sci_spi_deinit", null);
    exportCompat(@import("sci_spi.zig").ra8_sci_spi_init, "ra8_sci_spi_init", null);
    exportCompat(@import("sci_spi.zig").ra8_sci_spi_set_clock, "ra8_sci_spi_set_clock", null);
    exportCompat(@import("sci_spi.zig").ra8_sci_spi_xfer, "ra8_sci_spi_xfer", null);
    exportCompat(@import("sci_spi.zig").ra8_sci_spi_xfer8, "ra8_sci_spi_xfer8", null);
    // sdcard.zig
    exportCompat(@import("sdcard.zig").ra8_sdcard_deinit, "ra8_sdcard_deinit", null);
    exportCompat(@import("sdcard.zig").ra8_sdcard_get_capacity, "ra8_sdcard_get_capacity", null);
    exportCompat(@import("sdcard.zig").ra8_sdcard_get_type, "ra8_sdcard_get_type", null);
    exportCompat(@import("sdcard.zig").ra8_sdcard_init, "ra8_sdcard_init", null);
    exportCompat(@import("sdcard.zig").ra8_sdcard_read_blocks, "ra8_sdcard_read_blocks", null);
    exportCompat(@import("sdcard.zig").ra8_sdcard_write_blocks, "ra8_sdcard_write_blocks", null);
    // sdhi.zig
    exportCompat(@import("sdhi.zig").ra8_sdhi_get_status, "ra8_sdhi_get_status", null);
    // sdramc.zig
    exportCompat(@import("sdramc.zig").ra8_sdramc_deinit, "ra8_sdramc_deinit", null);
    exportCompat(@import("sdramc.zig").ra8_sdramc_enter_self_refresh, "ra8_sdramc_enter_self_refresh", null);
    exportCompat(@import("sdramc.zig").ra8_sdramc_enter_stop, "ra8_sdramc_enter_stop", null);
    exportCompat(@import("sdramc.zig").ra8_sdramc_exit_self_refresh, "ra8_sdramc_exit_self_refresh", null);
    exportCompat(@import("sdramc.zig").ra8_sdramc_exit_stop, "ra8_sdramc_exit_stop", null);
    exportCompat(@import("sdramc.zig").ra8_sdramc_get_status, "ra8_sdramc_get_status", null);
    exportCompat(@import("sdramc.zig").ra8_sdramc_init, "ra8_sdramc_init", null);
    exportCompat(@import("sdramc.zig").ra8_sdramc_set_refresh_interval, "ra8_sdramc_set_refresh_interval", null);
    // smbus.zig
    exportCompat(@import("smbus.zig").ra8_smbus_alert_dispatch, "ra8_smbus_alert_dispatch", null);
    exportCompat(@import("smbus.zig").ra8_smbus_alert_register_callback, "ra8_smbus_alert_register_callback", null);
    exportCompat(@import("smbus.zig").ra8_smbus_block_read, "ra8_smbus_block_read", null);
    exportCompat(@import("smbus.zig").ra8_smbus_block_write, "ra8_smbus_block_write", null);
    exportCompat(@import("smbus.zig").ra8_smbus_deinit, "ra8_smbus_deinit", null);
    exportCompat(@import("smbus.zig").ra8_smbus_init, "ra8_smbus_init", null);
    exportCompat(@import("smbus.zig").ra8_smbus_pec, "ra8_smbus_pec", null);
    exportCompat(@import("smbus.zig").ra8_smbus_read_byte_data, "ra8_smbus_read_byte_data", null);
    exportCompat(@import("smbus.zig").ra8_smbus_receive_byte, "ra8_smbus_receive_byte", null);
    exportCompat(@import("smbus.zig").ra8_smbus_send_byte, "ra8_smbus_send_byte", null);
    exportCompat(@import("smbus.zig").ra8_smbus_write_byte_data, "ra8_smbus_write_byte_data", null);
    // spi_b_clock.zig
    exportCompat(@import("spi_b_clock.zig").ra8_spi_set_clock, "ra8_spi_set_clock", null);
    // spi_b_setup.zig
    exportCompat(@import("spi_b_setup.zig").ra8_spi_deinit, "ra8_spi_deinit", null);
    exportCompat(@import("spi_b_setup.zig").ra8_spi_init, "ra8_spi_init", null);
    // spi_b_xfer.zig
    exportCompat(@import("spi_b_xfer.zig").ra8_spi_write_read, "ra8_spi_write_read", null);
    exportCompat(@import("spi_b_xfer.zig").ra8_spi_xfer8, "ra8_spi_xfer8", null);
    // sram.zig
    exportCompat(@import("sram.zig").ra8_sram_clear_address, "ra8_sram_clear_address", null);
    exportCompat(@import("sram.zig").ra8_sram_clear_status, "ra8_sram_clear_status", null);
    exportCompat(@import("sram.zig").ra8_sram_deinit, "ra8_sram_deinit", null);
    exportCompat(@import("sram.zig").ra8_sram_enter_stop, "ra8_sram_enter_stop", null);
    exportCompat(@import("sram.zig").ra8_sram_exit_stop, "ra8_sram_exit_stop", null);
    exportCompat(@import("sram.zig").ra8_sram_get_bank_info, "ra8_sram_get_bank_info", null);
    exportCompat(@import("sram.zig").ra8_sram_get_status, "ra8_sram_get_status", null);
    exportCompat(@import("sram.zig").ra8_sram_init, "ra8_sram_init", null);
    exportCompat(@import("sram.zig").ra8_sram_self_test, "ra8_sram_self_test", null);
    exportCompat(@import("sram.zig").ra8_sram_set_eccrgn, "ra8_sram_set_eccrgn", null);
    exportCompat(@import("sram.zig").ra8_sram_set_mode, "ra8_sram_set_mode", null);
    exportCompat(@import("sram.zig").ra8_sram_set_wait_state_for_clock, "ra8_sram_set_wait_state_for_clock", null);
    exportCompat(@import("sram.zig").ra8_sram_zero_init_bank, "ra8_sram_zero_init_bank", null);
    // sram_security.zig
    exportCompat(@import("sram_security.zig").ra8_sram_attach_bank_handler, "ra8_sram_attach_bank_handler", null);
    exportCompat(@import("sram_security.zig").ra8_sram_attach_handler, "ra8_sram_attach_handler", null);
    exportCompat(@import("sram_security.zig").ra8_sram_dispatch, "ra8_sram_dispatch", null);
    exportCompat(@import("sram_security.zig").ra8_sram_dispatch_from_esr, "ra8_sram_dispatch_from_esr", null);
    exportCompat(@import("sram_security.zig").ra8_sram_set_boundary, "ra8_sram_set_boundary", null);
    exportCompat(@import("sram_security.zig").ra8_sram_set_ecc_security, "ra8_sram_set_ecc_security", null);
    exportCompat(@import("sram_security.zig").ra8_sram_set_security, "ra8_sram_set_security", null);
    // ssie.zig
    exportCompat(@import("ssie.zig").ra8_ssie_attach_handler, "ra8_ssie_attach_handler", null);
    exportCompat(@import("ssie.zig").ra8_ssie_clear_status, "ra8_ssie_clear_status", null);
    exportCompat(@import("ssie.zig").ra8_ssie_deinit, "ra8_ssie_deinit", null);
    exportCompat(@import("ssie.zig").ra8_ssie_dispatch, "ra8_ssie_dispatch", null);
    exportCompat(@import("ssie.zig").ra8_ssie_enter_stop, "ra8_ssie_enter_stop", null);
    exportCompat(@import("ssie.zig").ra8_ssie_exit_stop, "ra8_ssie_exit_stop", null);
    exportCompat(@import("ssie.zig").ra8_ssie_get_status, "ra8_ssie_get_status", null);
    exportCompat(@import("ssie.zig").ra8_ssie_init, "ra8_ssie_init", null);
    exportCompat(@import("ssie.zig").ra8_ssie_mute, "ra8_ssie_mute", null);
    exportCompat(@import("ssie.zig").ra8_ssie_read_buffer, "ra8_ssie_read_buffer", null);
    exportCompat(@import("ssie.zig").ra8_ssie_read_sample, "ra8_ssie_read_sample", null);
    exportCompat(@import("ssie.zig").ra8_ssie_set_irq_enable, "ra8_ssie_set_irq_enable", null);
    exportCompat(@import("ssie.zig").ra8_ssie_set_thresholds, "ra8_ssie_set_thresholds", null);
    exportCompat(@import("ssie.zig").ra8_ssie_start, "ra8_ssie_start", null);
    exportCompat(@import("ssie.zig").ra8_ssie_start_recovery, "ra8_ssie_start_recovery", null);
    exportCompat(@import("ssie.zig").ra8_ssie_stop, "ra8_ssie_stop", null);
    exportCompat(@import("ssie.zig").ra8_ssie_write_buffer, "ra8_ssie_write_buffer", null);
    exportCompat(@import("ssie.zig").ra8_ssie_write_sample, "ra8_ssie_write_sample", null);
    // ssie_stream.zig
    exportCompat(@import("ssie_stream.zig").ra8_ssie_attach_dma, "ra8_ssie_attach_dma", null);
    exportCompat(@import("ssie_stream.zig").ra8_ssie_attach_dma_pair, "ra8_ssie_attach_dma_pair", null);
    exportCompat(@import("ssie_stream.zig").ra8_ssie_detach_dma, "ra8_ssie_detach_dma", null);
    exportCompat(@import("ssie_stream.zig").ra8_ssie_recv_iso, "ra8_ssie_recv_iso", null);
    exportCompat(@import("ssie_stream.zig").ra8_ssie_send_iso, "ra8_ssie_send_iso", null);
    // touch.zig
    exportCompat(@import("touch.zig").ra8_touch_attach_handler, "ra8_touch_attach_handler", null);
    exportCompat(@import("touch.zig").ra8_touch_calibrate, "ra8_touch_calibrate", null);
    exportCompat(@import("touch.zig").ra8_touch_close, "ra8_touch_close", null);
    exportCompat(@import("touch.zig").ra8_touch_dispatch_irq, "ra8_touch_dispatch_irq", null);
    exportCompat(@import("touch.zig").ra8_touch_open, "ra8_touch_open", null);
    exportCompat(@import("touch.zig").ra8_touch_read, "ra8_touch_read", null);
    if (builtin.os.tag != .freestanding) exportCompat(@import("touch.zig").testDecode, "ra8_touch_test_decode", null);
    // tsn.zig
    exportCompat(@import("tsn.zig").ra8_tsn_clear_status, "ra8_tsn_clear_status", null);
    exportCompat(@import("tsn.zig").ra8_tsn_convert_to_milli_c, "ra8_tsn_convert_to_milli_c", null);
    exportCompat(@import("tsn.zig").ra8_tsn_deinit, "ra8_tsn_deinit", null);
    exportCompat(@import("tsn.zig").ra8_tsn_enter_stop, "ra8_tsn_enter_stop", null);
    exportCompat(@import("tsn.zig").ra8_tsn_exit_stop, "ra8_tsn_exit_stop", null);
    exportCompat(@import("tsn.zig").ra8_tsn_get_status, "ra8_tsn_get_status", null);
    exportCompat(@import("tsn.zig").ra8_tsn_init, "ra8_tsn_init", null);
    exportCompat(@import("tsn.zig").ra8_tsn_read_die_temp_milli_c, "ra8_tsn_read_die_temp_milli_c", null);
    exportCompat(@import("tsn.zig").ra8_tsn_read_raw, "ra8_tsn_read_raw", null);
    // ulpt.zig
    exportCompat(@import("ulpt.zig").ra8_ulpt_attach_handler, "ra8_ulpt_attach_handler", null);
    exportCompat(@import("ulpt.zig").ra8_ulpt_deinit, "ra8_ulpt_deinit", null);
    exportCompat(@import("ulpt.zig").ra8_ulpt_dispatch, "ra8_ulpt_dispatch", null);
    exportCompat(@import("ulpt.zig").ra8_ulpt_enter_stop, "ra8_ulpt_enter_stop", null);
    exportCompat(@import("ulpt.zig").ra8_ulpt_exit_stop, "ra8_ulpt_exit_stop", null);
    exportCompat(@import("ulpt.zig").ra8_ulpt_get_status, "ra8_ulpt_get_status", null);
    exportCompat(@import("ulpt.zig").ra8_ulpt_init, "ra8_ulpt_init", null);
    exportCompat(@import("ulpt.zig").ra8_ulpt_set_period, "ra8_ulpt_set_period", null);
    exportCompat(@import("ulpt.zig").ra8_ulpt_start, "ra8_ulpt_start", null);
    exportCompat(@import("ulpt.zig").ra8_ulpt_stop, "ra8_ulpt_stop", null);
    // usb_cdc.zig
    exportCompat(@import("usb_cdc.zig").ra8_usb_cdc_attach, "ra8_usb_cdc_attach", null);
    exportCompat(@import("usb_cdc.zig").ra8_usb_cdc_deinit, "ra8_usb_cdc_deinit", null);
    exportCompat(@import("usb_cdc.zig").ra8_usb_cdc_get_line_coding, "ra8_usb_cdc_get_line_coding", null);
    exportCompat(@import("usb_cdc.zig").ra8_usb_cdc_get_line_state, "ra8_usb_cdc_get_line_state", null);
    exportCompat(@import("usb_cdc.zig").ra8_usb_cdc_handle_setup, "ra8_usb_cdc_handle_setup", null);
    exportCompat(@import("usb_cdc.zig").ra8_usb_cdc_init, "ra8_usb_cdc_init", null);
    exportCompat(@import("usb_cdc.zig").ra8_usb_cdc_recv, "ra8_usb_cdc_recv", null);
    exportCompat(@import("usb_cdc.zig").ra8_usb_cdc_send, "ra8_usb_cdc_send", null);
    // usb_composite.zig
    exportCompat(@import("usb_composite.zig").ra8_usb_composite_close, "ra8_usb_composite_close", null);
    exportCompat(@import("usb_composite.zig").ra8_usb_composite_dispatch_setup, "ra8_usb_composite_dispatch_setup", null);
    exportCompat(@import("usb_composite.zig").ra8_usb_composite_get_class_count, "ra8_usb_composite_get_class_count", null);
    exportCompat(@import("usb_composite.zig").ra8_usb_composite_get_config_descriptor, "ra8_usb_composite_get_config_descriptor", null);
    exportCompat(@import("usb_composite.zig").ra8_usb_composite_get_device_descriptor, "ra8_usb_composite_get_device_descriptor", null);
    exportCompat(@import("usb_composite.zig").ra8_usb_composite_init, "ra8_usb_composite_init", null);
    exportCompat(@import("usb_composite.zig").ra8_usb_composite_register_class, "ra8_usb_composite_register_class", null);
    exportCompat(@import("usb_composite.zig").ra8_usb_composite_set_descriptors, "ra8_usb_composite_set_descriptors", null);
    exportCompat(@import("usb_composite.zig").ra8_usb_composite_step, "ra8_usb_composite_step", null);
    // usb_device.zig
    exportCompat(@import("usb_device.zig").ra8_usb_get_device_state, "ra8_usb_get_device_state", null);
    exportCompat(@import("usb_device.zig").ra8_usb_get_status, "ra8_usb_get_status", null);
    exportCompat(@import("usb_device.zig").ra8_usb_set_address, "ra8_usb_set_address", null);
    // usb_haud.zig
    exportCompat(@import("usb_haud.zig").ra8_usb_haud_attach_callback, "ra8_usb_haud_attach_callback", null);
    exportCompat(@import("usb_haud.zig").ra8_usb_haud_close, "ra8_usb_haud_close", null);
    exportCompat(@import("usb_haud.zig").ra8_usb_haud_init, "ra8_usb_haud_init", null);
    exportCompat(@import("usb_haud.zig").ra8_usb_haud_recv_samples, "ra8_usb_haud_recv_samples", null);
    exportCompat(@import("usb_haud.zig").ra8_usb_haud_send_samples, "ra8_usb_haud_send_samples", null);
    exportCompat(@import("usb_haud.zig").ra8_usb_haud_set_format, "ra8_usb_haud_set_format", null);
    exportCompat(@import("usb_haud.zig").ra8_usb_haud_set_mute, "ra8_usb_haud_set_mute", null);
    exportCompat(@import("usb_haud.zig").ra8_usb_haud_set_volume, "ra8_usb_haud_set_volume", null);
    exportCompat(@import("usb_haud.zig").ra8_usb_haud_step, "ra8_usb_haud_step", null);
    // usb_hcdc_ecm.zig
    exportCompat(@import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_attach_callback, "ra8_usb_hcdc_ecm_attach_callback", null);
    exportCompat(@import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_close, "ra8_usb_hcdc_ecm_close", null);
    exportCompat(@import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_get_link_status, "ra8_usb_hcdc_ecm_get_link_status", null);
    exportCompat(@import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_init, "ra8_usb_hcdc_ecm_init", null);
    exportCompat(@import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_parse_mac, "ra8_usb_hcdc_ecm_parse_mac", null);
    exportCompat(@import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_recv_frame, "ra8_usb_hcdc_ecm_recv_frame", null);
    exportCompat(@import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_send_frame, "ra8_usb_hcdc_ecm_send_frame", null);
    exportCompat(@import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_set_packet_filter, "ra8_usb_hcdc_ecm_set_packet_filter", null);
    exportCompat(@import("usb_hcdc_ecm.zig").ra8_usb_hcdc_ecm_step, "ra8_usb_hcdc_ecm_step", null);
    // usb_hhid.zig
    exportCompat(@import("usb_hhid.zig").ra8_usb_hhid_attach_callback, "ra8_usb_hhid_attach_callback", null);
    exportCompat(@import("usb_hhid.zig").ra8_usb_hhid_close, "ra8_usb_hhid_close", null);
    exportCompat(@import("usb_hhid.zig").ra8_usb_hhid_get_input_report, "ra8_usb_hhid_get_input_report", null);
    exportCompat(@import("usb_hhid.zig").ra8_usb_hhid_get_report, "ra8_usb_hhid_get_report", null);
    exportCompat(@import("usb_hhid.zig").ra8_usb_hhid_init, "ra8_usb_hhid_init", null);
    exportCompat(@import("usb_hhid.zig").ra8_usb_hhid_set_idle, "ra8_usb_hhid_set_idle", null);
    exportCompat(@import("usb_hhid.zig").ra8_usb_hhid_set_protocol, "ra8_usb_hhid_set_protocol", null);
    exportCompat(@import("usb_hhid.zig").ra8_usb_hhid_set_report, "ra8_usb_hhid_set_report", null);
    exportCompat(@import("usb_hhid.zig").ra8_usb_hhid_step, "ra8_usb_hhid_step", null);
    // usb_hhub.zig
    exportCompat(@import("usb_hhub.zig").ra8_usb_hhub_attach_callback, "ra8_usb_hhub_attach_callback", null);
    exportCompat(@import("usb_hhub.zig").ra8_usb_hhub_clear_port_feature, "ra8_usb_hhub_clear_port_feature", null);
    exportCompat(@import("usb_hhub.zig").ra8_usb_hhub_close, "ra8_usb_hhub_close", null);
    exportCompat(@import("usb_hhub.zig").ra8_usb_hhub_get_port_count, "ra8_usb_hhub_get_port_count", null);
    exportCompat(@import("usb_hhub.zig").ra8_usb_hhub_get_port_status, "ra8_usb_hhub_get_port_status", null);
    exportCompat(@import("usb_hhub.zig").ra8_usb_hhub_init, "ra8_usb_hhub_init", null);
    exportCompat(@import("usb_hhub.zig").ra8_usb_hhub_set_port_feature, "ra8_usb_hhub_set_port_feature", null);
    exportCompat(@import("usb_hhub.zig").ra8_usb_hhub_step, "ra8_usb_hhub_step", null);
    // usb_hmsc.zig
    exportCompat(@import("usb_hmsc.zig").ra8_usb_hmsc_attach_callback, "ra8_usb_hmsc_attach_callback", null);
    exportCompat(@import("usb_hmsc.zig").ra8_usb_hmsc_build_cbw, "ra8_usb_hmsc_build_cbw", null);
    exportCompat(@import("usb_hmsc.zig").ra8_usb_hmsc_close, "ra8_usb_hmsc_close", null);
    exportCompat(@import("usb_hmsc.zig").ra8_usb_hmsc_decode_csw, "ra8_usb_hmsc_decode_csw", null);
    exportCompat(@import("usb_hmsc.zig").ra8_usb_hmsc_init, "ra8_usb_hmsc_init", null);
    exportCompat(@import("usb_hmsc.zig").ra8_usb_hmsc_inquiry, "ra8_usb_hmsc_inquiry", null);
    exportCompat(@import("usb_hmsc.zig").ra8_usb_hmsc_read10, "ra8_usb_hmsc_read10", null);
    exportCompat(@import("usb_hmsc.zig").ra8_usb_hmsc_read_capacity, "ra8_usb_hmsc_read_capacity", null);
    exportCompat(@import("usb_hmsc.zig").ra8_usb_hmsc_write10, "ra8_usb_hmsc_write10", null);
    // usb_hmsc_enum.zig
    exportCompat(@import("usb_hmsc_enum.zig").ra8_usb_hmsc_enumerate, "ra8_usb_hmsc_enumerate", null);
    // usb_host_bulk.zig
    exportCompat(@import("usb_host_bulk.zig").ra8_usb_host_bulk_in, "ra8_usb_host_bulk_in", null);
    exportCompat(@import("usb_host_bulk.zig").ra8_usb_host_bulk_out, "ra8_usb_host_bulk_out", null);
    exportCompat(@import("usb_host_bulk.zig").ra8_usb_host_pipe_setup, "ra8_usb_host_pipe_setup", null);
    // usb_host_ctrl.zig
    exportCompat(@import("usb_host_ctrl.zig").ra8_usb_dcp_out_read, "ra8_usb_dcp_out_read", null);
    exportCompat(@import("usb_host_ctrl.zig").ra8_usb_host_ctrl_stage, "ra8_usb_host_ctrl_stage", null);
    // usb_irq.zig
    exportCompat(@import("usb_irq.zig").ra8_usb_enter_stop, "ra8_usb_enter_stop", null);
    exportCompat(@import("usb_irq.zig").ra8_usb_exit_stop, "ra8_usb_exit_stop", null);
    exportCompat(@import("usb_irq.zig").ra8_usb_host_setup_request, "ra8_usb_host_setup_request", null);
    // usb_paud.zig
    exportCompat(@import("usb_paud.zig").ra8_usb_paud_attach_setup_handler, "ra8_usb_paud_attach_setup_handler", null);
    exportCompat(@import("usb_paud.zig").ra8_usb_paud_close, "ra8_usb_paud_close", null);
    exportCompat(@import("usb_paud.zig").ra8_usb_paud_get_format, "ra8_usb_paud_get_format", null);
    exportCompat(@import("usb_paud.zig").ra8_usb_paud_get_volume, "ra8_usb_paud_get_volume", null);
    exportCompat(@import("usb_paud.zig").ra8_usb_paud_handle_setup, "ra8_usb_paud_handle_setup", null);
    exportCompat(@import("usb_paud.zig").ra8_usb_paud_init, "ra8_usb_paud_init", null);
    exportCompat(@import("usb_paud.zig").ra8_usb_paud_recv_frame, "ra8_usb_paud_recv_frame", null);
    exportCompat(@import("usb_paud.zig").ra8_usb_paud_send_frame, "ra8_usb_paud_send_frame", null);
    exportCompat(@import("usb_paud.zig").ra8_usb_paud_set_descriptors, "ra8_usb_paud_set_descriptors", null);
    exportCompat(@import("usb_paud.zig").ra8_usb_paud_set_format, "ra8_usb_paud_set_format", null);
    exportCompat(@import("usb_paud.zig").ra8_usb_paud_set_volume, "ra8_usb_paud_set_volume", null);
    // usb_phid.zig
    exportCompat(@import("usb_phid.zig").ra8_usb_phid_attach_setup_handler, "ra8_usb_phid_attach_setup_handler", null);
    exportCompat(@import("usb_phid.zig").ra8_usb_phid_close, "ra8_usb_phid_close", null);
    exportCompat(@import("usb_phid.zig").ra8_usb_phid_get_idle, "ra8_usb_phid_get_idle", null);
    exportCompat(@import("usb_phid.zig").ra8_usb_phid_get_protocol, "ra8_usb_phid_get_protocol", null);
    exportCompat(@import("usb_phid.zig").ra8_usb_phid_handle_setup, "ra8_usb_phid_handle_setup", null);
    exportCompat(@import("usb_phid.zig").ra8_usb_phid_init, "ra8_usb_phid_init", null);
    exportCompat(@import("usb_phid.zig").ra8_usb_phid_recv_report, "ra8_usb_phid_recv_report", null);
    exportCompat(@import("usb_phid.zig").ra8_usb_phid_send_report, "ra8_usb_phid_send_report", null);
    exportCompat(@import("usb_phid.zig").ra8_usb_phid_set_descriptors, "ra8_usb_phid_set_descriptors", null);
    // usb_pmsc.zig
    exportCompat(@import("usb_pmsc.zig").ra8_usb_pmsc_attach_storage, "ra8_usb_pmsc_attach_storage", null);
    exportCompat(@import("usb_pmsc.zig").ra8_usb_pmsc_build_csw, "ra8_usb_pmsc_build_csw", null);
    exportCompat(@import("usb_pmsc.zig").ra8_usb_pmsc_close, "ra8_usb_pmsc_close", null);
    exportCompat(@import("usb_pmsc.zig").ra8_usb_pmsc_dispatch_command, "ra8_usb_pmsc_dispatch_command", null);
    exportCompat(@import("usb_pmsc.zig").ra8_usb_pmsc_feed_cbw, "ra8_usb_pmsc_feed_cbw", null);
    exportCompat(@import("usb_pmsc.zig").ra8_usb_pmsc_init, "ra8_usb_pmsc_init", null);
    exportCompat(@import("usb_pmsc.zig").ra8_usb_pmsc_step, "ra8_usb_pmsc_step", null);
    // usb_pprn.zig
    exportCompat(@import("usb_pprn.zig").ra8_usb_pprn_attach_setup_handler, "ra8_usb_pprn_attach_setup_handler", null);
    exportCompat(@import("usb_pprn.zig").ra8_usb_pprn_close, "ra8_usb_pprn_close", null);
    exportCompat(@import("usb_pprn.zig").ra8_usb_pprn_get_port_status, "ra8_usb_pprn_get_port_status", null);
    exportCompat(@import("usb_pprn.zig").ra8_usb_pprn_handle_setup, "ra8_usb_pprn_handle_setup", null);
    exportCompat(@import("usb_pprn.zig").ra8_usb_pprn_init, "ra8_usb_pprn_init", null);
    exportCompat(@import("usb_pprn.zig").ra8_usb_pprn_recv, "ra8_usb_pprn_recv", null);
    exportCompat(@import("usb_pprn.zig").ra8_usb_pprn_send, "ra8_usb_pprn_send", null);
    exportCompat(@import("usb_pprn.zig").ra8_usb_pprn_set_descriptors, "ra8_usb_pprn_set_descriptors", null);
    exportCompat(@import("usb_pprn.zig").ra8_usb_pprn_set_port_status, "ra8_usb_pprn_set_port_status", null);
    // usb_pvnd.zig
    exportCompat(@import("usb_pvnd.zig").ra8_usb_pvnd_attach_setup_handler, "ra8_usb_pvnd_attach_setup_handler", null);
    exportCompat(@import("usb_pvnd.zig").ra8_usb_pvnd_close, "ra8_usb_pvnd_close", null);
    exportCompat(@import("usb_pvnd.zig").ra8_usb_pvnd_handle_setup, "ra8_usb_pvnd_handle_setup", null);
    exportCompat(@import("usb_pvnd.zig").ra8_usb_pvnd_init, "ra8_usb_pvnd_init", null);
    exportCompat(@import("usb_pvnd.zig").ra8_usb_pvnd_recv, "ra8_usb_pvnd_recv", null);
    exportCompat(@import("usb_pvnd.zig").ra8_usb_pvnd_send, "ra8_usb_pvnd_send", null);
    exportCompat(@import("usb_pvnd.zig").ra8_usb_pvnd_set_descriptors, "ra8_usb_pvnd_set_descriptors", null);
    // usb_xfer.zig
    exportCompat(@import("usb_xfer.zig").ra8_usb_queue_out, "ra8_usb_queue_out", null);
    exportCompat(@import("usb_xfer.zig").ra8_usb_read_setup_if_valid, "ra8_usb_read_setup_if_valid", null);
    exportCompat(@import("usb_xfer.zig").ra8_usb_read_setup_unconditional, "ra8_usb_read_setup_unconditional", null);
    // vin.zig
    exportCompat(@import("vin.zig").ra8_vin_attach_frame_handler, "ra8_vin_attach_frame_handler", null);
    exportCompat(@import("vin.zig").ra8_vin_attach_handler, "ra8_vin_attach_handler", null);
    exportCompat(@import("vin.zig").ra8_vin_capture_arm, "ra8_vin_capture_arm", null);
    exportCompat(@import("vin.zig").ra8_vin_capture_disarm, "ra8_vin_capture_disarm", null);
    exportCompat(@import("vin.zig").ra8_vin_capture_start, "ra8_vin_capture_start", null);
    exportCompat(@import("vin.zig").ra8_vin_capture_stop, "ra8_vin_capture_stop", null);
    exportCompat(@import("vin.zig").ra8_vin_clear_status, "ra8_vin_clear_status", null);
    exportCompat(@import("vin.zig").ra8_vin_deinit, "ra8_vin_deinit", null);
    exportCompat(@import("vin.zig").ra8_vin_dispatch, "ra8_vin_dispatch", null);
    exportCompat(@import("vin.zig").ra8_vin_enable_scaling, "ra8_vin_enable_scaling", null);
    exportCompat(@import("vin.zig").ra8_vin_enter_stop, "ra8_vin_enter_stop", null);
    exportCompat(@import("vin.zig").ra8_vin_exit_stop, "ra8_vin_exit_stop", null);
    exportCompat(@import("vin.zig").ra8_vin_get_active_buffer, "ra8_vin_get_active_buffer", null);
    exportCompat(@import("vin.zig").ra8_vin_get_line_count, "ra8_vin_get_line_count", null);
    exportCompat(@import("vin.zig").ra8_vin_get_module_status, "ra8_vin_get_module_status", null);
    exportCompat(@import("vin.zig").ra8_vin_get_status, "ra8_vin_get_status", null);
    exportCompat(@import("vin.zig").ra8_vin_init, "ra8_vin_init", null);
    exportCompat(@import("vin.zig").ra8_vin_lut_program, "ra8_vin_lut_program", null);
    exportCompat(@import("vin.zig").ra8_vin_reset, "ra8_vin_reset", null);
    exportCompat(@import("vin.zig").ra8_vin_set_csi_input, "ra8_vin_set_csi_input", null);
    exportCompat(@import("vin.zig").ra8_vin_set_data_mode, "ra8_vin_set_data_mode", null);
    exportCompat(@import("vin.zig").ra8_vin_set_dithering, "ra8_vin_set_dithering", null);
    exportCompat(@import("vin.zig").ra8_vin_set_field_detect, "ra8_vin_set_field_detect", null);
    exportCompat(@import("vin.zig").ra8_vin_set_framebuffers, "ra8_vin_set_framebuffers", null);
    exportCompat(@import("vin.zig").ra8_vin_set_interlace_mode, "ra8_vin_set_interlace_mode", null);
    exportCompat(@import("vin.zig").ra8_vin_set_interrupt_enable, "ra8_vin_set_interrupt_enable", null);
    exportCompat(@import("vin.zig").ra8_vin_set_preclip, "ra8_vin_set_preclip", null);
    exportCompat(@import("vin.zig").ra8_vin_set_rgb_to_yc, "ra8_vin_set_rgb_to_yc", null);
    exportCompat(@import("vin.zig").ra8_vin_set_scanline_compare, "ra8_vin_set_scanline_compare", null);
    exportCompat(@import("vin.zig").ra8_vin_set_uds_clip, "ra8_vin_set_uds_clip", null);
    exportCompat(@import("vin.zig").ra8_vin_set_uds_ctrl, "ra8_vin_set_uds_ctrl", null);
    exportCompat(@import("vin.zig").ra8_vin_set_uds_passband, "ra8_vin_set_uds_passband", null);
    exportCompat(@import("vin.zig").ra8_vin_set_uds_scale, "ra8_vin_set_uds_scale", null);
    exportCompat(@import("vin.zig").ra8_vin_set_uv_offset, "ra8_vin_set_uv_offset", null);
    exportCompat(@import("vin.zig").ra8_vin_set_window, "ra8_vin_set_window", null);
    exportCompat(@import("vin.zig").ra8_vin_set_yc_to_rgb, "ra8_vin_set_yc_to_rgb", null);
    exportCompat(@import("vin.zig").ra8_vin_set_yuv444_mode, "ra8_vin_set_yuv444_mode", null);
    // vreg.zig
    exportCompat(@import("vreg.zig").ra8_vreg_attach_handler, "ra8_vreg_attach_handler", null);
    exportCompat(@import("vreg.zig").ra8_vreg_clear_status, "ra8_vreg_clear_status", null);
    exportCompat(@import("vreg.zig").ra8_vreg_deinit, "ra8_vreg_deinit", null);
    exportCompat(@import("vreg.zig").ra8_vreg_dispatch, "ra8_vreg_dispatch", null);
    exportCompat(@import("vreg.zig").ra8_vreg_enter_standby, "ra8_vreg_enter_standby", null);
    exportCompat(@import("vreg.zig").ra8_vreg_enter_stop, "ra8_vreg_enter_stop", null);
    exportCompat(@import("vreg.zig").ra8_vreg_exit_standby, "ra8_vreg_exit_standby", null);
    exportCompat(@import("vreg.zig").ra8_vreg_exit_stop, "ra8_vreg_exit_stop", null);
    exportCompat(@import("vreg.zig").ra8_vreg_get_status, "ra8_vreg_get_status", null);
    exportCompat(@import("vreg.zig").ra8_vreg_init, "ra8_vreg_init", null);
    exportCompat(@import("vreg.zig").ra8_vreg_reset, "ra8_vreg_reset", null);
    exportCompat(@import("vreg.zig").ra8_vreg_set_fast_startup, "ra8_vreg_set_fast_startup", null);
    exportCompat(@import("vreg.zig").ra8_vreg_set_ldo_boost, "ra8_vreg_set_ldo_boost", null);
    exportCompat(@import("vreg.zig").ra8_vreg_set_lv_profile, "ra8_vreg_set_lv_profile", null);
    exportCompat(@import("vreg.zig").ra8_vreg_set_mode, "ra8_vreg_set_mode", null);
    exportCompat(@import("vreg.zig").ra8_vreg_set_ocp, "ra8_vreg_set_ocp", null);
    exportCompat(@import("vreg.zig").ra8_vreg_set_vccsel, "ra8_vreg_set_vccsel", null);
    // wdt_ctrl.zig
    exportCompat(@import("wdt_ctrl.zig").ra8_wdt_clear_status, "ra8_wdt_clear_status", null);
    exportCompat(@import("wdt_ctrl.zig").ra8_wdt_get_counter, "ra8_wdt_get_counter", null);
    exportCompat(@import("wdt_ctrl.zig").ra8_wdt_refresh_for, "ra8_wdt_refresh_for", null);
    // xspi_init.zig
    exportCompat(@import("xspi_init.zig").ra8_xspi_init, "ra8_xspi_init", null);
    // xspi_program.zig
    exportCompat(@import("xspi_program.zig").ra8_xspi_flash_erase_sector, "ra8_xspi_flash_erase_sector", null);
    exportCompat(@import("xspi_program.zig").ra8_xspi_flash_program, "ra8_xspi_flash_program", null);
    // xspi_read.zig
    exportCompat(@import("xspi_read.zig").ra8_xspi_flash_read, "ra8_xspi_flash_read", null);
}

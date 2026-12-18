//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/net/tests/*_test.zig`,
//! replacing C header imports (`translate_c`) with canonical `fw_core` /
//! `soc_ra8` / `host_common_compat` bindings and exact C-ABI declarations.

const common = @import("host_common_compat");
const soc = @import("soc_ra8");

// ---- Shared error codes, fake MMAP/MMIO/xSPI, MSTP -------------------------
pub const ra8_err_t = common.ra8_err_t;
pub const k_ra8_ok = common.k_ra8_ok;
pub const k_ra8_fail = common.k_ra8_fail;
pub const k_ra8_err_no_mem = common.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = common.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = common.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = common.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = common.k_ra8_err_not_supported;
pub const k_ra8_err_timeout = common.k_ra8_err_timeout;
pub const k_ra8_err_busy = common.k_ra8_err_busy;
pub const k_ra8_err_no_data = common.k_ra8_err_no_data;
pub const k_ra8_err_exists = common.k_ra8_err_exists;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_hw_init_failed = common.k_ra8_err_hw_init_failed;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_hw_error = common.k_ra8_err_hw_error;
pub const k_ra8_err_out_of_range = common.k_ra8_err_out_of_range;
pub const k_ra8_err_protocol_error = common.k_ra8_err_protocol_error;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;

pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_mmio_set_wait_hook = common.ra8_fake_mmio_set_wait_hook;
pub const ra8_fake_xspi_flash_install = common.ra8_fake_xspi_flash_install;
pub const ra8_fake_xspi_flash_set_busy_polls = common.ra8_fake_xspi_flash_set_busy_polls;

pub const ra8_mstp_t = common.ra8_mstp_t;
pub const ra8_mstp = common.ra8_mstp;
pub const r_mstp_regs_t = common.r_mstp_regs_t;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;

// ---- soc_ra8 register structs, constants, and MMIO accessors ---------------
pub const ra8_level_t = soc.common.ra8_level_t;
pub const k_ra8_level_low = soc.common.k_ra8_level_low;

pub const ra8_crc_poly_t = soc.crc.ra8_crc_poly_t;
pub const k_ra8_crc_poly_16_ccitt = soc.crc.k_ra8_crc_poly_16_ccitt;

pub const ra8_drw_writeformat_t = soc.drw.ra8_drw_writeformat_t;
pub const k_ra8_drw_off_color1 = soc.drw.k_ra8_drw_off_color1;
pub const k_ra8_drw_off_size = soc.drw.k_ra8_drw_off_size;
pub const k_ra8_drw_size_height_pos = soc.drw.k_ra8_drw_size_height_pos;
pub const k_ra8_drw_writefmt_rgb565 = soc.drw.k_ra8_drw_writefmt_rgb565;
pub const ra8_drw_reg32 = soc.drw.ra8_drw_reg32;

pub const ra8_elc_event_t = soc.elc.ra8_elc_event_t;
pub const k_ra8_elc_event_ulpt0_ulpti = soc.elc.k_ra8_elc_event_ulpt0_ulpti;

pub const ra8_glcdc_pixel_fmt_t = soc.glcdc.ra8_glcdc_pixel_fmt_t;

pub const k_ra8_lpm_lococr_off = soc.lpm.k_ra8_lpm_lococr_off;
pub const k_ra8_lpm_prcr_off = soc.lpm.k_ra8_lpm_prcr_off;
pub const k_ra8_lpm_prcr_prc1_msk = soc.lpm.k_ra8_lpm_prcr_prc1_msk;
pub const k_ra8_lpm_wupen1_off = soc.lpm.k_ra8_lpm_wupen1_off;
pub const k_ra8_lpm_wupen1_ulpt0u = soc.lpm.k_ra8_lpm_wupen1_ulpt0u;
pub const ra8_lpm_icu_reg32 = soc.lpm.ra8_lpm_icu_reg32;
pub const ra8_lpm_sysc_reg16 = soc.lpm.ra8_lpm_sysc_reg16;
pub const ra8_lpm_sysc_reg8 = soc.lpm.ra8_lpm_sysc_reg8;

pub const ra8_xspi_lio_mode_t = soc.ospi.ra8_xspi_lio_mode_t;
pub const k_ra8_xspi_lio_1s1s1s = soc.ospi.k_ra8_xspi_lio_1s1s1s;

pub const r_sci_regs_t = soc.sci.r_sci_regs_t;
pub const ra8_sci = soc.sci.ra8_sci;
pub const k_ra8_sci_csr_bit_rdrf = soc.sci.k_ra8_sci_csr_bit_rdrf;
pub const k_ra8_sci_csr_bit_tdre = soc.sci.k_ra8_sci_csr_bit_tdre;

pub const r_spi_regs_t = soc.spi.r_spi_regs_t;
pub const ra8_spi = soc.spi.ra8_spi;
pub const k_ra8_spsr_mask_sprf = soc.spi.k_ra8_spsr_mask_sprf;
pub const k_ra8_spsr_mask_sptef = soc.spi.k_ra8_spsr_mask_sptef;

pub const r_tsn_cal_regs_t = soc.tsn.r_tsn_cal_regs_t;
pub const r_tsn_ctrl_regs_t = soc.tsn.r_tsn_ctrl_regs_t;
pub const ra8_tsn = soc.tsn.ra8_tsn;
pub const k_ra8_tscr_mask_all = soc.tsn.k_ra8_tscr_mask_all;
pub const k_ra8_tscr_mask_tsen = soc.tsn.k_ra8_tscr_mask_tsen;
pub const k_ra8_tscr_mask_tsoe = soc.tsn.k_ra8_tscr_mask_tsoe;
pub const k_ra8_tsn_cal_base_addr = soc.tsn.k_ra8_tsn_cal_base_addr;

pub const r_ulpt_regs_t = soc.ulpt.r_ulpt_regs_t;
pub const ra8_ulpt = soc.ulpt.ra8_ulpt;

pub const r_wdt_regs_t = soc.wdt.r_wdt_regs_t;
pub const ra8_wdt = soc.wdt.ra8_wdt;
pub const k_ra8_wdt_refresh_b = soc.wdt.k_ra8_wdt_refresh_b;

// ---- RMAC register constants & types (soc.rmac) ----------------------------
pub const r_rmac_regs_t = soc.rmac.r_rmac_regs_t;
pub const ra8_rmac = soc.rmac.ra8_rmac;
pub const ra8_rmac_port_t = soc.rmac.ra8_rmac_port_t;
pub const ra8_rmac_pis_t = soc.rmac.ra8_rmac_pis_t;
pub const ra8_rmac_lsc_t = soc.rmac.ra8_rmac_lsc_t;
pub const ra8_rmac_duplex_t = soc.rmac.ra8_rmac_duplex_t;
pub const ra8_rmac_mrafc_t = soc.rmac.ra8_rmac_mrafc_t;
pub const ra8_rmac_pause_mode_t = soc.rmac.ra8_rmac_pause_mode_t;
pub const ra8_rmac_pfc_group_t = soc.rmac.ra8_rmac_pfc_group_t;

pub const k_ra8_rmac_port_0 = soc.rmac.k_ra8_rmac_port_0;
pub const k_ra8_rmac_port_1 = soc.rmac.k_ra8_rmac_port_1;
pub const k_ra8_rmac_port_count = soc.rmac.k_ra8_rmac_port_count;
pub const k_ra8_rmac_mac_byte_count = soc.rmac.k_ra8_rmac_mac_byte_count;
pub const k_ra8_rmac_duplex_full = soc.rmac.k_ra8_rmac_duplex_full;
pub const k_ra8_rmac_duplex_half = soc.rmac.k_ra8_rmac_duplex_half;
pub const k_ra8_rmac_lsc_1000mbit = soc.rmac.k_ra8_rmac_lsc_1000mbit;
pub const k_ra8_rmac_lsc_100mbit = soc.rmac.k_ra8_rmac_lsc_100mbit;
pub const k_ra8_rmac_lsc_10mbit = soc.rmac.k_ra8_rmac_lsc_10mbit;
pub const k_ra8_rmac_lsc_count = soc.rmac.k_ra8_rmac_lsc_count;
pub const k_ra8_rmac_pis_gmii = soc.rmac.k_ra8_rmac_pis_gmii;
pub const k_ra8_rmac_pis_mii = soc.rmac.k_ra8_rmac_pis_mii;
pub const k_ra8_rmac_mask_mpsm_data = soc.rmac.k_ra8_rmac_mask_mpsm_data;
pub const k_ra8_rmac_mask_mpsm_op = soc.rmac.k_ra8_rmac_mask_mpsm_op;
pub const k_ra8_rmac_mdio_op_c22_read = soc.rmac.k_ra8_rmac_mdio_op_c22_read;
pub const k_ra8_rmac_mdio_op_c22_write = soc.rmac.k_ra8_rmac_mdio_op_c22_write;
pub const k_ra8_rmac_meeec_lpitr = soc.rmac.k_ra8_rmac_meeec_lpitr;
pub const k_ra8_rmac_mlbc_lbme = soc.rmac.k_ra8_rmac_mlbc_lbme;
pub const k_ra8_rmac_mpim_pls = soc.rmac.k_ra8_rmac_mpim_pls;
pub const k_ra8_rmac_mpsm_psme = soc.rmac.k_ra8_rmac_mpsm_psme;
pub const k_ra8_rmac_mrafc_broadcast = soc.rmac.k_ra8_rmac_mrafc_broadcast;
pub const k_ra8_rmac_mrafc_perfect_unicast = soc.rmac.k_ra8_rmac_mrafc_perfect_unicast;
pub const k_ra8_rmac_mrafc_promiscuous = soc.rmac.k_ra8_rmac_mrafc_promiscuous;
pub const k_ra8_rmac_mrafc_unicast_match = soc.rmac.k_ra8_rmac_mrafc_unicast_match;
pub const k_ra8_rmac_mrgc_mpde = soc.rmac.k_ra8_rmac_mrgc_mpde;
pub const k_ra8_rmac_mtffc_dpad = soc.rmac.k_ra8_rmac_mtffc_dpad;
pub const k_ra8_rmac_mtffc_fcm = soc.rmac.k_ra8_rmac_mtffc_fcm;
pub const k_ra8_rmac_pause_mode_802_3x = soc.rmac.k_ra8_rmac_pause_mode_802_3x;
pub const k_ra8_rmac_pause_mode_pfc = soc.rmac.k_ra8_rmac_pause_mode_pfc;
pub const k_ra8_rmac_pfc_group_0 = soc.rmac.k_ra8_rmac_pfc_group_0;
pub const k_ra8_rmac_pfc_group_1 = soc.rmac.k_ra8_rmac_pfc_group_1;
pub const k_ra8_rmac_pfc_group_count = soc.rmac.k_ra8_rmac_pfc_group_count;
pub const k_ra8_rmac_pfc_rx_count = soc.rmac.k_ra8_rmac_pfc_rx_count;
pub const k_ra8_rmac_ptp_filter_count = soc.rmac.k_ra8_rmac_ptp_filter_count;
pub const k_ra8_rmac_shift_mpsm_pop = soc.rmac.k_ra8_rmac_shift_mpsm_pop;
pub const k_ra8_rmac_shift_mpsm_prd = soc.rmac.k_ra8_rmac_shift_mpsm_prd;

// ---- Layer 3 Switch --------------------------------------------------------
pub const ra8_layer3_switch_cfg_t = extern struct {
    port_count: u8 = 0,
    mtu_bytes: u16 = 0,
    promiscuous: u8 = 0,
};

pub const ra8_layer3_switch_route_t = extern struct {
    dst_ip: u32 = 0,
    mask: u32 = 0,
    egress_port: u8 = 0,
};

pub extern fn ra8_layer3_switch_open(cfg: ?*const ra8_layer3_switch_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_layer3_switch_route_add(route: ?*const ra8_layer3_switch_route_t) callconv(.c) ra8_err_t;
pub extern fn ra8_layer3_switch_route_delete(dst_ip: u32, mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_layer3_switch_status_get(out_open: ?*u8, out_promisc: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_layer3_switch_close() callconv(.c) ra8_err_t;

// ---- Network Provisioning --------------------------------------------------
pub const k_ra8_net_provision_ssid_bytes_max: u16 = 32;
pub const k_ra8_net_provision_psk_bytes_max: u16 = 64;
pub const k_ra8_net_provision_url_bytes_max: u16 = 511;
pub const k_ra8_net_provision_prefix_bytes: u16 = 8;
pub const k_ra8_net_provision_line_bytes_max: u16 = 1225;
pub const k_ra8_net_provision_timeout_ms: u16 = 30000;
pub const k_ra8_net_provision_timeout_ms_max: u16 = 60000;

pub const ra8_net_credentials_t = extern struct {
    ssid: [k_ra8_net_provision_ssid_bytes_max + 1]u8 = @splat(0),
    psk: [k_ra8_net_provision_psk_bytes_max + 1]u8 = @splat(0),
    url: [k_ra8_net_provision_url_bytes_max + 1]u8 = @splat(0),
    url_len: u16 = 0,
    ssid_len: u8 = 0,
    psk_len: u8 = 0,
};

pub const ra8_net_provision_uart_write_fn = ?*const fn ([*c]const u8, usize) callconv(.c) ra8_err_t;
pub const ra8_net_provision_uart_read_fn = ?*const fn ([*c]u8, usize, [*c]usize) callconv(.c) ra8_err_t;
pub const ra8_net_provision_wait_fn = ?*const fn (u32) callconv(.c) void;

pub const ra8_net_provision_uart_t = extern struct {
    write: ra8_net_provision_uart_write_fn = null,
    read: ra8_net_provision_uart_read_fn = null,
    wait_ms: ra8_net_provision_wait_fn = null,
};

pub extern const k_ra8_net_provision_ready_prompt: [29:0]u8;
pub extern fn ra8_net_provision_parse(line: [*c]const u8, line_length: usize, out: ?*ra8_net_credentials_t) callconv(.c) ra8_err_t;
pub extern fn ra8_net_provision_receive(uart: ?*const ra8_net_provision_uart_t, timeout_ms: u32, out: ?*ra8_net_credentials_t) callconv(.c) ra8_err_t;
pub extern fn ra8_net_provision_clear(credentials: ?*ra8_net_credentials_t) callconv(.c) void;

// ---- Net PAL & IO Netif ----------------------------------------------------
pub const k_ra8_net_pal_mac_addr_len: u16 = 6;
pub const k_ra8_net_pal_mtu: u16 = 1500;
pub const k_ra8_net_pal_frame_max: u16 = 1518;

pub const ra8_net_pal_link_state_t = u8;
pub const k_ra8_net_pal_link_down: ra8_net_pal_link_state_t = 0;
pub const k_ra8_net_pal_link_up: ra8_net_pal_link_state_t = 1;

pub const ra8_net_pal_mac_t = extern struct {
    bytes: [k_ra8_net_pal_mac_addr_len]u8 = @splat(0),
};

pub extern fn ra8_net_pal_init(mac: ?*const ra8_net_pal_mac_t) callconv(.c) ra8_err_t;
pub extern fn ra8_net_pal_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_net_pal_link_status(out_state: ?*ra8_net_pal_link_state_t) callconv(.c) ra8_err_t;
pub extern fn ra8_net_pal_send_frame(frame: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_net_pal_recv_frame(out_buf: [*c]u8, inout_len: ?*u16) callconv(.c) ra8_err_t;

pub const ra8_io_netif_t = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

// ---- HAL config structs & constants used by NSC tests ----------------------
pub const ra8_drw_config_t = extern struct {
    framebuffer_addr: usize = 0,
    pitch_px: u16 = 0,
    format: ra8_drw_writeformat_t = 0,
    enable_caches: bool = false,
    enable_buffered_writes: bool = false,
};

pub const ra8_drw_rect_t = extern struct {
    x: i16 = 0,
    y: i16 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    color_argb8888: u32 = 0,
};

pub const ra8_glcdc_timing_t = extern struct {
    h_active: u16 = 0,
    h_front: u16 = 0,
    h_back: u16 = 0,
    h_sync: u16 = 0,
    v_active: u16 = 0,
    v_front: u16 = 0,
    v_back: u16 = 0,
    v_sync: u16 = 0,
};

pub const ra8_glcdc_config_t = extern struct {
    framebuffer_addr: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    format: ra8_glcdc_pixel_fmt_t = 0,
    timing: ra8_glcdc_timing_t = .{},
};

pub const ra8_gpt_mode_t = u8;
pub const k_ra8_gpt_mode_saw_pwm: ra8_gpt_mode_t = 0;

pub const ra8_gpt_prescaler_t = u8;
pub const k_ra8_gpt_ps_div_1: ra8_gpt_prescaler_t = 0;
pub const k_ra8_gpt_ps_div_4: ra8_gpt_prescaler_t = 1;

pub const ra8_gpt_cfg_t = extern struct {
    mode: ra8_gpt_mode_t = 0,
    prescaler: ra8_gpt_prescaler_t = 0,
    period: u32 = 0,
    duty_a: u32 = 0,
    duty_b: u32 = 0,
    auto_start: bool = false,
};

pub const ra8_i3c_mode_t = u8;
pub const k_ra8_i3c_mode_native: ra8_i3c_mode_t = 0;
pub const k_ra8_i3c_mode_i2c: ra8_i3c_mode_t = 1;

pub const ra8_i3c_cfg_t = extern struct {
    mode: ra8_i3c_mode_t = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const k_ra8_isr_slot_none: u16 = 0xFFFF;
pub extern fn ra8_isr_init() callconv(.c) ra8_err_t;
pub extern fn ra8_isr_lookup_slot(event: ra8_elc_event_t, out_slot: ?*u16) callconv(.c) ra8_err_t;

pub extern fn ra8_ipc_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ipc_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_ipc_uninstall_isr(unit: u8) callconv(.c) ra8_err_t;

pub const ra8_lpm_clock_t = u8;
pub const k_ra8_lpm_clock_moco: ra8_lpm_clock_t = 0;
pub const k_ra8_lpm_clock_hoco: ra8_lpm_clock_t = 1;
pub const k_ra8_lpm_clock_loco: ra8_lpm_clock_t = 2;
pub const k_ra8_lpm_clock_main: ra8_lpm_clock_t = 3;
pub const k_ra8_lpm_clock_sub: ra8_lpm_clock_t = 4;
pub const k_ra8_lpm_clock_count: ra8_lpm_clock_t = 5;
pub extern fn ra8_lpm_get_clock_stop(clock: ra8_lpm_clock_t, stop: ?*bool) callconv(.c) ra8_err_t;

pub const ra8_sci_parity_t = u8;
pub const k_ra8_sci_parity_none: ra8_sci_parity_t = 0;
pub const ra8_sci_stop_bits_t = u8;
pub const k_ra8_sci_stop_1: ra8_sci_stop_bits_t = 0;
pub const ra8_sci_data_bits_t = u8;
pub const k_ra8_sci_data_8: ra8_sci_data_bits_t = 8;

pub const ra8_sci_cfg_t = extern struct {
    baud: u32 = 0,
    data_bits: ra8_sci_data_bits_t = 0,
    parity: ra8_sci_parity_t = 0,
    stop_bits: ra8_sci_stop_bits_t = 0,
    pclk_hz: u32 = 0,
};

pub const ra8_spi_mode_t = u8;
pub const k_ra8_spi_mode_0: ra8_spi_mode_t = 0;
pub const ra8_spi_bit_width_t = u8;
pub const k_ra8_spi_width_8: ra8_spi_bit_width_t = 7;
pub const k_ra8_spi_width_16: ra8_spi_bit_width_t = 15;
pub const k_ra8_spi_width_32: ra8_spi_bit_width_t = 31;

pub const ra8_spi_cfg_t = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: ra8_spi_mode_t = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub const ra8_usb_speed_t = u8;
pub const k_ra8_usb_speed_fs: ra8_usb_speed_t = 0;
pub const k_ra8_usb_speed_hs: ra8_usb_speed_t = 1;

pub extern fn ra8_xspi_init(instance: u8, mode: ra8_xspi_lio_mode_t) callconv(.c) ra8_err_t;

pub const fw_ota_bank_t = u8;
pub const k_ra8_ota_bank_a: fw_ota_bank_t = 0;
pub const k_ra8_ota_bank_b: fw_ota_bank_t = 1;
pub extern fn fw_ota_commit_reset() callconv(.c) ra8_err_t;

// ---- NSC (ra8_nsc*.h) ------------------------------------------------------
pub const k_ra8_nsc_xspi_max_read: u32 = 4096;
pub const k_ra8_nsc_eth_frame_max: u32 = 1518;
pub const k_ra8_nsc_log_msg_max_len: u32 = 128;

pub const ra8_nsc_backlight_caps_t = extern struct {
    min_pct: u8 = 0,
    max_pct: u8 = 0,
    supports_pwm: bool = false,
};

pub const ra8_nsc_touch_cfg_t = extern struct {
    max_points: u8 = 0,
    irq_pin: u8 = 0,
};

pub const ra8_nsc_touch_point_t = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    track_id: u8 = 0,
    pressure: u8 = 0,
};

pub inline fn ra8_nsc_spi_ch_bw(channel: u8, bit_width: ra8_spi_bit_width_t) u32 {
    return (@as(u32, channel) & 0xFF) | (@as(u32, bit_width) << 8);
}

pub extern fn ra8_nsc_xspi_read(flash_off: u32, ns_dst: [*c]u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_xspi_status(instance: u8, out_mask: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_eth_send(ns_frame: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_eth_recv(ns_buf: [*c]u8, inout_len: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_eth_bind(netif: ?*const ra8_io_netif_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_log_emit(tag: [*c]const u8, message: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_periph_init() callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_wdt_start() callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_wdt_refresh() callconv(.c) void;
pub extern fn ra8_nsc_ota_commit(target_bank: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_flash_bank_config(raw_value: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_backlight_init(initial_on: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_backlight_set(on: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_backlight_set_brightness(percent: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_backlight_get_caps(out_caps: ?*ra8_nsc_backlight_caps_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_sw_init(sw_id: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_sw_read(sw_id: u8, out_pressed: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_lcd_panel_reset_init(high: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_lcd_panel_reset_write(high: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_board_touch_open(cfg: ?*const ra8_nsc_touch_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_touch_read(out_points: [*c]ra8_nsc_touch_point_t, max_count: u8, out_got_count: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_lpm_idle_prepare() callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_lpm_standby_ms(period_ms: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_lpm_idle_disarm() callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_lpm_get_wake_count(out_count: ?*u32) callconv(.c) ra8_err_t;

pub extern fn ra8_nsc_sci_init(channel: u8, cfg: ?*const ra8_sci_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_sci_putc(channel: u8, byte: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_sci_getc(channel: u8, out_byte: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_iic_init(channel: u8, cfg: ?*const ra8_i3c_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_iic_write(channel: u8, target_7b: u8, data: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_iic_read(channel: u8, target_7b: u8, out_buf: [*c]u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_spi_init(channel: u8, cfg: ?*const ra8_spi_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_spi_write(channel: u8, tx: ?*const anyopaque, len: u32, bit_width: ra8_spi_bit_width_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_spi_read(channel: u8, rx: ?*anyopaque, len: u32, bit_width: ra8_spi_bit_width_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_spi_write_read(ch_bw: u32, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_usb_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_usb_attach(speed: ra8_usb_speed_t, attached: bool) callconv(.c) ra8_err_t;

pub extern fn ra8_nsc_drw_init(cfg: ?*const ra8_drw_config_t, height_px: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_drw_fill_rect(rect: ?*const ra8_drw_rect_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_drw_deinit() callconv(.c) ra8_err_t;

pub extern fn ra8_nsc_dualcore_start_m33(cpu1_mram_base: usize, cpu1_stack_top: usize) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_dualcore_park_m85(max_wake_iters: u32, out_woken: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_dualcore_notify_cpu1() callconv(.c) ra8_err_t;

pub extern fn ra8_nsc_gpt_init(channel: u8, cfg: ?*const ra8_gpt_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_gpt_read(channel: u8, out: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_adc_init() callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_adc_read_channel(channel: u8, out_raw: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_dac_b_init() callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_dac_b_write(channel: u8, value: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_acmphs_init() callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_acmphs_read_output(channel: u8, out: ?*ra8_level_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_crc_init(poly: ra8_crc_poly_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_crc_compute(data: [*c]const u8, len: u32, out_crc: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_glcdc_init(cfg: ?*const ra8_glcdc_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_glcdc_set_background_color(argb: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_glcdc_start(enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_glcdc_layer1_show(fb_addr: usize) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_glcdc_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_sdramc_init() callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_pdm_init() callconv(.c) ra8_err_t;
pub extern fn ra8_nsc_eth_init() callconv(.c) ra8_err_t;

// ---- RMAC driver API (`ra8_rmac.h`) ----------------------------------------
pub const ra8_rmac_config_t = extern struct {
    rx_filter: ra8_rmac_mrafc_t = 0,
    err_irq_enable: u32 = 0,
    mon0_irq_enable: u32 = 0,
    mon1_irq_enable: u32 = 0,
    mon2_irq_enable: u32 = 0,
    phy_interface: ra8_rmac_pis_t = 0,
    link_speed: ra8_rmac_lsc_t = 0,
    duplex: ra8_rmac_duplex_t = 0,
    eswclk_hz: u32 = 0,
    mdc_hz: u32 = 0,
};

pub const ra8_rmac_phy_speed_t = u8;
pub const k_ra8_rmac_phy_speed_unknown: ra8_rmac_phy_speed_t = 0;
pub const k_ra8_rmac_phy_speed_10_hd: ra8_rmac_phy_speed_t = 1;
pub const k_ra8_rmac_phy_speed_10_fd: ra8_rmac_phy_speed_t = 2;
pub const k_ra8_rmac_phy_speed_100_hd: ra8_rmac_phy_speed_t = 3;
pub const k_ra8_rmac_phy_speed_100_fd: ra8_rmac_phy_speed_t = 4;
pub const k_ra8_rmac_phy_speed_count: ra8_rmac_phy_speed_t = 5;

pub const ra8_rmac_phy_link_t = extern struct {
    up: bool = false,
    speed: ra8_rmac_phy_speed_t = 0,
};

pub const ra8_rmac_phy_advert_t = u16;
pub const k_ra8_rmac_phy_advert_10_hd: ra8_rmac_phy_advert_t = 0x0020;
pub const k_ra8_rmac_phy_advert_10_fd: ra8_rmac_phy_advert_t = 0x0040;
pub const k_ra8_rmac_phy_advert_100_hd: ra8_rmac_phy_advert_t = 0x0080;
pub const k_ra8_rmac_phy_advert_100_fd: ra8_rmac_phy_advert_t = 0x0100;
pub const k_ra8_rmac_phy_advert_pause: ra8_rmac_phy_advert_t = 0x0400;

pub const ra8_rmac_status_t = extern struct {
    err_status: u32 = 0,
    mon_status: [3]u32 = @splat(0),
    phy_monitor: u32 = 0,
    mrmac0: u32 = 0,
    mrmac1: u32 = 0,
};

pub const ra8_rmac_stats_t = extern struct {
    pause_tx_manual: u32 = 0,
    pause_tx_auto: u32 = 0,
    pause_rx: u32 = 0,
    false_carrier: u32 = 0,
    eee_count: u32 = 0,
    pfc_tx_manual: [k_ra8_rmac_pfc_group_count]u32 = @splat(0),
    pfc_tx_auto: [k_ra8_rmac_pfc_group_count]u32 = @splat(0),
    pfc_rx: [k_ra8_rmac_pfc_rx_count]u32 = @splat(0),
    rx_overflow: u32 = 0,
    rx_hdr_crc_err: u32 = 0,
    rx_good_e: u32 = 0,
    rx_good_p: u32 = 0,
    rx_broadcast: u32 = 0,
    rx_multicast: u32 = 0,
    rx_unicast: u32 = 0,
    rx_phy_err: u32 = 0,
    rx_nibble_err: u32 = 0,
    rx_fcs_err: u32 = 0,
    rx_final_frag_miss: u32 = 0,
    rx_c_frag_err: u32 = 0,
    rx_frag_count_err: u32 = 0,
    rx_filter_rejected: u32 = 0,
    rx_total: u32 = 0,
    rx_good_undersize: u32 = 0,
    rx_bad_undersize: u32 = 0,
    rx_good_oversize: u32 = 0,
    rx_bad_oversize: u32 = 0,
    rx_bytes_e_upper: u32 = 0,
    rx_bytes_e_lower: u32 = 0,
    rx_bytes_p_upper: u32 = 0,
    rx_bytes_p_lower: u32 = 0,
    tx_good_e: u32 = 0,
    tx_good_p: u32 = 0,
    tx_broadcast: u32 = 0,
    tx_multicast: u32 = 0,
    tx_unicast: u32 = 0,
    tx_error: u32 = 0,
    tx_bytes_e_upper: u32 = 0,
    tx_bytes_e_lower: u32 = 0,
    tx_bytes_p_upper: u32 = 0,
    tx_bytes_p_lower: u32 = 0,
};

pub const ra8_rmac_event_fn_t = ?*const fn (?*anyopaque, ra8_rmac_port_t, u32, u32, u32, u32) callconv(.c) void;

pub extern fn ra8_rmac_init(port: ra8_rmac_port_t, cfg: ?*const ra8_rmac_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_deinit(port: ra8_rmac_port_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_enter_stop(port: ra8_rmac_port_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_exit_stop(port: ra8_rmac_port_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_set_mac_address(port: ra8_rmac_port_t, mac: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_set_rx_filter(port: ra8_rmac_port_t, filter: ra8_rmac_mrafc_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_set_ptp_filter(port: ra8_rmac_port_t, index: u8, byte_offset: u8, value: u8, tef0: bool, tef1: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_set_frame_size(port: ra8_rmac_port_t, is_pframe: bool, min_size: u16, max_size: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_set_vlan_framing(port: ra8_rmac_port_t, disable_pad: bool, use_mcrc: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_set_pause_frame(port: ra8_rmac_port_t, mode: ra8_rmac_pause_mode_t, pause_time: u16, retry_time: u8, retry_level: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_set_pfc_group(port: ra8_rmac_port_t, group: ra8_rmac_pfc_group_t, pcp_mask: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_set_lpi(port: ra8_rmac_port_t, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_set_magic_packet(port: ra8_rmac_port_t, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_set_loopback(port: ra8_rmac_port_t, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_set_link(port: ra8_rmac_port_t, iface: ra8_rmac_pis_t, speed: ra8_rmac_lsc_t, duplex: ra8_rmac_duplex_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_mdio_c22_read(port: ra8_rmac_port_t, phy_addr: u8, reg_addr: u8, out_value: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_mdio_c22_write(port: ra8_rmac_port_t, phy_addr: u8, reg_addr: u8, value: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_mdio_c45_read(port: ra8_rmac_port_t, phy_addr: u8, dev_addr: u8, reg_addr: u16, out_value: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_mdio_c45_write(port: ra8_rmac_port_t, phy_addr: u8, dev_addr: u8, reg_addr: u16, value: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_get_status(port: ra8_rmac_port_t, out: ?*ra8_rmac_status_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_clear_status(port: ra8_rmac_port_t, err_mask: u32, mon0_mask: u32, mon1_mask: u32, mon2_mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_read_stats(port: ra8_rmac_port_t, out: ?*ra8_rmac_stats_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_attach_handler(port: ra8_rmac_port_t, cb: ra8_rmac_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_dispatch(port: ra8_rmac_port_t) callconv(.c) void;
pub extern fn ra8_rmac_phy_reset(port: ra8_rmac_port_t, phy_addr: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_phy_set_advertise(port: ra8_rmac_port_t, phy_addr: u8, capabilities: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_phy_auto_neg_start(port: ra8_rmac_port_t, phy_addr: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_phy_auto_neg_wait(port: ra8_rmac_port_t, phy_addr: u8, timeout_ms: u32, out_link: ?*ra8_rmac_phy_link_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_phy_link_status(port: ra8_rmac_port_t, phy_addr: u8, out_link: ?*ra8_rmac_phy_link_t) callconv(.c) ra8_err_t;

// ---- Standalone RMAC PHY API (`ra8_rmac_phy.h`, distinct `ra8_rmac_phy_link_t`) ----
pub const rmac_phy = struct {
    const Self = @This();
    pub const ra8_err_t = common.ra8_err_t;
    pub const k_ra8_ok = common.k_ra8_ok;
    pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
    pub const k_ra8_err_invalid_state = common.k_ra8_err_invalid_state;
    pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
    pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
    pub const k_ra8_err_hw_error = common.k_ra8_err_hw_error;
    pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;
    pub const k_ra8_err_not_supported = common.k_ra8_err_not_supported;
    pub const k_ra8_err_exists = common.k_ra8_err_exists;
    pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;

    pub const ra8_rmac_phy_lsi_t = u8;
    pub const k_ra8_rmac_phy_lsi_default: Self.ra8_rmac_phy_lsi_t = 0;
    pub const k_ra8_rmac_phy_lsi_ksz8091rnb: Self.ra8_rmac_phy_lsi_t = 1;
    pub const k_ra8_rmac_phy_lsi_ksz8041: Self.ra8_rmac_phy_lsi_t = 2;
    pub const k_ra8_rmac_phy_lsi_dp83620: Self.ra8_rmac_phy_lsi_t = 3;
    pub const k_ra8_rmac_phy_lsi_ics1894: Self.ra8_rmac_phy_lsi_t = 4;
    pub const k_ra8_rmac_phy_lsi_gpy111: Self.ra8_rmac_phy_lsi_t = 5;
    pub const k_ra8_rmac_phy_lsi_vsc8541: Self.ra8_rmac_phy_lsi_t = 6;
    pub const k_ra8_rmac_phy_lsi_custom: Self.ra8_rmac_phy_lsi_t = 7;
    pub const k_ra8_rmac_phy_lsi_count: Self.ra8_rmac_phy_lsi_t = 8;

    pub const ra8_rmac_phy_speed_t = u8;
    pub const k_ra8_rmac_phy_speed_no_link: Self.ra8_rmac_phy_speed_t = 0;
    pub const k_ra8_rmac_phy_speed_10h: Self.ra8_rmac_phy_speed_t = 1;
    pub const k_ra8_rmac_phy_speed_10f: Self.ra8_rmac_phy_speed_t = 2;
    pub const k_ra8_rmac_phy_speed_100h: Self.ra8_rmac_phy_speed_t = 3;
    pub const k_ra8_rmac_phy_speed_100f: Self.ra8_rmac_phy_speed_t = 4;
    pub const k_ra8_rmac_phy_speed_1000h: Self.ra8_rmac_phy_speed_t = 5;
    pub const k_ra8_rmac_phy_speed_1000f: Self.ra8_rmac_phy_speed_t = 6;

    pub const ra8_rmac_phy_io_t = extern struct {
        read: ?*const fn (?*anyopaque, u8, u8, [*c]u16) callconv(.c) Self.ra8_err_t = null,
        write: ?*const fn (?*anyopaque, u8, u8, u16) callconv(.c) Self.ra8_err_t = null,
        ctx: ?*anyopaque = null,
    };

    pub const ra8_rmac_phy_link_t = extern struct {
        link_up: u8 = 0,
        auto_neg_done: u8 = 0,
        speed: Self.ra8_rmac_phy_speed_t = 0,
        bmsr: u16 = 0,
        partner_ability: u16 = 0,
    };

    pub const ra8_rmac_phy_cfg_t = extern struct {
        io: Self.ra8_rmac_phy_io_t = .{},
        lsi_type: Self.ra8_rmac_phy_lsi_t = 0,
        phy_address: u8 = 0,
        reset_poll_max: u16 = 0,
        local_advertise: u16 = 0,
        gbit_advertise: u16 = 0,
    };

    pub extern fn ra8_rmac_phy_open(cfg: ?*const Self.ra8_rmac_phy_cfg_t) callconv(.c) Self.ra8_err_t;
    pub extern fn ra8_rmac_phy_close() callconv(.c) Self.ra8_err_t;
    pub extern fn ra8_rmac_phy_mdio_read(reg_addr: u8, out_data: ?*u16) callconv(.c) Self.ra8_err_t;
    pub extern fn ra8_rmac_phy_mdio_write(reg_addr: u8, data: u16) callconv(.c) Self.ra8_err_t;
    pub extern fn ra8_rmac_phy_auto_negotiate_start() callconv(.c) Self.ra8_err_t;
    pub extern fn ra8_rmac_phy_link_status_get(out: ?*Self.ra8_rmac_phy_link_t) callconv(.c) Self.ra8_err_t;
    pub extern fn ra8_rmac_phy_lsi_get(out: ?*Self.ra8_rmac_phy_lsi_t) callconv(.c) Self.ra8_err_t;
};

// ---- TSN (`ra8_tsn.h`) -----------------------------------------------------
pub const ra8_tsn_cal_temp_t = i16;
pub const k_ra8_tsn_cal_temp_high_125: ra8_tsn_cal_temp_t = 125;
pub const k_ra8_tsn_cal_temp_high_105: ra8_tsn_cal_temp_t = 105;
pub const k_ra8_tsn_cal_temp_low_n40: ra8_tsn_cal_temp_t = -40;

pub const ra8_tsn_config_t = extern struct {
    high_ref_degc: ra8_tsn_cal_temp_t = 0,
    low_ref_degc: ra8_tsn_cal_temp_t = 0,
    stab_us: u16 = 0,
};

pub extern fn ra8_tsn_init(cfg: ?*const ra8_tsn_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_read_raw(raw: u16, out_code: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_convert_to_milli_c(raw_code: u16, out_milli_c: ?*i32) callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_get_status(out_tscr: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_clear_status() callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_tsn_exit_stop() callconv(.c) ra8_err_t;

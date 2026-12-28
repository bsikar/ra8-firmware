//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/net/tests/*.zig`,
//! replacing C header imports (`translate_c`) with canonical `fw_core` /
//! `ra8_regs` / `host_common_api` bindings and exact C-ABI declarations.

const common = @import("host_common_api");
const ra8_net_pal = @import("ra8_net_pal");
const fw_secure_app = @import("fw_secure_app");
const soc = @import("ra8_regs");

// ---- Shared error codes, fake MMAP/MMIO/xSPI, MSTP -------------------------
pub const Ra8Err = common.Ra8Err;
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

pub const Ra8Mstp = common.Ra8Mstp;
pub const ra8_mstp = common.ra8_mstp;
pub const RMstpRegs = common.RMstpRegs;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;

// ---- ra8_regs register structs, constants, and MMIO accessors ---------------
pub const Ra8Level = soc.common.ra8_level_t;
pub const k_ra8_level_low = soc.common.k_ra8_level_low;

pub const Ra8CrcPoly = soc.crc.ra8_crc_poly_t;
pub const k_ra8_crc_poly_16_ccitt = soc.crc.k_ra8_crc_poly_16_ccitt;

pub const Ra8DrwWriteformat = soc.drw.ra8_drw_writeformat_t;
pub const k_ra8_drw_off_color1 = soc.drw.k_ra8_drw_off_color1;
pub const k_ra8_drw_off_size = soc.drw.k_ra8_drw_off_size;
pub const k_ra8_drw_size_height_pos = soc.drw.k_ra8_drw_size_height_pos;
pub const k_ra8_drw_writefmt_rgb565 = soc.drw.k_ra8_drw_writefmt_rgb565;
pub const ra8_drw_reg32 = soc.drw.ra8_drw_reg32;

pub const Ra8ElcEvent = soc.elc.ra8_elc_event_t;
pub const k_ra8_elc_event_ulpt0_ulpti = soc.elc.k_ra8_elc_event_ulpt0_ulpti;

pub const Ra8GlcdcPixelFmt = soc.glcdc.ra8_glcdc_pixel_fmt_t;

pub const k_ra8_lpm_lococr_off = soc.lpm.k_ra8_lpm_lococr_off;
pub const k_ra8_lpm_prcr_off = soc.lpm.k_ra8_lpm_prcr_off;
pub const k_ra8_lpm_prcr_prc1_msk = soc.lpm.k_ra8_lpm_prcr_prc1_msk;
pub const k_ra8_lpm_wupen1_off = soc.lpm.k_ra8_lpm_wupen1_off;
pub const k_ra8_lpm_wupen1_ulpt0u = soc.lpm.k_ra8_lpm_wupen1_ulpt0u;
pub const ra8_lpm_icu_reg32 = soc.lpm.ra8_lpm_icu_reg32;
pub const ra8_lpm_sysc_reg16 = soc.lpm.ra8_lpm_sysc_reg16;
pub const ra8_lpm_sysc_reg8 = soc.lpm.ra8_lpm_sysc_reg8;

pub const Ra8XspiLioMode = soc.ospi.ra8_xspi_lio_mode_t;
pub const k_ra8_xspi_lio_1s1s1s = soc.ospi.k_ra8_xspi_lio_1s1s1s;

pub const RSciRegs = soc.sci.r_sci_regs_t;
pub const ra8_sci = soc.sci.ra8_sci;
pub const k_ra8_sci_csr_bit_rdrf = soc.sci.k_ra8_sci_csr_bit_rdrf;
pub const k_ra8_sci_csr_bit_tdre = soc.sci.k_ra8_sci_csr_bit_tdre;

pub const RSpiRegs = soc.spi.r_spi_regs_t;
pub const ra8_spi = soc.spi.ra8_spi;
pub const k_ra8_spsr_mask_sprf = soc.spi.k_ra8_spsr_mask_sprf;
pub const k_ra8_spsr_mask_sptef = soc.spi.k_ra8_spsr_mask_sptef;

pub const RTsnCalRegs = soc.tsn.r_tsn_cal_regs_t;
pub const RTsnCtrlRegs = soc.tsn.r_tsn_ctrl_regs_t;
pub const ra8_tsn = soc.tsn.ra8_tsn;
pub const k_ra8_tscr_mask_all = soc.tsn.k_ra8_tscr_mask_all;
pub const k_ra8_tscr_mask_tsen = soc.tsn.k_ra8_tscr_mask_tsen;
pub const k_ra8_tscr_mask_tsoe = soc.tsn.k_ra8_tscr_mask_tsoe;
pub const k_ra8_tsn_cal_base_addr = soc.tsn.k_ra8_tsn_cal_base_addr;

pub const RUlptRegs = soc.ulpt.r_ulpt_regs_t;
pub const ra8_ulpt = soc.ulpt.ra8_ulpt;

pub const RWdtRegs = soc.wdt.r_wdt_regs_t;
pub const ra8_wdt = soc.wdt.ra8_wdt;
pub const k_ra8_wdt_refresh_b = soc.wdt.k_ra8_wdt_refresh_b;

// ---- RMAC register constants & types (soc.rmac) ----------------------------
pub const RRmacRegs = soc.rmac.r_rmac_regs_t;
pub const ra8_rmac = soc.rmac.ra8_rmac;
pub const Ra8RmacPort = soc.rmac.ra8_rmac_port_t;
pub const Ra8RmacPis = soc.rmac.ra8_rmac_pis_t;
pub const Ra8RmacLsc = soc.rmac.ra8_rmac_lsc_t;
pub const Ra8RmacDuplex = soc.rmac.ra8_rmac_duplex_t;
pub const Ra8RmacMrafc = soc.rmac.ra8_rmac_mrafc_t;
pub const Ra8RmacPauseMode = soc.rmac.ra8_rmac_pause_mode_t;
pub const Ra8RmacPfcGroup = soc.rmac.ra8_rmac_pfc_group_t;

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
pub const Ra8Layer3SwitchCfg = extern struct {
    port_count: u8 = 0,
    mtu_bytes: u16 = 0,
    promiscuous: u8 = 0,
};

pub const Ra8Layer3SwitchRoute = extern struct {
    dst_ip: u32 = 0,
    mask: u32 = 0,
    egress_port: u8 = 0,
};

pub extern fn ra8_layer3_switch_open(cfg: ?*const Ra8Layer3SwitchCfg) callconv(.c) Ra8Err;
pub extern fn ra8_layer3_switch_route_add(route: ?*const Ra8Layer3SwitchRoute) callconv(.c) Ra8Err;
pub extern fn ra8_layer3_switch_route_delete(dst_ip: u32, mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_layer3_switch_status_get(out_open: ?*u8, out_promisc: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_layer3_switch_close() callconv(.c) Ra8Err;

// ---- Network Provisioning --------------------------------------------------
pub const k_ra8_net_provision_ssid_bytes_max: u16 = 32;
pub const k_ra8_net_provision_psk_bytes_max: u16 = 64;
pub const k_ra8_net_provision_url_bytes_max: u16 = 511;
pub const k_ra8_net_provision_prefix_bytes: u16 = 8;
pub const k_ra8_net_provision_line_bytes_max: u16 = 1225;
pub const k_ra8_net_provision_timeout_ms: u16 = 30000;
pub const k_ra8_net_provision_timeout_ms_max: u16 = 60000;

pub const Ra8NetCredentials = extern struct {
    ssid: [k_ra8_net_provision_ssid_bytes_max + 1]u8 = @splat(0),
    psk: [k_ra8_net_provision_psk_bytes_max + 1]u8 = @splat(0),
    url: [k_ra8_net_provision_url_bytes_max + 1]u8 = @splat(0),
    url_len: u16 = 0,
    ssid_len: u8 = 0,
    psk_len: u8 = 0,
};

pub const ra8_net_provision_uart_write_fn = ?*const fn (?[*]const u8, usize) callconv(.c) Ra8Err;
pub const ra8_net_provision_uart_read_fn = ?*const fn (?[*]u8, usize, ?*usize) callconv(.c) Ra8Err;
pub const ra8_net_provision_wait_fn = ?*const fn (u32) callconv(.c) void;

pub const Ra8NetProvisionUart = extern struct {
    write: ra8_net_provision_uart_write_fn = null,
    read: ra8_net_provision_uart_read_fn = null,
    wait_ms: ra8_net_provision_wait_fn = null,
};

pub extern const k_ra8_net_provision_ready_prompt: [29:0]u8;
pub extern fn ra8_net_provision_parse(line: ?[*]const u8, line_length: usize, out: ?*Ra8NetCredentials) callconv(.c) Ra8Err;
pub extern fn ra8_net_provision_receive(uart: ?*const Ra8NetProvisionUart, timeout_ms: u32, out: ?*Ra8NetCredentials) callconv(.c) Ra8Err;
pub extern fn ra8_net_provision_clear(credentials: ?*Ra8NetCredentials) callconv(.c) void;

// ---- Net PAL & IO Netif ----------------------------------------------------
pub const k_ra8_net_pal_mac_addr_len: u16 = 6;
pub const k_ra8_net_pal_mtu: u16 = 1500;
pub const k_ra8_net_pal_frame_max: u16 = 1518;

pub const Ra8NetPalLinkState = u8;
pub const k_ra8_net_pal_link_down: Ra8NetPalLinkState = 0;
pub const k_ra8_net_pal_link_up: Ra8NetPalLinkState = 1;

pub const Ra8NetPalMac = extern struct {
    bytes: [k_ra8_net_pal_mac_addr_len]u8 = @splat(0),
};

pub fn ra8_net_pal_init(mac: ?*const Ra8NetPalMac) Ra8Err {
    return ra8_net_pal.init(@ptrCast(mac));
}
pub fn ra8_net_pal_deinit() Ra8Err {
    return ra8_net_pal.deinit();
}
pub fn ra8_net_pal_link_status(out_state: ?*Ra8NetPalLinkState) Ra8Err {
    const out = out_state orelse return ra8_net_pal.linkStatus(null);
    return ra8_net_pal.abi.ra8_net_pal_link_status(out);
}
pub fn ra8_net_pal_send_frame(frame: ?[*]const u8, len: u16) Ra8Err {
    return ra8_net_pal.sendFrame(frame, len);
}
pub fn ra8_net_pal_recv_frame(out_buf: ?[*]u8, inout_len: ?*u16) Ra8Err {
    return ra8_net_pal.recvFrame(out_buf, inout_len);
}

pub const Ra8IoNetif = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

// ---- HAL config structs & constants used by NSC tests ----------------------
pub const Ra8DrwConfig = extern struct {
    framebuffer_addr: usize = 0,
    pitch_px: u16 = 0,
    format: Ra8DrwWriteformat = 0,
    enable_caches: bool = false,
    enable_buffered_writes: bool = false,
};

pub const Ra8DrwRect = extern struct {
    x: i16 = 0,
    y: i16 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    color_argb8888: u32 = 0,
};

pub const Ra8GlcdcTiming = extern struct {
    h_active: u16 = 0,
    h_front: u16 = 0,
    h_back: u16 = 0,
    h_sync: u16 = 0,
    v_active: u16 = 0,
    v_front: u16 = 0,
    v_back: u16 = 0,
    v_sync: u16 = 0,
};

pub const Ra8GlcdcConfig = extern struct {
    framebuffer_addr: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    format: Ra8GlcdcPixelFmt = 0,
    timing: Ra8GlcdcTiming = .{},
};

pub const Ra8GptMode = u8;
pub const k_ra8_gpt_mode_saw_pwm: Ra8GptMode = 0;

pub const Ra8GptPrescaler = u8;
pub const k_ra8_gpt_ps_div_1: Ra8GptPrescaler = 0;
pub const k_ra8_gpt_ps_div_4: Ra8GptPrescaler = 1;

pub const Ra8GptCfg = extern struct {
    mode: Ra8GptMode = 0,
    prescaler: Ra8GptPrescaler = 0,
    period: u32 = 0,
    duty_a: u32 = 0,
    duty_b: u32 = 0,
    auto_start: bool = false,
};

pub const Ra8I3cMode = u8;
pub const k_ra8_i3c_mode_native: Ra8I3cMode = 0;
pub const k_ra8_i3c_mode_i2c: Ra8I3cMode = 1;

pub const Ra8I3cCfg = extern struct {
    mode: Ra8I3cMode = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const k_ra8_isr_slot_none: u16 = 0xFFFF;
pub extern fn ra8_isr_init() callconv(.c) Ra8Err;
pub extern fn ra8_isr_lookup_slot(event: Ra8ElcEvent, out_slot: ?*u16) callconv(.c) Ra8Err;

pub extern fn ra8_ipc_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ipc_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_ipc_uninstall_isr(unit: u8) callconv(.c) Ra8Err;

pub const Ra8LpmClock = u8;
pub const k_ra8_lpm_clock_moco: Ra8LpmClock = 0;
pub const k_ra8_lpm_clock_hoco: Ra8LpmClock = 1;
pub const k_ra8_lpm_clock_loco: Ra8LpmClock = 2;
pub const k_ra8_lpm_clock_main: Ra8LpmClock = 3;
pub const k_ra8_lpm_clock_sub: Ra8LpmClock = 4;
pub const k_ra8_lpm_clock_count: Ra8LpmClock = 5;
pub extern fn ra8_lpm_get_clock_stop(clock: Ra8LpmClock, stop: ?*bool) callconv(.c) Ra8Err;

pub const Ra8SciParity = u8;
pub const k_ra8_sci_parity_none: Ra8SciParity = 0;
pub const Ra8SciStopBits = u8;
pub const k_ra8_sci_stop_1: Ra8SciStopBits = 0;
pub const Ra8SciDataBits = u8;
pub const k_ra8_sci_data_8: Ra8SciDataBits = 8;

pub const Ra8SciCfg = extern struct {
    baud: u32 = 0,
    data_bits: Ra8SciDataBits = 0,
    parity: Ra8SciParity = 0,
    stop_bits: Ra8SciStopBits = 0,
    pclk_hz: u32 = 0,
};

pub const Ra8SpiMode = u8;
pub const k_ra8_spi_mode_0: Ra8SpiMode = 0;
pub const Ra8SpiBitWidth = u8;
pub const k_ra8_spi_width_8: Ra8SpiBitWidth = 7;
pub const k_ra8_spi_width_16: Ra8SpiBitWidth = 15;
pub const k_ra8_spi_width_32: Ra8SpiBitWidth = 31;

pub const Ra8SpiCfg = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: Ra8SpiMode = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub const Ra8UsbSpeed = u8;
pub const k_ra8_usb_speed_fs: Ra8UsbSpeed = 0;
pub const k_ra8_usb_speed_hs: Ra8UsbSpeed = 1;

pub extern fn ra8_xspi_init(instance: u8, mode: Ra8XspiLioMode) callconv(.c) Ra8Err;

pub const FwOtaBank = u8;
pub const k_ra8_ota_bank_a: FwOtaBank = 0;
pub const k_ra8_ota_bank_b: FwOtaBank = 1;
pub const fw_ota_commit_reset = fw_secure_app.abi.fw_ota_commit_reset;

// ---- NSC (ra8_nsc*.h) ------------------------------------------------------
pub const k_ra8_nsc_xspi_max_read: u32 = 4096;
pub const k_ra8_nsc_eth_frame_max: u32 = 1518;
pub const k_ra8_nsc_log_msg_max_len: u32 = 128;

pub const Ra8NscBacklightCaps = extern struct {
    min_pct: u8 = 0,
    max_pct: u8 = 0,
    supports_pwm: bool = false,
};

pub const Ra8NscTouchCfg = extern struct {
    max_points: u8 = 0,
    irq_pin: u8 = 0,
};

pub const Ra8NscTouchPoint = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    track_id: u8 = 0,
    pressure: u8 = 0,
};

pub inline fn ra8_nsc_spi_ch_bw(channel: u8, bit_width: Ra8SpiBitWidth) u32 {
    return (@as(u32, channel) & 0xFF) | (@as(u32, bit_width) << 8);
}

pub extern fn ra8_nsc_xspi_read(flash_off: u32, ns_dst: ?[*]u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_xspi_status(instance: u8, out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_eth_send(ns_frame: ?[*]const u8, len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_eth_recv(ns_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_eth_bind(netif: ?*const Ra8IoNetif) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_log_emit(tag: ?[*:0]const u8, message: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_periph_init() callconv(.c) Ra8Err;
pub extern fn ra8_nsc_wdt_start() callconv(.c) Ra8Err;
pub extern fn ra8_nsc_wdt_refresh() callconv(.c) void;
pub extern fn ra8_nsc_ota_commit(target_bank: u8) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_flash_bank_config(raw_value: u32) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_backlight_init(initial_on: bool) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_backlight_set(on: bool) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_backlight_set_brightness(percent: u8) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_backlight_get_caps(out_caps: ?*Ra8NscBacklightCaps) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_sw_init(sw_id: u8) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_sw_read(sw_id: u8, out_pressed: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_lcd_panel_reset_init(high: bool) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_lcd_panel_reset_write(high: bool) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_board_touch_open(cfg: ?*const Ra8NscTouchCfg) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_touch_read(out_points: ?[*]Ra8NscTouchPoint, max_count: u8, out_got_count: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_lpm_idle_prepare() callconv(.c) Ra8Err;
pub extern fn ra8_nsc_lpm_standby_ms(period_ms: u32) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_lpm_idle_disarm() callconv(.c) Ra8Err;
pub extern fn ra8_nsc_lpm_get_wake_count(out_count: ?*u32) callconv(.c) Ra8Err;

pub extern fn ra8_nsc_sci_init(channel: u8, cfg: ?*const Ra8SciCfg) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_sci_putc(channel: u8, byte: u8) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_sci_getc(channel: u8, out_byte: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_iic_init(channel: u8, cfg: ?*const Ra8I3cCfg) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_iic_write(channel: u8, target_7b: u8, data: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_iic_read(channel: u8, target_7b: u8, out_buf: ?[*]u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_spi_init(channel: u8, cfg: ?*const Ra8SpiCfg) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_spi_write(channel: u8, tx: ?*const anyopaque, len: u32, bit_width: Ra8SpiBitWidth) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_spi_read(channel: u8, rx: ?*anyopaque, len: u32, bit_width: Ra8SpiBitWidth) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_spi_write_read(ch_bw: u32, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_usb_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_usb_attach(speed: Ra8UsbSpeed, attached: bool) callconv(.c) Ra8Err;

pub extern fn ra8_nsc_drw_init(cfg: ?*const Ra8DrwConfig, height_px: u16) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_drw_fill_rect(rect: ?*const Ra8DrwRect) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_drw_deinit() callconv(.c) Ra8Err;

pub extern fn ra8_nsc_dualcore_start_m33(cpu1_mram_base: usize, cpu1_stack_top: usize) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_dualcore_park_m85(max_wake_iters: u32, out_woken: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_dualcore_notify_cpu1() callconv(.c) Ra8Err;

pub extern fn ra8_nsc_gpt_init(channel: u8, cfg: ?*const Ra8GptCfg) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_gpt_read(channel: u8, out: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_adc_init() callconv(.c) Ra8Err;
pub extern fn ra8_nsc_adc_read_channel(channel: u8, out_raw: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_dac_b_init() callconv(.c) Ra8Err;
pub extern fn ra8_nsc_dac_b_write(channel: u8, value: u16) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_acmphs_init() callconv(.c) Ra8Err;
pub extern fn ra8_nsc_acmphs_read_output(channel: u8, out: ?*Ra8Level) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_crc_init(poly: Ra8CrcPoly) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_crc_compute(data: ?[*]const u8, len: u32, out_crc: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_glcdc_init(cfg: ?*const Ra8GlcdcConfig) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_glcdc_set_background_color(argb: u32) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_glcdc_start(enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_glcdc_layer1_show(fb_addr: usize) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_glcdc_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_nsc_sdramc_init() callconv(.c) Ra8Err;
pub extern fn ra8_nsc_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) callconv(.c) Ra8Err;
pub extern fn ra8_nsc_pdm_init() callconv(.c) Ra8Err;
pub extern fn ra8_nsc_eth_init() callconv(.c) Ra8Err;

// ---- RMAC driver API (`ra8_rmac.h`) ----------------------------------------
pub const Ra8RmacConfig = extern struct {
    rx_filter: Ra8RmacMrafc = 0,
    err_irq_enable: u32 = 0,
    mon0_irq_enable: u32 = 0,
    mon1_irq_enable: u32 = 0,
    mon2_irq_enable: u32 = 0,
    phy_interface: Ra8RmacPis = 0,
    link_speed: Ra8RmacLsc = 0,
    duplex: Ra8RmacDuplex = 0,
    eswclk_hz: u32 = 0,
    mdc_hz: u32 = 0,
};

pub const Ra8RmacPhySpeed = u8;
pub const k_ra8_rmac_phy_speed_unknown: Ra8RmacPhySpeed = 0;
pub const k_ra8_rmac_phy_speed_10_hd: Ra8RmacPhySpeed = 1;
pub const k_ra8_rmac_phy_speed_10_fd: Ra8RmacPhySpeed = 2;
pub const k_ra8_rmac_phy_speed_100_hd: Ra8RmacPhySpeed = 3;
pub const k_ra8_rmac_phy_speed_100_fd: Ra8RmacPhySpeed = 4;
pub const k_ra8_rmac_phy_speed_count: Ra8RmacPhySpeed = 5;

pub const Ra8RmacPhyLink = extern struct {
    up: bool = false,
    speed: Ra8RmacPhySpeed = 0,
};

pub const Ra8RmacPhyAdvert = u16;
pub const k_ra8_rmac_phy_advert_10_hd: Ra8RmacPhyAdvert = 0x0020;
pub const k_ra8_rmac_phy_advert_10_fd: Ra8RmacPhyAdvert = 0x0040;
pub const k_ra8_rmac_phy_advert_100_hd: Ra8RmacPhyAdvert = 0x0080;
pub const k_ra8_rmac_phy_advert_100_fd: Ra8RmacPhyAdvert = 0x0100;
pub const k_ra8_rmac_phy_advert_pause: Ra8RmacPhyAdvert = 0x0400;

pub const Ra8RmacStatus = extern struct {
    err_status: u32 = 0,
    mon_status: [3]u32 = @splat(0),
    phy_monitor: u32 = 0,
    mrmac0: u32 = 0,
    mrmac1: u32 = 0,
};

pub const Ra8RmacStats = extern struct {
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

pub const Ra8RmacEventFn = ?*const fn (?*anyopaque, Ra8RmacPort, u32, u32, u32, u32) callconv(.c) void;

pub extern fn ra8_rmac_init(port: Ra8RmacPort, cfg: ?*const Ra8RmacConfig) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_deinit(port: Ra8RmacPort) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_enter_stop(port: Ra8RmacPort) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_exit_stop(port: Ra8RmacPort) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_set_mac_address(port: Ra8RmacPort, mac: ?[*]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_set_rx_filter(port: Ra8RmacPort, filter: Ra8RmacMrafc) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_set_ptp_filter(port: Ra8RmacPort, index: u8, byte_offset: u8, value: u8, tef0: bool, tef1: bool) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_set_frame_size(port: Ra8RmacPort, is_pframe: bool, min_size: u16, max_size: u16) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_set_vlan_framing(port: Ra8RmacPort, disable_pad: bool, use_mcrc: bool) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_set_pause_frame(port: Ra8RmacPort, mode: Ra8RmacPauseMode, pause_time: u16, retry_time: u8, retry_level: u8) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_set_pfc_group(port: Ra8RmacPort, group: Ra8RmacPfcGroup, pcp_mask: u8) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_set_lpi(port: Ra8RmacPort, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_set_magic_packet(port: Ra8RmacPort, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_set_loopback(port: Ra8RmacPort, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_set_link(port: Ra8RmacPort, iface: Ra8RmacPis, speed: Ra8RmacLsc, duplex: Ra8RmacDuplex) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_mdio_c22_read(port: Ra8RmacPort, phy_addr: u8, reg_addr: u8, out_value: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_mdio_c22_write(port: Ra8RmacPort, phy_addr: u8, reg_addr: u8, value: u16) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_mdio_c45_read(port: Ra8RmacPort, phy_addr: u8, dev_addr: u8, reg_addr: u16, out_value: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_mdio_c45_write(port: Ra8RmacPort, phy_addr: u8, dev_addr: u8, reg_addr: u16, value: u16) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_get_status(port: Ra8RmacPort, out: ?*Ra8RmacStatus) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_clear_status(port: Ra8RmacPort, err_mask: u32, mon0_mask: u32, mon1_mask: u32, mon2_mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_read_stats(port: Ra8RmacPort, out: ?*Ra8RmacStats) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_attach_handler(port: Ra8RmacPort, cb: Ra8RmacEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_dispatch(port: Ra8RmacPort) callconv(.c) void;
pub extern fn ra8_rmac_phy_reset(port: Ra8RmacPort, phy_addr: u8) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_phy_set_advertise(port: Ra8RmacPort, phy_addr: u8, capabilities: u16) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_phy_auto_neg_start(port: Ra8RmacPort, phy_addr: u8) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_phy_auto_neg_wait(port: Ra8RmacPort, phy_addr: u8, timeout_ms: u32, out_link: ?*Ra8RmacPhyLink) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_phy_link_status(port: Ra8RmacPort, phy_addr: u8, out_link: ?*Ra8RmacPhyLink) callconv(.c) Ra8Err;

// ---- Standalone RMAC PHY API (`ra8_rmac_phy.h`, distinct `ra8_rmac_phy_link_t`) ----
pub const rmac_phy = struct {
    const Self = @This();
    pub const Ra8Err = common.Ra8Err;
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

    pub const Ra8RmacPhyLsi = u8;
    pub const k_ra8_rmac_phy_lsi_default: Self.Ra8RmacPhyLsi = 0;
    pub const k_ra8_rmac_phy_lsi_ksz8091rnb: Self.Ra8RmacPhyLsi = 1;
    pub const k_ra8_rmac_phy_lsi_ksz8041: Self.Ra8RmacPhyLsi = 2;
    pub const k_ra8_rmac_phy_lsi_dp83620: Self.Ra8RmacPhyLsi = 3;
    pub const k_ra8_rmac_phy_lsi_ics1894: Self.Ra8RmacPhyLsi = 4;
    pub const k_ra8_rmac_phy_lsi_gpy111: Self.Ra8RmacPhyLsi = 5;
    pub const k_ra8_rmac_phy_lsi_vsc8541: Self.Ra8RmacPhyLsi = 6;
    pub const k_ra8_rmac_phy_lsi_custom: Self.Ra8RmacPhyLsi = 7;
    pub const k_ra8_rmac_phy_lsi_count: Self.Ra8RmacPhyLsi = 8;

    pub const Ra8RmacPhySpeed = u8;
    pub const k_ra8_rmac_phy_speed_no_link: Self.Ra8RmacPhySpeed = 0;
    pub const k_ra8_rmac_phy_speed_10h: Self.Ra8RmacPhySpeed = 1;
    pub const k_ra8_rmac_phy_speed_10f: Self.Ra8RmacPhySpeed = 2;
    pub const k_ra8_rmac_phy_speed_100h: Self.Ra8RmacPhySpeed = 3;
    pub const k_ra8_rmac_phy_speed_100f: Self.Ra8RmacPhySpeed = 4;
    pub const k_ra8_rmac_phy_speed_1000h: Self.Ra8RmacPhySpeed = 5;
    pub const k_ra8_rmac_phy_speed_1000f: Self.Ra8RmacPhySpeed = 6;

    pub const Ra8RmacPhyIo = extern struct {
        read: ?*const fn (?*anyopaque, u8, u8, ?*u16) callconv(.c) Self.Ra8Err = null,
        write: ?*const fn (?*anyopaque, u8, u8, u16) callconv(.c) Self.Ra8Err = null,
        ctx: ?*anyopaque = null,
    };

    pub const Ra8RmacPhyLink = extern struct {
        link_up: u8 = 0,
        auto_neg_done: u8 = 0,
        speed: Self.Ra8RmacPhySpeed = 0,
        bmsr: u16 = 0,
        partner_ability: u16 = 0,
    };

    pub const Ra8RmacPhyCfg = extern struct {
        io: Self.Ra8RmacPhyIo = .{},
        lsi_type: Self.Ra8RmacPhyLsi = 0,
        phy_address: u8 = 0,
        reset_poll_max: u16 = 0,
        local_advertise: u16 = 0,
        gbit_advertise: u16 = 0,
    };

    pub extern fn ra8_rmac_phy_open(cfg: ?*const Self.Ra8RmacPhyCfg) callconv(.c) Self.Ra8Err;
    pub extern fn ra8_rmac_phy_close() callconv(.c) Self.Ra8Err;
    pub extern fn ra8_rmac_phy_mdio_read(reg_addr: u8, out_data: ?*u16) callconv(.c) Self.Ra8Err;
    pub extern fn ra8_rmac_phy_mdio_write(reg_addr: u8, data: u16) callconv(.c) Self.Ra8Err;
    pub extern fn ra8_rmac_phy_auto_negotiate_start() callconv(.c) Self.Ra8Err;
    pub extern fn ra8_rmac_phy_link_status_get(out: ?*Self.Ra8RmacPhyLink) callconv(.c) Self.Ra8Err;
    pub extern fn ra8_rmac_phy_lsi_get(out: ?*Self.Ra8RmacPhyLsi) callconv(.c) Self.Ra8Err;
};

// ---- TSN (`ra8_tsn.h`) -----------------------------------------------------
pub const Ra8TsnCalTemp = i16;
pub const k_ra8_tsn_cal_temp_high_125: Ra8TsnCalTemp = 125;
pub const k_ra8_tsn_cal_temp_high_105: Ra8TsnCalTemp = 105;
pub const k_ra8_tsn_cal_temp_low_n40: Ra8TsnCalTemp = -40;

pub const Ra8TsnConfig = extern struct {
    high_ref_degc: Ra8TsnCalTemp = 0,
    low_ref_degc: Ra8TsnCalTemp = 0,
    stab_us: u16 = 0,
};

pub extern fn ra8_tsn_init(cfg: ?*const Ra8TsnConfig) callconv(.c) Ra8Err;
pub extern fn ra8_tsn_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_tsn_read_raw(raw: u16, out_code: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_tsn_convert_to_milli_c(raw_code: u16, out_milli_c: ?*i32) callconv(.c) Ra8Err;
pub extern fn ra8_tsn_get_status(out_tscr: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_tsn_clear_status() callconv(.c) Ra8Err;
pub extern fn ra8_tsn_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_tsn_exit_stop() callconv(.c) Ra8Err;

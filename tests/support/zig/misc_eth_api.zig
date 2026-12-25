//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for the Ethernet / ETHA / RMAC
//! tests in `tests/misc/tests/`.

const common = @import("host_common_api");
const soc = @import("ra8_regs");

// ---- fw_core.err (via host_common_api) ------------------------------------
pub const ra8_err_t = common.ra8_err_t;
pub const k_ra8_ok = common.k_ra8_ok;
pub const k_ra8_err_busy = common.k_ra8_err_busy;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = common.k_ra8_err_invalid_state;
pub const k_ra8_err_no_data = common.k_ra8_err_no_data;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;
pub const k_ra8_err_out_of_range = common.k_ra8_err_out_of_range;

// ---- Host fake MMAP / MMIO / MSTP (via host_common_api) -------------------
pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_mstp_init = common.ra8_mstp_init;

// ---- ra8_eth (`libs/hal/ra8_hal/inc/ra8_eth.h`) --------------------------------
pub const ra8_eth_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const ra8_eth_mii_port_t = u8;
pub const k_ra8_eth_mii_port_0: ra8_eth_mii_port_t = 0;
pub const k_ra8_eth_mii_port_1: ra8_eth_mii_port_t = 1;
pub const k_ra8_eth_mii_port_count: ra8_eth_mii_port_t = 2;

pub const ra8_eth_limits_t = u16;
pub const k_ra8_eth_num_tx_desc: ra8_eth_limits_t = 8;
pub const k_ra8_eth_num_rx_desc: ra8_eth_limits_t = 8;
pub const k_ra8_eth_buf_size: ra8_eth_limits_t = 1536;
pub const k_ra8_eth_mac_len: ra8_eth_limits_t = 6;
pub const k_ra8_eth_desc_align: ra8_eth_limits_t = 16;
pub const k_ra8_eth_min_frame: ra8_eth_limits_t = 60;
pub const k_ra8_eth_max_frame: ra8_eth_limits_t = 1514;

pub const ra8_eth_cfg_t = extern struct {
    mac_address: [6]u8 = @splat(0),
    channel: u8 = 0,
    num_tx_descriptors: u16 = 0,
    num_rx_descriptors: u16 = 0,
    buffer_size: u16 = 0,
};

pub const ra8_eth_link_t = extern struct {
    link_up: u8 = 0,
    speed_mbps: u16 = 0,
    full_duplex: u8 = 0,
    bmsr: u16 = 0,
};

pub const ra8_eth_stats_t = extern struct {
    tx_ok: u32 = 0,
    rx_ok: u32 = 0,
    tx_err: u32 = 0,
    rx_err: u32 = 0,
};

pub extern fn ra8_eth_init() callconv(.c) ra8_err_t;
pub extern fn ra8_eth_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_eth_get_status(out_mask: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_eth_clear_status(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_eth_attach_handler(fn_ptr: ra8_eth_event_fn_t, ctx: ?*anyopaque) callconv(.c) void;
pub extern fn ra8_eth_dispatch() callconv(.c) void;
pub extern fn ra8_eth_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_eth_exit_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_eth_rgmii_select(port: ra8_eth_mii_port_t) callconv(.c) ra8_err_t;
pub extern fn ra8_eth_open(cfg: ?*const ra8_eth_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_eth_close() callconv(.c) ra8_err_t;
pub extern fn ra8_eth_write(buf: ?[*]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_eth_read(buf: ?[*]u8, max_len: u32, got_len: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_eth_link_status(out_status: ?*ra8_eth_link_t) callconv(.c) ra8_err_t;
pub extern fn ra8_eth_get_stats(out_stats: ?*ra8_eth_stats_t) callconv(.c) ra8_err_t;
pub extern fn ra8_eth_test_inject_rx(payload: ?[*]const u8, len: u32) callconv(.c) ra8_err_t;

// ---- ra8_rmac (`libs/hal/ra8_hal/inc/ra8_rmac.h`) ------------------------------
pub const ra8_rmac_config_t = extern struct {
    rx_filter: soc.rmac.ra8_rmac_mrafc_t = 0,
    err_irq_enable: u32 = 0,
    mon0_irq_enable: u32 = 0,
    mon1_irq_enable: u32 = 0,
    mon2_irq_enable: u32 = 0,
    phy_interface: soc.rmac.ra8_rmac_pis_t = 0,
    link_speed: soc.rmac.ra8_rmac_lsc_t = 0,
    duplex: soc.rmac.ra8_rmac_duplex_t = 0,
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

pub extern fn ra8_rmac_init(port: soc.rmac.ra8_rmac_port_t, cfg: ?*const ra8_rmac_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_set_pause_frame(
    port: soc.rmac.ra8_rmac_port_t,
    mode: soc.rmac.ra8_rmac_pause_mode_t,
    pause_time: u16,
    retry_time: u8,
    retry_level: u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_rmac_phy_auto_neg_wait(
    port: soc.rmac.ra8_rmac_port_t,
    phy_addr: u8,
    timeout_ms: u32,
    out_link: ?*ra8_rmac_phy_link_t,
) callconv(.c) ra8_err_t;

// ---- eth_frame_fixture (`tests/fixtures/inc/eth_frame_fixture.h`) ----------
pub const eff_layout_t = u8;
pub const k_eff_mac_bytes: eff_layout_t = 6;
pub const k_eff_hdr_bytes: eff_layout_t = 14;
pub const k_eff_etype_off_high: eff_layout_t = 12;
pub const k_eff_etype_off_low: eff_layout_t = 13;
pub const k_eff_byte_shift: eff_layout_t = 8;

pub fn eff_parse_eth_header(
    frame_opt: ?[*]const u8,
    frame_len: u32,
    out_dst_opt: ?[*]u8,
    out_src_opt: ?[*]u8,
    out_etype_opt: ?*u16,
) ra8_err_t {
    const frame = frame_opt orelse return k_ra8_err_null_ptr;
    const out_dst = out_dst_opt orelse return k_ra8_err_null_ptr;
    const out_src = out_src_opt orelse return k_ra8_err_null_ptr;
    const out_etype = out_etype_opt orelse return k_ra8_err_null_ptr;
    if (frame_len < @as(u32, k_eff_hdr_bytes)) {
        return k_ra8_err_invalid_arg;
    }
    for (0..k_eff_mac_bytes) |i| {
        out_dst[i] = frame[i];
        out_src[i] = frame[@as(usize, k_eff_mac_bytes) + i];
    }
    out_etype.* = (@as(u16, frame[k_eff_etype_off_high]) << k_eff_byte_shift) |
        @as(u16, frame[k_eff_etype_off_low]);
    return k_ra8_ok;
}

comptime {
    if (@sizeOf(ra8_eth_cfg_t) != 14 or @offsetOf(ra8_eth_cfg_t, "num_tx_descriptors") != 8) {
        @compileError("ra8_eth_cfg_t ABI layout mismatch");
    }
    if (@sizeOf(ra8_eth_link_t) != 8 or @offsetOf(ra8_eth_link_t, "speed_mbps") != 2 or @offsetOf(ra8_eth_link_t, "bmsr") != 6) {
        @compileError("ra8_eth_link_t ABI layout mismatch");
    }
    if (@sizeOf(ra8_eth_stats_t) != 16) {
        @compileError("ra8_eth_stats_t ABI layout mismatch");
    }
    if (@sizeOf(ra8_rmac_config_t) != 32 or @offsetOf(ra8_rmac_config_t, "eswclk_hz") != 24) {
        @compileError("ra8_rmac_config_t ABI layout mismatch");
    }
    if (@sizeOf(ra8_rmac_phy_link_t) != 2 or @offsetOf(ra8_rmac_phy_link_t, "speed") != 1) {
        @compileError("ra8_rmac_phy_link_t ABI layout mismatch");
    }
}

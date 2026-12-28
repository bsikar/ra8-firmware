//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for the Ethernet / ETHA / RMAC
//! tests in `tests/misc/tests/`.

const common = @import("host_common_api");
const soc = @import("ra8_regs");

// ---- fw_core.err (via host_common_api) ------------------------------------
pub const Ra8Err = common.Ra8Err;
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
pub const Ra8EthEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const Ra8EthMiiPort = u8;
pub const k_ra8_eth_mii_port_0: Ra8EthMiiPort = 0;
pub const k_ra8_eth_mii_port_1: Ra8EthMiiPort = 1;
pub const k_ra8_eth_mii_port_count: Ra8EthMiiPort = 2;

pub const Ra8EthLimits = u16;
pub const k_ra8_eth_num_tx_desc: Ra8EthLimits = 8;
pub const k_ra8_eth_num_rx_desc: Ra8EthLimits = 8;
pub const k_ra8_eth_buf_size: Ra8EthLimits = 1536;
pub const k_ra8_eth_mac_len: Ra8EthLimits = 6;
pub const k_ra8_eth_desc_align: Ra8EthLimits = 16;
pub const k_ra8_eth_min_frame: Ra8EthLimits = 60;
pub const k_ra8_eth_max_frame: Ra8EthLimits = 1514;

pub const Ra8EthCfg = extern struct {
    mac_address: [6]u8 = @splat(0),
    channel: u8 = 0,
    num_tx_descriptors: u16 = 0,
    num_rx_descriptors: u16 = 0,
    buffer_size: u16 = 0,
};

pub const Ra8EthLink = extern struct {
    link_up: u8 = 0,
    speed_mbps: u16 = 0,
    full_duplex: u8 = 0,
    bmsr: u16 = 0,
};

pub const Ra8EthStats = extern struct {
    tx_ok: u32 = 0,
    rx_ok: u32 = 0,
    tx_err: u32 = 0,
    rx_err: u32 = 0,
};

pub extern fn ra8_eth_init() callconv(.c) Ra8Err;
pub extern fn ra8_eth_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_eth_get_status(out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_eth_clear_status(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_eth_attach_handler(fn_ptr: Ra8EthEventFn, ctx: ?*anyopaque) callconv(.c) void;
pub extern fn ra8_eth_dispatch() callconv(.c) void;
pub extern fn ra8_eth_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_eth_exit_stop() callconv(.c) Ra8Err;
pub extern fn ra8_eth_rgmii_select(port: Ra8EthMiiPort) callconv(.c) Ra8Err;
pub extern fn ra8_eth_open(cfg: ?*const Ra8EthCfg) callconv(.c) Ra8Err;
pub extern fn ra8_eth_close() callconv(.c) Ra8Err;
pub extern fn ra8_eth_write(buf: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_eth_read(buf: ?[*]u8, max_len: u32, got_len: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_eth_link_status(out_status: ?*Ra8EthLink) callconv(.c) Ra8Err;
pub extern fn ra8_eth_get_stats(out_stats: ?*Ra8EthStats) callconv(.c) Ra8Err;
pub extern fn ra8_eth_test_inject_rx(payload: ?[*]const u8, len: u32) callconv(.c) Ra8Err;

// ---- ra8_rmac (`libs/hal/ra8_hal/inc/ra8_rmac.h`) ------------------------------
pub const Ra8RmacConfig = extern struct {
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

pub extern fn ra8_rmac_init(port: soc.rmac.ra8_rmac_port_t, cfg: ?*const Ra8RmacConfig) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_set_pause_frame(
    port: soc.rmac.ra8_rmac_port_t,
    mode: soc.rmac.ra8_rmac_pause_mode_t,
    pause_time: u16,
    retry_time: u8,
    retry_level: u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_rmac_phy_auto_neg_wait(
    port: soc.rmac.ra8_rmac_port_t,
    phy_addr: u8,
    timeout_ms: u32,
    out_link: ?*Ra8RmacPhyLink,
) callconv(.c) Ra8Err;

// ---- eth_frame_fixture (`tests/fixtures/inc/eth_frame_fixture.h`) ----------
pub const EffLayout = u8;
pub const k_eff_mac_bytes: EffLayout = 6;
pub const k_eff_hdr_bytes: EffLayout = 14;
pub const k_eff_etype_off_high: EffLayout = 12;
pub const k_eff_etype_off_low: EffLayout = 13;
pub const k_eff_byte_shift: EffLayout = 8;

pub fn eff_parse_eth_header(
    frame_opt: ?[*]const u8,
    frame_len: u32,
    out_dst_opt: ?[*]u8,
    out_src_opt: ?[*]u8,
    out_etype_opt: ?*u16,
) Ra8Err {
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
    if (@sizeOf(Ra8EthCfg) != 14 or @offsetOf(Ra8EthCfg, "num_tx_descriptors") != 8) {
        @compileError("ra8_eth_cfg_t ABI layout mismatch");
    }
    if (@sizeOf(Ra8EthLink) != 8 or @offsetOf(Ra8EthLink, "speed_mbps") != 2 or @offsetOf(Ra8EthLink, "bmsr") != 6) {
        @compileError("ra8_eth_link_t ABI layout mismatch");
    }
    if (@sizeOf(Ra8EthStats) != 16) {
        @compileError("ra8_eth_stats_t ABI layout mismatch");
    }
    if (@sizeOf(Ra8RmacConfig) != 32 or @offsetOf(Ra8RmacConfig, "eswclk_hz") != 24) {
        @compileError("ra8_rmac_config_t ABI layout mismatch");
    }
    if (@sizeOf(Ra8RmacPhyLink) != 2 or @offsetOf(Ra8RmacPhyLink, "speed") != 1) {
        @compileError("ra8_rmac_phy_link_t ABI layout mismatch");
    }
}

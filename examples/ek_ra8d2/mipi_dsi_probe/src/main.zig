//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone MIPI D-PHY / DSI-2 (DCS TX + video timing) / CSI-2 HAL probe
//! for EK-RA8D2.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;

const VideoCfg = extern struct {
    pixel_format: u8,
    virtual_channel: u8,
    sync_pulse: bool,
    hsa_no_lp: bool,
    hbp_no_lp: bool,
    hfp_no_lp: bool,
    vsync_active_high: bool,
    hsync_active_high: bool,
    vertical_sync_lines: u16,
    vertical_active_lines: u16,
    vertical_back_porch: u16,
    vertical_front_porch: u16,
    horizontal_sync_lines: u16,
    horizontal_active_pixels: u16,
    horizontal_back_porch: u16,
    horizontal_front_porch: u16,
    video_mode_delay: u16,
};

const VideoTiming = extern struct {
    horizontal_sync: u16,
    horizontal_back_porch: u16,
    horizontal_active: u16,
    horizontal_front_porch: u16,
    vertical_sync: u16,
    vertical_back_porch: u16,
    vertical_active: u16,
    vertical_front_porch: u16,
};

const CsiConfig = extern struct {
    lanes: u8 = 2,
    generic_rule: bool = false,
    eccv13: bool = true,
    lfsren: bool = false,
    zlmd: bool = false,
    edmd: bool = false,
    rvmd: bool = false,
    frrclk: u16 = 16,
    frrskw: u16 = 16,
    epd_enable: bool = false,
    epd_option_2: bool = false,
    epd_long_spacer: u16 = 0,
    epd_short_spacer: u16 = 0,
    vlsien: u8 = 0,
    eotp_enable: bool = true,
    dt_low_mask: u32 = 1 << 0x1E,
    dt_high_mask: u32 = 1 << (0x22 - 32),
    rx_irq_mask: u32 = 0,
    dl_irq_mask: [2]u32 = @splat(0),
    vc_irq_mask: [16]u32 = @splat(0),
    pm_irq_mask: u32 = 0,
    short_irq_mask: u32 = 0,
    short_threshold: u8 = 1,
    short_store_enable: bool = false,
};

comptime {
    if (@sizeOf(VideoCfg) != 26) @compileError("VideoCfg size mismatch");
    if (@sizeOf(VideoTiming) != 16) @compileError("VideoTiming size mismatch");
    if (@sizeOf(CsiConfig) != 116) @compileError("CsiConfig size mismatch");
}

fn halt() noreturn {
    while (true) asm volatile ("wfi");
}

fn writeStr(s: []const u8) void {
    _ = board.console.write(s);
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = 115_200,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
        .enable_interrupts = false,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) halt();

    var all_ok = true;

    var phy_status: u32 = 0;
    if (hal.mipi.phy.getStatus(&phy_status) != ok) all_ok = false;
    if (hal.direct.ra8_mipi_phy_set_lane_count(2) != ok) all_ok = false;
    if (hal.direct.ra8_mipi_phy_get_lane_count() != 2) all_ok = false;
    if (hal.direct.ra8_mipi_phy_set_clock_mode(1) != ok) all_ok = false;
    if (hal.direct.ra8_mipi_phy_get_clock_mode() != 1) all_ok = false;
    if (hal.direct.ra8_mipi_phy_set_eotp(1) != ok) all_ok = false;
    if (hal.direct.ra8_mipi_phy_get_eotp() != 1) all_ok = false;

    const dsi_cfg: hal.mipi.DsiConfig = .{
        .lane_count = 2,
        .clock_mode = 1,
        .max_return_packet_size = 16,
        .ulps_wakeup_period = 10,
        .ecc_check_enable = 1,
        .eotp_enable = 1,
        .scramble_enable = 0,
        .tearing_detect_enable = 0,
        .crc_check_vc_mask = 0x0F,
        .timing = .{
            .clock_stop_time = 20,
            .clock_beforehand_time = 10,
            .clock_keep_time = 10,
            .go_lp_and_back = 20,
        },
        .timeouts = .{
            .hs_tx_timeout = 0xFFFF,
            .lp_rx_host_timeout = 0xFFFF,
            .turnaround_timeout = 0xFFFF,
            .bta_timeout = 0xFFFF,
            .lp_rw_timeout = 0xFFFF,
            .hs_rw_timeout = 0xFFFF,
        },
    };
    if (hal.mipi.dsi.init(&dsi_cfg) != ok) all_ok = false;

    const vcfg: VideoCfg = .{
        .pixel_format = 0x3E,
        .virtual_channel = 0,
        .sync_pulse = false,
        .hsa_no_lp = true,
        .hbp_no_lp = true,
        .hfp_no_lp = true,
        .vsync_active_high = true,
        .hsync_active_high = true,
        .vertical_sync_lines = 4,
        .vertical_active_lines = 800,
        .vertical_back_porch = 12,
        .vertical_front_porch = 16,
        .horizontal_sync_lines = 8,
        .horizontal_active_pixels = 480,
        .horizontal_back_porch = 24,
        .horizontal_front_porch = 24,
        .video_mode_delay = 16,
    };
    if (hal.direct.ra8_mipi_dsi_video_configure(&vcfg) != ok) all_ok = false;

    const timing: VideoTiming = .{
        .horizontal_sync = 8,
        .horizontal_back_porch = 24,
        .horizontal_active = 480,
        .horizontal_front_porch = 24,
        .vertical_sync = 4,
        .vertical_back_porch = 12,
        .vertical_active = 800,
        .vertical_front_porch = 16,
    };
    if (hal.direct.ra8_mipi_dsi_set_video_timing(&timing) != ok) all_ok = false;

    if (hal.mipi.dsi.sendShortPacket(0x05, 0, 0x01, 0x00) != ok) all_ok = false;
    if (hal.mipi.dsi.sendShortPacket(0x15, 0, 0x3A, 0x55) != ok) all_ok = false;

    const col_addr = [_]u8{ 0x2A, 0x00, 0x00, 0x01, 0xDF };
    if (hal.mipi.dsi.sendLongPacket(0x39, 0, &col_addr, true) != ok) all_ok = false;

    var dsi_status: u32 = 0;
    if (hal.mipi.dsi.getStatus(&dsi_status) != ok) all_ok = false;
    var link_status: u32 = 0;
    if (hal.direct.ra8_mipi_dsi_get_link_status(&link_status) != ok) all_ok = false;

    const csi_cfg: CsiConfig = .{};
    if (hal.direct.ra8_mipi_csi_init(&csi_cfg) != ok) all_ok = false;
    if (hal.mipi.csi.setVirtualChannels(0x0001) != ok) all_ok = false;
    var csi_info: hal.mipi.CsiModuleInfo = .{ .version = 0, .lanes_max = 0, .fifo_stages = 0, .raw = 0 };
    if (hal.mipi.csi.getModuleInfo(&csi_info) != ok) all_ok = false;
    var csi_status: u32 = 0;
    if (hal.mipi.csi.getStatus(&csi_status) != ok) all_ok = false;
    if (hal.direct.ra8_mipi_csi_deinit() != ok) all_ok = false;

    if (hal.mipi.dsi.deinit() != ok) all_ok = false;

    if (all_ok) {
        _ = board.leds.on(board.leds.led1);
        writeStr("mipi_dsi_probe: PASS phy+dsi(dcs+video)+csi lifecycle verified\r\n");
    } else {
        _ = board.leds.on(board.leds.led2);
        writeStr("mipi_dsi_probe: FAIL\r\n");
    }
    _ = board.console.flush();
    halt();
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone MIPI D-PHY / DSI-2 (DCS TX + video timing) / CSI-2 HAL probe
//! for EK-RA8D2.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;

const VideoCfg = hal.mipi_dsi.VideoCfg;

const VideoTiming = hal.mipi_dsi.VideoTiming;

const CsiConfig = hal.mipi_csi.Config;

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
    if (hal.mipi_phy.setLaneCount(2) != ok) all_ok = false;
    if (hal.mipi_phy.getLaneCount() != 2) all_ok = false;
    if (hal.mipi_phy.setClockMode(1) != ok) all_ok = false;
    if (hal.mipi_phy.getClockMode() != 1) all_ok = false;
    if (hal.mipi_phy.setEotp(1) != ok) all_ok = false;
    if (hal.mipi_phy.getEotp() != 1) all_ok = false;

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
    if (hal.mipi_dsi.videoConfigure(&vcfg) != ok) all_ok = false;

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
    if (hal.mipi_dsi.setVideoTiming(&timing) != ok) all_ok = false;

    if (hal.mipi.dsi.sendShortPacket(0x05, 0, 0x01, 0x00) != ok) all_ok = false;
    if (hal.mipi.dsi.sendShortPacket(0x15, 0, 0x3A, 0x55) != ok) all_ok = false;

    const col_addr = [_]u8{ 0x2A, 0x00, 0x00, 0x01, 0xDF };
    if (hal.mipi.dsi.sendLongPacket(0x39, 0, &col_addr, true) != ok) all_ok = false;

    var dsi_status: u32 = 0;
    if (hal.mipi.dsi.getStatus(&dsi_status) != ok) all_ok = false;
    var link_status: hal.mipi_dsi.LinkStatus = .{};
    if (hal.mipi_dsi.getLinkStatus(&link_status) != ok) all_ok = false;

    const csi_cfg: CsiConfig = .{
        .lanes = 2,
        .eccv13 = true,
        .frrclk = 16,
        .frrskw = 16,
        .eotp_enable = true,
        .dt_low_mask = 1 << 0x1E,
        .dt_high_mask = 1 << (0x22 - 32),
        .short_threshold = 1,
        .short_store_enable = true,
    };
    if (hal.mipi_csi.init(&csi_cfg) != ok) all_ok = false;
    if (hal.mipi.csi.setVirtualChannels(0x0001) != ok) all_ok = false;
    var csi_info: hal.mipi.CsiModuleInfo = .{ .version = 0, .lanes_max = 0, .fifo_stages = 0, .raw = 0 };
    if (hal.mipi.csi.getModuleInfo(&csi_info) != ok) all_ok = false;
    var csi_status: u32 = 0;
    if (hal.mipi.csi.getStatus(&csi_status) != ok) all_ok = false;
    if (hal.mipi_csi.deinit() != ok) all_ok = false;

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

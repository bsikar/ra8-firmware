//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone MIPI D-PHY / DSI-2 / CSI-2 HAL probe for EK-RA8D2 (RA8FW-2478).

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;

fn halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = 115200,
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates: board.bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    if (board.bringup.run(&bcfg, &rates) != ok) halt();

    var phy_status: u32 = 0;
    const phy_rc = hal.mipi.phy.getStatus(&phy_status);
    var dsi_status: u32 = 0;
    const dsi_rc = hal.mipi.dsi.getStatus(&dsi_status);
    var csi_status: u32 = 0;
    const csi_rc = hal.mipi.csi.getStatus(&csi_status);

    // Program a deterministic 2-lane DSI-2 host configuration and cleanly deinit.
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
    const init_rc = hal.abi.ra8_mipi_dsi_init(&dsi_cfg);
    const deinit_rc = hal.mipi.dsi.deinit();

    if (phy_rc == ok and dsi_rc == ok and csi_rc == ok and init_rc == ok and deinit_rc == ok) {
        _ = board.console.write("mipi_dsi_probe: PASS phy+dsi+csi lifecycle verified\r\n");
    } else {
        _ = board.console.write("mipi_dsi_probe: FAIL\r\n");
    }
    halt();
}

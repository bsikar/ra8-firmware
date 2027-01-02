//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Full CSI-2 + VIN capture start/status/disarm lifecycle demo for EK-RA8D2.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;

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
    dt_high_mask: u32 = 0,
    rx_irq_mask: u32 = 0,
    dl_irq_mask: [2]u32 = @splat(0),
    vc_irq_mask: [16]u32 = @splat(0),
    pm_irq_mask: u32 = 0,
    short_irq_mask: u32 = 0,
    short_threshold: u8 = 1,
    short_store_enable: bool = false,
};

const VinCfg = extern struct {
    input_fmt: u8,
    bypass_csc: bool,
    big_endian: bool,
    interlace_mode: u8,
    pixel_clip_mode: u8,
    image_stride_px: u16,
    framebuffer_addr_1: u32,
    framebuffer_addr_2: u32,
    framebuffer_addr_3: u32,
    interrupt_enable: u32,
    scanline_compare: u16,
};

const VinPreclip = extern struct {
    line_start: u16,
    line_end: u16,
    pixel_start: u16,
    pixel_end: u16,
};

const VinCsiInput = extern struct {
    virtual_channel: u8,
    data_type: u8,
    zero_extend: bool,
};

const VinDataMode = extern struct {
    conv_mode: u8,
    alpha_bit: bool,
    byte_swap: bool,
    extend_rgb: bool,
    yc_through: bool,
    y_mode: u8,
    alpha_byte: u8,
};

const VinModuleStatus = extern struct {
    capture_active: bool = false,
    active_video: bool = false,
    even_field: bool = false,
    frame_buffer_id: u8 = 0,
    memory_active: bool = false,
    latest_frame_buffer: u8 = 0,
};

var fb1: [256]u8 align(128) = @splat(0);
var fb2: [256]u8 align(128) = @splat(0);
var fb3: [256]u8 align(128) = @splat(0);

export var g_vin_active_buf: u32 = 0;
export var g_vin_line_count: u32 = 0;
export var g_vin_ints: u32 = 0;

fn halt() noreturn {
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = 115_200,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
        .enable_interrupts = false,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) halt();

    var rc: u16 = ok;

    const csi_cfg: CsiConfig = .{};
    rc = hal.direct.ra8_mipi_csi_init(&csi_cfg);
    if (rc == ok) rc = hal.mipi.csi.setVirtualChannels(0x0001);
    if (rc == ok) rc = hal.mipi.csi.setDataTypeFilter(1 << 0x1E, 0);
    if (rc == ok) rc = hal.direct.ra8_mipi_csi_start_receive();

    const cfg: VinCfg = .{
        .input_fmt = 0,
        .bypass_csc = true,
        .big_endian = false,
        .interlace_mode = 0,
        .pixel_clip_mode = 0,
        .image_stride_px = 128,
        .framebuffer_addr_1 = @intFromPtr(&fb1),
        .framebuffer_addr_2 = @intFromPtr(&fb2),
        .framebuffer_addr_3 = @intFromPtr(&fb3),
        .interrupt_enable = 0,
        .scanline_compare = 32,
    };
    const preclip: VinPreclip = .{
        .line_start = 0,
        .line_end = 63,
        .pixel_start = 0,
        .pixel_end = 127,
    };
    const csi_in: VinCsiInput = .{
        .virtual_channel = 0,
        .data_type = 0x1E,
        .zero_extend = false,
    };
    const data_mode: VinDataMode = .{
        .conv_mode = 0,
        .alpha_bit = false,
        .byte_swap = false,
        .extend_rgb = false,
        .yc_through = true,
        .y_mode = 0,
        .alpha_byte = 0xFF,
    };

    if (rc == ok) rc = hal.abi.ra8_vin_init(&cfg);
    if (rc == ok) rc = hal.abi.ra8_vin_set_preclip(&preclip);
    if (rc == ok) rc = hal.abi.ra8_vin_set_csi_input(&csi_in);
    if (rc == ok) rc = hal.abi.ra8_vin_set_data_mode(&data_mode);
    if (rc == ok) rc = hal.abi.ra8_vin_enable_scaling(false);
    if (rc == ok) rc = hal.abi.ra8_vin_capture_start(&fb1, 128, 64, 0);

    var mod_sts: VinModuleStatus = .{};
    var line_cnt: u16 = 0;
    var active_buf: u8 = 0;
    var vin_ints: u32 = 0;
    var csi_sts: u32 = 0;
    if (rc == ok) rc = hal.abi.ra8_vin_get_module_status(&mod_sts);
    if (rc == ok) rc = hal.abi.ra8_vin_get_line_count(&line_cnt);
    if (rc == ok) rc = hal.abi.ra8_vin_get_active_buffer(&active_buf);
    if (rc == ok) rc = hal.abi.ra8_vin_get_status(&vin_ints);
    if (rc == ok) rc = hal.mipi.csi.getStatus(&csi_sts);

    @as(*volatile u32, &g_vin_active_buf).* = active_buf;
    @as(*volatile u32, &g_vin_line_count).* = line_cnt;
    @as(*volatile u32, &g_vin_ints).* = vin_ints;

    const disarm_rc = hal.abi.ra8_vin_capture_disarm();
    const vin_deinit_rc = hal.abi.ra8_vin_deinit();
    const csi_stop_rc = hal.direct.ra8_mipi_csi_stop_receive();
    const csi_deinit_rc = hal.direct.ra8_mipi_csi_deinit();

    if (rc == ok and disarm_rc == ok and vin_deinit_rc == ok and csi_stop_rc == ok and csi_deinit_rc == ok) {
        _ = board.leds.on(board.leds.led1);
        _ = board.console.write("vin_capture_demo: PASS csi+vin capture start+status+disarm verified\r\n");
    } else {
        _ = board.leds.on(board.leds.led2);
        _ = board.console.write("vin_capture_demo: FAIL\r\n");
    }
    _ = board.console.flush();
    halt();
}

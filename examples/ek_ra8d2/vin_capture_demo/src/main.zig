//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone VIN (Video Input) HAL configuration probe for EK-RA8D2 (RA8FW-2478).

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;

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

var fb1: [256]u8 align(128) = @splat(0);
var fb2: [256]u8 align(128) = @splat(0);
var fb3: [256]u8 align(128) = @splat(0);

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
        .scanline_compare = 0,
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

    var rc = hal.abi.ra8_vin_init(&cfg);
    if (rc == ok) rc = hal.abi.ra8_vin_set_preclip(&preclip);
    if (rc == ok) rc = hal.abi.ra8_vin_set_csi_input(&csi_in);
    if (rc == ok) rc = hal.abi.ra8_vin_enable_scaling(false);
    const deinit_rc = hal.abi.ra8_vin_deinit();

    if (rc == ok and deinit_rc == ok) {
        _ = board.console.write("vin_capture_demo: PASS vin init+preclip+csi+deinit verified\r\n");
    } else {
        _ = board.console.write("vin_capture_demo: FAIL\r\n");
    }
    halt();
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end MIPI-CSI-2 + VIN camera capture pipeline demo for EK-RA8D2.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const uart_baud: u32 = 115_200;
const phy_mode_csi_device: u8 = 0;
const dt_yuv422_8bit: u8 = 0x1E;
const dt_rgb565: u8 = 0x22;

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
    dt_low_mask: u32 = 1 << dt_yuv422_8bit,
    dt_high_mask: u32 = 1 << (dt_rgb565 - 32),
    rx_irq_mask: u32 = 0,
    dl_irq_mask: [2]u32 = @splat(0),
    vc_irq_mask: [16]u32 = @splat(0),
    pm_irq_mask: u32 = 0,
    short_irq_mask: u32 = 0,
    short_threshold: u8 = 1,
    short_store_enable: bool = true,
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

const VinUdsScale = extern struct {
    v_mantissa: u8,
    v_fraction: u16,
    h_mantissa: u8,
    h_fraction: u16,
};

const VinModuleStatus = extern struct {
    capture_active: bool = false,
    active_video: bool = false,
    even_field: bool = false,
    frame_buffer_id: u8 = 0,
    memory_active: bool = false,
    latest_frame_buffer: u8 = 0,
};

// Triple-buffered 128-byte-aligned VIN DMA ring slots.
var vin_fb0: [512]u8 align(128) = @splat(0);
var vin_fb1: [512]u8 align(128) = @splat(0);
var vin_fb2: [512]u8 align(128) = @splat(0);

export var g_csi_mod_raw: u32 = 0;
export var g_csi_rx_sts: u32 = 0;
export var g_vin_line_cnt: u32 = 0;
export var g_vin_buf_id: u32 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn onCsiEvent(_: ?*anyopaque, _: u32) void {}
fn onVinFrame(_: ?*anyopaque, _: ?*anyopaque, _: u32) void {}

fn runPipeline() u16 {
    // 1. Configure MIPI D-PHY for 2-lane CSI-2 device mode.
    var rc = hal.direct.ra8_mipi_phy_switch_mode(phy_mode_csi_device);
    if (rc != ok) return rc;
    rc = hal.direct.ra8_mipi_phy_set_lane_count(2);
    if (rc != ok) return rc;
    rc = hal.direct.ra8_mipi_phy_set_eotp(1);
    if (rc != ok) return rc;

    // 2. Initialize MIPI CSI-2 receiver + VC0 + data-type filters + short-packet FIFO.
    const csi_cfg: CsiConfig = .{};
    rc = hal.direct.ra8_mipi_csi_init(&csi_cfg);
    if (rc != ok) return rc;
    defer _ = hal.direct.ra8_mipi_csi_deinit();

    rc = hal.mipi.csi.setVirtualChannels(0x0001);
    if (rc != ok) return rc;
    rc = hal.mipi.csi.setDataTypeFilter(1 << dt_yuv422_8bit, 1 << (dt_rgb565 - 32));
    if (rc != ok) return rc;
    rc = hal.direct.ra8_mipi_csi_short_packet_configure(1, true);
    if (rc != ok) return rc;
    rc = hal.direct.ra8_mipi_csi_attach_handler(&onCsiEvent, null);
    if (rc != ok) return rc;
    defer hal.direct.ra8_mipi_csi_detach_all_handlers();

    var mod_info: hal.mipi.CsiModuleInfo = .{ .version = 0, .lanes_max = 0, .fifo_stages = 0, .raw = 0 };
    rc = hal.mipi.csi.getModuleInfo(&mod_info);
    if (rc != ok) return rc;
    @as(*volatile u32, &g_csi_mod_raw).* = mod_info.raw;

    rc = hal.direct.ra8_mipi_csi_start_receive();
    if (rc != ok) return rc;
    defer _ = hal.direct.ra8_mipi_csi_stop_receive();

    // 3. Initialize VIN with triple-buffered DMA framebuffers, preclip, UDS, and CSI-2 input.
    const vin_cfg: VinCfg = .{
        .input_fmt = 0,
        .bypass_csc = true,
        .big_endian = false,
        .interlace_mode = 0,
        .pixel_clip_mode = 0,
        .image_stride_px = 128,
        .framebuffer_addr_1 = @intFromPtr(&vin_fb0),
        .framebuffer_addr_2 = @intFromPtr(&vin_fb1),
        .framebuffer_addr_3 = @intFromPtr(&vin_fb2),
        .interrupt_enable = 0,
        .scanline_compare = 32,
    };
    rc = hal.abi.ra8_vin_init(&vin_cfg);
    if (rc != ok) return rc;
    defer _ = hal.abi.ra8_vin_deinit();

    const preclip: VinPreclip = .{
        .line_start = 0,
        .line_end = 119,
        .pixel_start = 0,
        .pixel_end = 127,
    };
    const csi_in: VinCsiInput = .{
        .virtual_channel = 0,
        .data_type = dt_yuv422_8bit,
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
    const uds_1to1: VinUdsScale = .{
        .v_mantissa = 1,
        .v_fraction = 0,
        .h_mantissa = 1,
        .h_fraction = 0,
    };

    rc = hal.abi.ra8_vin_set_preclip(&preclip);
    if (rc != ok) return rc;
    rc = hal.abi.ra8_vin_set_csi_input(&csi_in);
    if (rc != ok) return rc;
    rc = hal.abi.ra8_vin_set_data_mode(&data_mode);
    if (rc != ok) return rc;
    rc = hal.abi.ra8_vin_set_uds_scale(&uds_1to1);
    if (rc != ok) return rc;
    rc = hal.abi.ra8_vin_enable_scaling(false);
    if (rc != ok) return rc;
    rc = hal.abi.ra8_vin_attach_frame_handler(&onVinFrame, null);
    if (rc != ok) return rc;

    // 4. Arm and start VIN capture, then inspect live CSI-2 + VIN status registers.
    rc = hal.abi.ra8_vin_capture_start(&vin_fb0, 128, 120, 0);
    if (rc != ok) return rc;
    defer _ = hal.abi.ra8_vin_capture_disarm();

    var rx_sts: u32 = 0;
    var dl0_sts: u32 = 0;
    var dl1_sts: u32 = 0;
    var vc0_sts: u32 = 0;
    var pm_sts: u32 = 0;
    var vin_mod: VinModuleStatus = .{};
    var line_cnt: u16 = 0;
    var active_buf: u8 = 0;

    rc = hal.mipi.csi.getStatus(&rx_sts);
    if (rc != ok) return rc;
    rc = hal.direct.ra8_mipi_csi_dl_get_status(0, &dl0_sts);
    if (rc != ok) return rc;
    rc = hal.direct.ra8_mipi_csi_dl_get_status(1, &dl1_sts);
    if (rc != ok) return rc;
    rc = hal.direct.ra8_mipi_csi_vc_get_status(0, &vc0_sts);
    if (rc != ok) return rc;
    rc = hal.direct.ra8_mipi_csi_pm_get_status(&pm_sts);
    if (rc != ok) return rc;

    rc = hal.abi.ra8_vin_get_module_status(&vin_mod);
    if (rc != ok) return rc;
    rc = hal.abi.ra8_vin_get_line_count(&line_cnt);
    if (rc != ok) return rc;
    rc = hal.abi.ra8_vin_get_active_buffer(&active_buf);
    if (rc != ok) return rc;

    @as(*volatile u32, &g_csi_rx_sts).* = rx_sts;
    @as(*volatile u32, &g_vin_line_cnt).* = line_cnt;
    @as(*volatile u32, &g_vin_buf_id).* = active_buf;
    return ok;
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = uart_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
        .enable_interrupts = false,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) panicHalt();

    const rc = runPipeline();
    if (rc == ok) {
        _ = board.leds.on(board.leds.led1);
        _ = board.console.write("mipi_csi_capture: PASS lanes=2 vc=0 vin+csi lifecycle verified\r\n");
    } else {
        _ = board.leds.on(board.leds.led2);
        _ = board.console.write("mipi_csi_capture: FAIL\r\n");
    }
    _ = board.console.flush();
    panicHalt();
}

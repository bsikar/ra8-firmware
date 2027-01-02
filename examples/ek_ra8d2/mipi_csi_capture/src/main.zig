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

const CsiConfig = hal.mipi_csi.Config;

const VinCfg = hal.vin.Config;

const VinPreclip = hal.vin.Preclip;

const VinCsiInput = hal.vin.CsiInput;

const VinDataMode = hal.vin.DataMode;

const VinUdsScale = hal.vin.UdsScale;

const VinModuleStatus = hal.vin.ModuleStatus;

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
    var rc = hal.mipi_phy.switchMode(phy_mode_csi_device);
    if (rc != ok) return rc;
    rc = hal.mipi_phy.setLaneCount(2);
    if (rc != ok) return rc;
    rc = hal.mipi_phy.setEotp(1);
    if (rc != ok) return rc;

    // 2. Initialize MIPI CSI-2 receiver + VC0 + data-type filters + short-packet FIFO.
    const csi_cfg: CsiConfig = .{
        .lanes = 2,
        .eccv13 = true,
        .frrclk = 16,
        .frrskw = 16,
        .eotp_enable = true,
        .dt_low_mask = 1 << dt_yuv422_8bit,
        .dt_high_mask = 1 << (dt_rgb565 - 32),
        .short_threshold = 1,
        .short_store_enable = true,
    };
    rc = hal.mipi_csi.init(&csi_cfg);
    if (rc != ok) return rc;
    defer _ = hal.mipi_csi.deinit();

    rc = hal.mipi.csi.setVirtualChannels(0x0001);
    if (rc != ok) return rc;
    rc = hal.mipi.csi.setDataTypeFilter(1 << dt_yuv422_8bit, 1 << (dt_rgb565 - 32));
    if (rc != ok) return rc;
    rc = hal.mipi_csi.shortPacketConfigure(1, true);
    if (rc != ok) return rc;
    rc = hal.mipi_csi.attachHandler(&onCsiEvent, null);
    if (rc != ok) return rc;
    defer hal.mipi_csi.detachAllHandlers();

    var mod_info: hal.mipi.CsiModuleInfo = .{ .version = 0, .lanes_max = 0, .fifo_stages = 0, .raw = 0 };
    rc = hal.mipi.csi.getModuleInfo(&mod_info);
    if (rc != ok) return rc;
    @as(*volatile u32, &g_csi_mod_raw).* = mod_info.raw;

    rc = hal.mipi_csi.startReceive();
    if (rc != ok) return rc;
    defer _ = hal.mipi_csi.stopReceive();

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
    rc = hal.vin.init(&vin_cfg);
    if (rc != ok) return rc;
    defer _ = hal.vin.deinit();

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

    rc = hal.vin.setPreclip(&preclip);
    if (rc != ok) return rc;
    rc = hal.vin.setCsiInput(&csi_in);
    if (rc != ok) return rc;
    rc = hal.vin.setDataMode(&data_mode);
    if (rc != ok) return rc;
    rc = hal.vin.setUdsScale(&uds_1to1);
    if (rc != ok) return rc;
    rc = hal.vin.enableScaling(false);
    if (rc != ok) return rc;
    rc = hal.vin.attachFrameHandler(&onVinFrame, null);
    if (rc != ok) return rc;

    // 4. Arm and start VIN capture, then inspect live CSI-2 + VIN status registers.
    rc = hal.vin.captureStart(&vin_fb0, 128, 120, 0);
    if (rc != ok) return rc;
    defer _ = hal.vin.captureDisarm();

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
    rc = hal.mipi_csi.dlGetStatus(0, &dl0_sts);
    if (rc != ok) return rc;
    rc = hal.mipi_csi.dlGetStatus(1, &dl1_sts);
    if (rc != ok) return rc;
    rc = hal.mipi_csi.vcGetStatus(0, &vc0_sts);
    if (rc != ok) return rc;
    rc = hal.mipi_csi.pmGetStatus(&pm_sts);
    if (rc != ok) return rc;

    rc = hal.vin.getModuleStatus(&vin_mod);
    if (rc != ok) return rc;
    rc = hal.vin.getLineCount(&line_cnt);
    if (rc != ok) return rc;
    rc = hal.vin.getActiveBuffer(&active_buf);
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

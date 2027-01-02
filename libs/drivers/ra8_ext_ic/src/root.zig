//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public facade for `ra8_ext_ic`: off-chip board IC drivers and external
//! device register maps evicted from `ra8_hal` / `ra8_regs`.

const std = @import("std");
const common = @import("common.zig");

pub const regs = @import("regs/root.zig");
pub const abi = @import("abi.zig");

pub const fuelgauge = struct {
    pub const internal = @import("internal/fuelgauge.zig");
    pub const regs_map = regs.fuelgauge_max17048;
    const unit = @import("fuelgauge.zig");

    pub const Status = internal.Status;
    pub const BusOps = internal.BusOps;
    pub const Cfg = internal.Cfg;
    pub const State = internal.State;
    pub const Handle = internal.Handle;
    pub const vcellMv = internal.vcellMv;
    pub const socPct = internal.socPct;
    pub const decode = internal.decode;

    pub const ra8_fuelgauge_open = abi.ra8_fuelgauge_open;
    pub const ra8_fuelgauge_read = abi.ra8_fuelgauge_read;
    pub const ra8_fuelgauge_close = abi.ra8_fuelgauge_close;
    pub const open = unit.ra8_fuelgauge_open;
    pub const read = unit.ra8_fuelgauge_read;
    pub const close = unit.ra8_fuelgauge_close;
};

pub const touch = struct {
    pub const internal = @import("internal/touch.zig");
    pub const regs_map = regs.touch_gt911;
    const unit = @import("touch.zig");

    pub const Point = internal.Point;

    pub const ra8_touch_open = abi.ra8_touch_open;
    pub const ra8_touch_close = abi.ra8_touch_close;
    pub const ra8_touch_attach_handler = abi.ra8_touch_attach_handler;
    pub const ra8_touch_dispatch_irq = abi.ra8_touch_dispatch_irq;
    pub const ra8_touch_read = abi.ra8_touch_read;
    pub const ra8_touch_calibrate = abi.ra8_touch_calibrate;
    pub const testDecode = unit.testDecode;
};

pub const epaper = struct {
    pub const internal = @import("internal/epaper.zig");
    pub const devinfo = @import("internal/epaper_devinfo.zig");
    pub const geom = @import("internal/epaper_geom.zig");

    pub const wf_init: u8 = 0;
    pub const wf_du: u8 = 1;
    pub const wf_gc16: u8 = 2;
    pub const wf_a2: u8 = 3;

    pub const pf_1bpp: u8 = geom.pf_1bpp;
    pub const pf_2bpp: u8 = geom.pf_2bpp;
    pub const pf_4bpp: u8 = geom.pf_4bpp;
    pub const pf_8bpp: u8 = geom.pf_8bpp;

    pub const align_1bpp_px: u16 = @intCast(geom.align_1bpp_px);
    pub const wf_mode_max: u16 = geom.wf_mode_max;
    pub const ver_chars: u8 = devinfo.ver_chars;

    pub const endian_little: u8 = 0;
    pub const endian_big: u8 = 1;

    pub const Area = geom.Area;
    pub const Waveform = geom.Waveform;
    pub const BusOps = extern struct {
        xfer8: ?*const anyopaque = null,
        ctx: ?*anyopaque = null,
    };
    pub const Cfg = extern struct {
        bus: BusOps = .{},
        waveform: Waveform = .{ .init = 0, .du = 0, .gc16 = 0, .a2 = 0 },
        reset_pin: u16 = 0,
        busy_pin: u16 = 0,
        panel_width: u16 = 0,
        panel_height: u16 = 0,
    };
    pub const DevInfo = devinfo.DevInfo;
    pub const InfoHead = geom.InfoHead;

    const devinfo_unit = @import("epaper_devinfo.zig");
    pub inline fn ra8_epaper_init(cfg: ?*const Cfg) u16 {
        return abi.ra8_epaper_init(cfg);
    }
    pub inline fn ra8_epaper_bits_per_pixel(pf: u8) u8 {
        return abi.ra8_epaper_bits_per_pixel(pf);
    }
    pub inline fn ra8_epaper_image_bytes(area: ?*const Area, pf: u8, out_bytes: ?*usize) u16 {
        return abi.ra8_epaper_image_bytes(area, pf, out_bytes);
    }
    pub inline fn ra8_epaper_area_is_aligned(area: ?*const Area, pf: u8) bool {
        return abi.ra8_epaper_area_is_aligned(area, pf);
    }
    pub inline fn ra8_epaper_align_area(area: ?*Area, pf: u8, panel_width: u16) u16 {
        return abi.ra8_epaper_align_area(area, pf, panel_width);
    }
    pub inline fn ra8_epaper_waveform_cfg_for_lut(lut_version: ?[*:0]const u8, out_cfg: ?*Waveform) u16 {
        return abi.ra8_epaper_waveform_cfg_for_lut(lut_version, out_cfg);
    }
    pub inline fn ra8_epaper_validate_cfg(cfg: ?*const Cfg) u16 {
        return abi.ra8_epaper_validate_cfg(cfg);
    }
    pub inline fn ra8_epaper_geometry_agrees(info: ?*const DevInfo, cfg: ?*const Cfg) bool {
        return abi.ra8_epaper_geometry_agrees(info, cfg);
    }
    pub inline fn ra8_epaper_dev_info(out_info: ?*DevInfo) u16 {
        return abi.ra8_epaper_dev_info(out_info);
    }
    pub const ra8_epaper_decode_dev_info = devinfo_unit.ra8_epaper_decode_dev_info;
    pub inline fn ra8_epaper_get_vcom(out_mv: ?*u16) u16 {
        return abi.ra8_epaper_get_vcom(out_mv);
    }
    pub inline fn ra8_epaper_set_vcom(mv: u16) u16 {
        return abi.ra8_epaper_set_vcom(mv);
    }
    pub inline fn ra8_epaper_vcom_verified() bool {
        return abi.ra8_epaper_vcom_verified();
    }
    pub inline fn ra8_epaper_load_image(area: ?*const Area, buf: ?[*]const u8, buf_len: usize, pf: u8, endian: u8) u16 {
        return abi.ra8_epaper_load_image(area, buf, buf_len, pf, endian);
    }
    pub inline fn ra8_epaper_display_area(area: ?*const Area, waveform: u8) u16 {
        return abi.ra8_epaper_display_area(area, waveform);
    }
    pub inline fn ra8_epaper_sleep() u16 {
        return abi.ra8_epaper_sleep();
    }
};

pub const camera_ov5640 = @import("camera_ov5640_open.zig");

pub const ble = struct {
    pub const internal = @import("internal/ble.zig");
    const unit = @import("ble.zig");

    pub const adv_data_max: u8 = internal.adv_data_max;
    pub const Config = internal.Config;
    pub const Transport = internal.Transport;

    pub const ra8_ble_open = abi.ra8_ble_open;
    pub const ra8_ble_close = abi.ra8_ble_close;
    pub const ra8_ble_bind_transport = abi.ra8_ble_bind_transport;
    pub const ra8_ble_unbind_transport = abi.ra8_ble_unbind_transport;
    pub const ra8_ble_rx_push = abi.ra8_ble_rx_push;
    pub const ra8_ble_hci_send_command = abi.ra8_ble_hci_send_command;
    pub const ra8_ble_hci_send_acl_data = abi.ra8_ble_hci_send_acl_data;
    pub const ra8_ble_attach_event_handler = abi.ra8_ble_attach_event_handler;
    pub const ra8_ble_attach_acl_handler = abi.ra8_ble_attach_acl_handler;
    pub const ra8_ble_dispatch = abi.ra8_ble_dispatch;
    pub const ra8_ble_set_random_address = abi.ra8_ble_set_random_address;
    pub const ra8_ble_set_advertising_data = abi.ra8_ble_set_advertising_data;
    pub const ra8_ble_set_advertising_enable = abi.ra8_ble_set_advertising_enable;
    pub const ra8_ble_scan_start = abi.ra8_ble_scan_start;

    pub inline fn ra8_ble_test_bind_loopback() u16 {
        return common.coerceRet(u16, unit.testBindLoopback());
    }
    pub inline fn ra8_ble_test_reset_capture() void {
        unit.testResetCapture();
    }
    pub inline fn ra8_ble_test_inject_rx(data: ?[*]const u8, len: u16) void {
        unit.testInjectRx(data, len);
    }
    pub inline fn ra8_ble_test_tx_capture(out_len: ?*u16) [*]const u8 {
        return unit.testTxCapture(out_len);
    }
};

pub const sdcard = struct {
    pub const internal = @import("internal/sdcard.zig");

    pub const ra8_sdcard_init = abi.ra8_sdcard_init;
    pub const ra8_sdcard_read_blocks = abi.ra8_sdcard_read_blocks;
    pub const ra8_sdcard_write_blocks = abi.ra8_sdcard_write_blocks;
    pub const ra8_sdcard_get_capacity = abi.ra8_sdcard_get_capacity;
    pub const ra8_sdcard_get_type = abi.ra8_sdcard_get_type;
    pub const ra8_sdcard_deinit = abi.ra8_sdcard_deinit;
};

pub const ether_phy = struct {
    pub const internal = @import("internal/ether_phy.zig");

    pub const ra8_ether_phy_open = abi.ra8_ether_phy_open;
    pub const ra8_ether_phy_close = abi.ra8_ether_phy_close;
    pub const ra8_ether_phy_mdio_read = abi.ra8_ether_phy_mdio_read;
    pub const ra8_ether_phy_mdio_write = abi.ra8_ether_phy_mdio_write;
    pub const ra8_ether_phy_auto_negotiate_start = abi.ra8_ether_phy_auto_negotiate_start;
    pub const ra8_ether_phy_link_status_get = abi.ra8_ether_phy_link_status_get;
};

pub const rmac_phy_drv = struct {
    pub const internal = @import("internal/rmac_phy_drv.zig");

    pub const speedOk = internal.speedOk;
    pub const ra8_rmac_phy_open = abi.ra8_rmac_phy_open;
    pub const ra8_rmac_phy_close = abi.ra8_rmac_phy_close;
    pub const ra8_rmac_phy_mdio_read = abi.ra8_rmac_phy_mdio_read;
    pub const ra8_rmac_phy_mdio_write = abi.ra8_rmac_phy_mdio_write;
    pub const ra8_rmac_phy_auto_negotiate_start = abi.ra8_rmac_phy_auto_negotiate_start;
    pub const ra8_rmac_phy_link_status_get = abi.ra8_rmac_phy_link_status_get;
    pub const ra8_rmac_phy_lsi_get = abi.ra8_rmac_phy_lsi_get;
};

test "ra8_ext_ic facade exposes all off-chip driver domains and external regs" {
    try std.testing.expectEqual(@as(u8, 0x36), regs.fuelgauge_max17048.addr_7b);
    try std.testing.expectEqual(@as(u8, 0x5D), regs.touch_gt911.addr_low);
    try std.testing.expect(@hasDecl(abi, "ra8_fuelgauge_open"));
    try std.testing.expect(@hasDecl(abi, "ra8_touch_open"));
    try std.testing.expect(@hasDecl(abi, "ra8_epaper_init"));
    try std.testing.expect(@hasDecl(abi, "fw_camera_ov5640_open"));
    try std.testing.expect(@hasDecl(abi, "ra8_ble_open"));
    try std.testing.expect(@hasDecl(abi, "ra8_sdcard_init"));
    try std.testing.expect(@hasDecl(abi, "ra8_ether_phy_open"));
    try std.testing.expect(@hasDecl(abi, "ra8_rmac_phy_open"));
    std.testing.refAllDecls(regs);
    std.testing.refAllDecls(fuelgauge);
    std.testing.refAllDecls(touch);
    std.testing.refAllDecls(epaper);
    std.testing.refAllDecls(ble);
    std.testing.refAllDecls(sdcard);
    std.testing.refAllDecls(ether_phy);
    std.testing.refAllDecls(rmac_phy_drv);
}

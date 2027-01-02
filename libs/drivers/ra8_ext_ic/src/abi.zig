//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coerced ABI surface for all off-chip IC drivers in `ra8_ext_ic`.

const common = @import("common.zig");
const fuelgauge_mod = @import("fuelgauge.zig");
const touch_mod = @import("touch.zig");
const epaper_mod = @import("epaper.zig");
const epaper_devinfo_mod = @import("epaper_devinfo.zig");
const epaper_geom_mod = @import("epaper_geom.zig");
const ov5640_open_mod = @import("camera_ov5640_open.zig");
const ble_mod = @import("ble.zig");
const sdcard_mod = @import("sdcard.zig");
const ether_phy_mod = @import("ether_phy.zig");
const rmac_phy_drv_mod = @import("rmac_phy_drv.zig");

pub const Err = u16;

// --- MAX17048 fuel gauge ---
pub inline fn ra8_fuelgauge_open(handle: ?*anyopaque, cfg: ?*const anyopaque) Err {
    const P = @typeInfo(@TypeOf(fuelgauge_mod.ra8_fuelgauge_open)).@"fn".param_types;
    return fuelgauge_mod.ra8_fuelgauge_open(common.coerceArg(P[0].?, handle), common.coerceArg(P[1].?, cfg));
}
pub inline fn ra8_fuelgauge_read(handle: ?*anyopaque, out: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(fuelgauge_mod.ra8_fuelgauge_read)).@"fn".param_types;
    return fuelgauge_mod.ra8_fuelgauge_read(common.coerceArg(P[0].?, handle), common.coerceArg(P[1].?, out));
}
pub inline fn ra8_fuelgauge_close(handle: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(fuelgauge_mod.ra8_fuelgauge_close)).@"fn".param_types;
    return fuelgauge_mod.ra8_fuelgauge_close(common.coerceArg(P[0].?, handle));
}

// --- GT911 capacitive touch ---
pub inline fn ra8_touch_open(cfg: ?*const anyopaque) Err {
    const P = @typeInfo(@TypeOf(touch_mod.ra8_touch_open)).@"fn".param_types;
    return touch_mod.ra8_touch_open(common.coerceArg(P[0].?, cfg));
}
pub inline fn ra8_touch_close() Err {
    return touch_mod.ra8_touch_close();
}
pub inline fn ra8_touch_attach_handler(fn_ptr: ?*const anyopaque, ctx: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(touch_mod.ra8_touch_attach_handler)).@"fn".param_types;
    return touch_mod.ra8_touch_attach_handler(common.coerceArg(P[0].?, fn_ptr), ctx);
}
pub inline fn ra8_touch_dispatch_irq() void {
    touch_mod.ra8_touch_dispatch_irq();
}
pub inline fn ra8_touch_read(out_points: ?*anyopaque, max_count: u8, got_count: ?*u8) Err {
    const P = @typeInfo(@TypeOf(touch_mod.ra8_touch_read)).@"fn".param_types;
    return touch_mod.ra8_touch_read(common.coerceArg(P[0].?, out_points), max_count, common.coerceArg(P[2].?, got_count));
}
pub inline fn ra8_touch_calibrate() Err {
    return touch_mod.ra8_touch_calibrate();
}
pub inline fn ra8_touch_test_decode(raw: ?*const anyopaque, n_points: u8, out_points: ?*anyopaque, max_count: u8, got_count: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(touch_mod.testDecode)).@"fn".param_types;
    return touch_mod.testDecode(
        common.coerceArg(P[0].?, raw),
        n_points,
        common.coerceArg(P[2].?, out_points),
        max_count,
        common.coerceArg(P[4].?, got_count),
    );
}

// --- IT8951 e-paper controller ---
pub inline fn ra8_epaper_init(cfg: ?*const anyopaque) Err {
    const P = @typeInfo(@TypeOf(epaper_mod.ra8_epaper_init)).@"fn".param_types;
    return epaper_mod.ra8_epaper_init(common.coerceArg(P[0].?, cfg));
}
pub inline fn ra8_epaper_bits_per_pixel(pf: u8) u8 {
    return epaper_geom_mod.ra8_epaper_bits_per_pixel(pf);
}
pub inline fn ra8_epaper_image_bytes(area: ?*const anyopaque, pf: u8, out_bytes: ?*usize) Err {
    const P = @typeInfo(@TypeOf(epaper_geom_mod.ra8_epaper_image_bytes)).@"fn".param_types;
    return epaper_geom_mod.ra8_epaper_image_bytes(common.coerceArg(P[0].?, area), pf, out_bytes);
}
pub inline fn ra8_epaper_area_is_aligned(area: ?*const anyopaque, pf: u8) bool {
    const P = @typeInfo(@TypeOf(epaper_geom_mod.ra8_epaper_area_is_aligned)).@"fn".param_types;
    return epaper_geom_mod.ra8_epaper_area_is_aligned(common.coerceArg(P[0].?, area), pf);
}
pub inline fn ra8_epaper_align_area(area: ?*anyopaque, pf: u8, panel_width: u16) Err {
    const P = @typeInfo(@TypeOf(epaper_geom_mod.ra8_epaper_align_area)).@"fn".param_types;
    return epaper_geom_mod.ra8_epaper_align_area(common.coerceArg(P[0].?, area), pf, panel_width);
}
pub inline fn ra8_epaper_waveform_cfg_for_lut(lut_version: ?*const anyopaque, out_cfg: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(epaper_geom_mod.ra8_epaper_waveform_cfg_for_lut)).@"fn".param_types;
    return epaper_geom_mod.ra8_epaper_waveform_cfg_for_lut(common.coerceArg(P[0].?, lut_version), common.coerceArg(P[1].?, out_cfg));
}
pub inline fn ra8_epaper_validate_cfg(cfg: ?*const anyopaque) Err {
    const P = @typeInfo(@TypeOf(epaper_geom_mod.ra8_epaper_validate_cfg)).@"fn".param_types;
    return epaper_geom_mod.ra8_epaper_validate_cfg(common.coerceArg(P[0].?, cfg));
}
pub inline fn ra8_epaper_geometry_agrees(info: ?*const anyopaque, cfg: ?*const anyopaque) bool {
    const P = @typeInfo(@TypeOf(epaper_geom_mod.ra8_epaper_geometry_agrees)).@"fn".param_types;
    return epaper_geom_mod.ra8_epaper_geometry_agrees(common.coerceArg(P[0].?, info), common.coerceArg(P[1].?, cfg));
}
pub inline fn ra8_epaper_dev_info(out_info: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(epaper_mod.ra8_epaper_dev_info)).@"fn".param_types;
    return epaper_mod.ra8_epaper_dev_info(common.coerceArg(P[0].?, out_info));
}
pub inline fn ra8_epaper_decode_dev_info(words: ?*const anyopaque, count: usize, out_info: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(epaper_devinfo_mod.ra8_epaper_decode_dev_info)).@"fn".param_types;
    return epaper_devinfo_mod.ra8_epaper_decode_dev_info(common.coerceArg(P[0].?, words), count, common.coerceArg(P[2].?, out_info));
}
pub inline fn ra8_epaper_get_vcom(out_mv: ?*u16) Err {
    return epaper_mod.ra8_epaper_get_vcom(out_mv);
}
pub inline fn ra8_epaper_set_vcom(mv: u16) Err {
    return epaper_mod.ra8_epaper_set_vcom(mv);
}
pub inline fn ra8_epaper_vcom_verified() bool {
    return epaper_mod.ra8_epaper_vcom_verified();
}
pub inline fn ra8_epaper_load_image(area: ?*const anyopaque, buf: ?[*]const u8, buf_len: usize, pf: u8, endian: u8) Err {
    const P = @typeInfo(@TypeOf(epaper_mod.ra8_epaper_load_image)).@"fn".param_types;
    return epaper_mod.ra8_epaper_load_image(common.coerceArg(P[0].?, area), buf, buf_len, pf, endian);
}
pub inline fn ra8_epaper_display_area(area: ?*const anyopaque, waveform: u8) Err {
    const P = @typeInfo(@TypeOf(epaper_mod.ra8_epaper_display_area)).@"fn".param_types;
    return epaper_mod.ra8_epaper_display_area(common.coerceArg(P[0].?, area), waveform);
}
pub inline fn ra8_epaper_sleep() Err {
    return epaper_mod.ra8_epaper_sleep();
}

// --- OV5640 + CEU open wrapper ---
pub inline fn fw_camera_ov5640_open(source: ?*anyopaque, state: ?*anyopaque, sensor: ?*anyopaque, mode: u8, cfg: ?*const anyopaque) Err {
    const P = @typeInfo(@TypeOf(ov5640_open_mod.fw_camera_ov5640_open)).@"fn".param_types;
    return ov5640_open_mod.fw_camera_ov5640_open(common.coerceArg(P[0].?, source), state, sensor, mode, cfg);
}

// --- External BLE HCI shim ---
pub inline fn ra8_ble_open(cfg: ?*const anyopaque) Err {
    const P = @typeInfo(@TypeOf(ble_mod.ra8_ble_open)).@"fn".param_types;
    return ble_mod.ra8_ble_open(common.coerceArg(P[0].?, cfg));
}
pub inline fn ra8_ble_close() Err {
    return ble_mod.ra8_ble_close();
}
pub inline fn ra8_ble_bind_transport(transport: ?*const anyopaque) Err {
    const P = @typeInfo(@TypeOf(ble_mod.ra8_ble_bind_transport)).@"fn".param_types;
    return ble_mod.ra8_ble_bind_transport(common.coerceArg(P[0].?, transport));
}
pub inline fn ra8_ble_unbind_transport() Err {
    return ble_mod.ra8_ble_unbind_transport();
}
pub inline fn ra8_ble_rx_push(h4_pkt: ?*const anyopaque, len: u16) Err {
    const P = @typeInfo(@TypeOf(ble_mod.ra8_ble_rx_push)).@"fn".param_types;
    return ble_mod.ra8_ble_rx_push(common.coerceArg(P[0].?, h4_pkt), len);
}
pub inline fn ra8_ble_hci_send_command(opcode: u16, params: ?*const anyopaque, params_len: u8) Err {
    const P = @typeInfo(@TypeOf(ble_mod.ra8_ble_hci_send_command)).@"fn".param_types;
    return ble_mod.ra8_ble_hci_send_command(opcode, common.coerceArg(P[1].?, params), params_len);
}
pub inline fn ra8_ble_hci_send_acl_data(handle: u16, payload: ?*const anyopaque, len: u16) Err {
    const P = @typeInfo(@TypeOf(ble_mod.ra8_ble_hci_send_acl_data)).@"fn".param_types;
    return ble_mod.ra8_ble_hci_send_acl_data(handle, common.coerceArg(P[1].?, payload), len);
}
pub inline fn ra8_ble_attach_event_handler(f: ?*const anyopaque, ctx: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(ble_mod.ra8_ble_attach_event_handler)).@"fn".param_types;
    return ble_mod.ra8_ble_attach_event_handler(common.coerceArg(P[0].?, f), ctx);
}
pub inline fn ra8_ble_attach_acl_handler(f: ?*const anyopaque, ctx: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(ble_mod.ra8_ble_attach_acl_handler)).@"fn".param_types;
    return ble_mod.ra8_ble_attach_acl_handler(common.coerceArg(P[0].?, f), ctx);
}
pub inline fn ra8_ble_dispatch() Err {
    return ble_mod.ra8_ble_dispatch();
}
pub inline fn ra8_ble_set_random_address(addr: ?*const anyopaque) Err {
    const P = @typeInfo(@TypeOf(ble_mod.ra8_ble_set_random_address)).@"fn".param_types;
    return ble_mod.ra8_ble_set_random_address(common.coerceArg(P[0].?, addr));
}
pub inline fn ra8_ble_set_advertising_data(data: ?*const anyopaque, len: u8) Err {
    const P = @typeInfo(@TypeOf(ble_mod.ra8_ble_set_advertising_data)).@"fn".param_types;
    return ble_mod.ra8_ble_set_advertising_data(common.coerceArg(P[0].?, data), len);
}
pub inline fn ra8_ble_set_advertising_enable(enable: u8) Err {
    return ble_mod.ra8_ble_set_advertising_enable(enable);
}
pub inline fn ra8_ble_scan_start(active: u8, interval: u16, window: u16) Err {
    return ble_mod.ra8_ble_scan_start(active, interval, window);
}

// --- SD card protocol state machine ---
pub inline fn ra8_sdcard_init(cfg: ?*const anyopaque) Err {
    const P = @typeInfo(@TypeOf(sdcard_mod.ra8_sdcard_init)).@"fn".param_types;
    return sdcard_mod.ra8_sdcard_init(common.coerceArg(P[0].?, cfg));
}
pub inline fn ra8_sdcard_read_blocks(lba: u32, buf: ?[*]u8, count: u32) Err {
    return sdcard_mod.ra8_sdcard_read_blocks(lba, buf, count);
}
pub inline fn ra8_sdcard_write_blocks(lba: u32, buf: ?[*]const u8, count: u32) Err {
    return sdcard_mod.ra8_sdcard_write_blocks(lba, buf, count);
}
pub inline fn ra8_sdcard_get_capacity(out_blocks: ?*u32) Err {
    return sdcard_mod.ra8_sdcard_get_capacity(out_blocks);
}
pub inline fn ra8_sdcard_get_type(out_type: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(sdcard_mod.ra8_sdcard_get_type)).@"fn".param_types;
    return sdcard_mod.ra8_sdcard_get_type(common.coerceArg(P[0].?, out_type));
}
pub inline fn ra8_sdcard_deinit() Err {
    return sdcard_mod.ra8_sdcard_deinit();
}

// --- Clause-22 external Ethernet PHY ---
pub inline fn ra8_ether_phy_open(cfg: ?*const anyopaque) Err {
    const P = @typeInfo(@TypeOf(ether_phy_mod.ra8_ether_phy_open)).@"fn".param_types;
    return ether_phy_mod.ra8_ether_phy_open(common.coerceArg(P[0].?, cfg));
}
pub inline fn ra8_ether_phy_close() Err {
    return ether_phy_mod.ra8_ether_phy_close();
}
pub inline fn ra8_ether_phy_mdio_read(reg_addr: u8, out_data: ?*u16) Err {
    return ether_phy_mod.ra8_ether_phy_mdio_read(reg_addr, out_data);
}
pub inline fn ra8_ether_phy_mdio_write(reg_addr: u8, data: u16) Err {
    return ether_phy_mod.ra8_ether_phy_mdio_write(reg_addr, data);
}
pub inline fn ra8_ether_phy_auto_negotiate_start() Err {
    return ether_phy_mod.ra8_ether_phy_auto_negotiate_start();
}
pub inline fn ra8_ether_phy_link_status_get(out: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(ether_phy_mod.ra8_ether_phy_link_status_get)).@"fn".param_types;
    return ether_phy_mod.ra8_ether_phy_link_status_get(common.coerceArg(P[0].?, out));
}

// --- RMAC external Ethernet PHY driver ---
pub inline fn ra8_rmac_phy_open(cfg: ?*const anyopaque) Err {
    const P = @typeInfo(@TypeOf(rmac_phy_drv_mod.ra8_rmac_phy_open)).@"fn".param_types;
    return rmac_phy_drv_mod.ra8_rmac_phy_open(common.coerceArg(P[0].?, cfg));
}
pub inline fn ra8_rmac_phy_close() Err {
    return rmac_phy_drv_mod.ra8_rmac_phy_close();
}
pub inline fn ra8_rmac_phy_mdio_read(reg_addr: u8, out_data: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(rmac_phy_drv_mod.ra8_rmac_phy_mdio_read)).@"fn".param_types;
    return rmac_phy_drv_mod.ra8_rmac_phy_mdio_read(reg_addr, common.coerceArg(P[1].?, out_data));
}
pub inline fn ra8_rmac_phy_mdio_write(reg_addr: u8, data: u16) Err {
    return rmac_phy_drv_mod.ra8_rmac_phy_mdio_write(reg_addr, data);
}
pub inline fn ra8_rmac_phy_auto_negotiate_start() Err {
    return rmac_phy_drv_mod.ra8_rmac_phy_auto_negotiate_start();
}
pub inline fn ra8_rmac_phy_link_status_get(out_link: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(rmac_phy_drv_mod.ra8_rmac_phy_link_status_get)).@"fn".param_types;
    return rmac_phy_drv_mod.ra8_rmac_phy_link_status_get(common.coerceArg(P[0].?, out_link));
}
pub inline fn ra8_rmac_phy_lsi_get(out_lsi: ?*anyopaque) Err {
    const P = @typeInfo(@TypeOf(rmac_phy_drv_mod.ra8_rmac_phy_lsi_get)).@"fn".param_types;
    return rmac_phy_drv_mod.ra8_rmac_phy_lsi_get(common.coerceArg(P[0].?, out_lsi));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB CDC-ACM descriptor frameworks for the secure-only USB-HS echo app.

pub const k_ra8_ok: u16 = 0;
pub const k_ra8_usb_desc_framework_bytes_max: usize = 128;
pub const k_ra8_usb_desc_strings_bytes_max: usize = 204;
pub const k_ra8_usb_desc_langid_bytes: usize = 2;

const k_ra8_usb_desc_langid_en_us: u16 = 0x0409;
const k_ra8_usb_class_cdc_acm: u8 = 1;

pub const Ra8UsbDescDevice = extern struct {
    vid: u16 = 0,
    pid: u16 = 0,
    bcd_device: u16 = 0,
    manufacturer: [*:0]const u8,
    product: [*:0]const u8,
    serial: [*:0]const u8,
    langid: u16 = 0,
    max_power_ma: u16 = 0,
    self_powered: bool = false,
    remote_wakeup: bool = false,
};

pub const Ra8UsbDescCdcAcm = extern struct {
    notify_ep: u8 = 0,
    notify_bytes: u16 = 0,
    notify_interval_ms: u8 = 0,
    out_ep: u8 = 0,
    in_ep: u8 = 0,
    data_bytes: u16 = 0,
    high_speed: bool = false,
};

pub const Ra8UsbDescHid = extern struct {
    in_ep: u8 = 0,
    data_bytes: u16 = 0,
    poll_interval_ms: u8 = 0,
    report_bytes: u16 = 0,
    boot_interface: bool = false,
    protocol: u8 = 0,
};

pub const Ra8UsbDescMsc = extern struct {
    in_ep: u8 = 0,
    out_ep: u8 = 0,
    data_bytes: u16 = 0,
    high_speed: bool = false,
};

pub const Ra8UsbDescDfu = extern struct {
    can_download: bool = false,
    can_upload: bool = false,
    manifestation_tolerant: bool = false,
    will_detach: bool = false,
    dfu_mode: bool = false,
    detach_timeout_ms: u16 = 0,
    transfer_bytes: u16 = 0,
    bcd_dfu: u16 = 0,
};

pub const Ra8UsbClass = extern struct {
    kind: u8 = 0,
    payload: extern union {
        cdc_acm: Ra8UsbDescCdcAcm,
        hid: Ra8UsbDescHid,
        msc: Ra8UsbDescMsc,
        dfu: Ra8UsbDescDfu,
    },
};

pub const Ra8UsbDeviceCfg = extern struct {
    desc: *const Ra8UsbDescDevice,
    classes: [*]const Ra8UsbClass,
    class_count: u8 = 0,
};

pub const Ra8UsbDeviceFrameworks = extern struct {
    device: [*]u8,
    device_cap: u32 = 0,
    device_len: u32 = 0,
    strings: [*]u8,
    strings_cap: u32 = 0,
    strings_len: u32 = 0,
    langid: [*]u8,
    langid_cap: u32 = 0,
    langid_len: u32 = 0,
};

extern fn ra8_usb_device_compose(cfg: *const Ra8UsbDeviceCfg, fw: *Ra8UsbDeviceFrameworks) callconv(.c) u16;

const k_demo_usb_device = Ra8UsbDescDevice{
    .vid = 0x1209,
    .pid = 0x000C,
    .bcd_device = 0x0100,
    .manufacturer = "Brighton Sikarskie",
    .product = "RA8D2 HS CDC Echo",
    .serial = "RA8D2-CDC-002",
    .langid = k_ra8_usb_desc_langid_en_us,
    .max_power_ma = 100,
    .self_powered = false,
    .remote_wakeup = false,
};

const k_demo_usb_cdc_fs = Ra8UsbDescCdcAcm{
    .notify_ep = 0x83,
    .notify_bytes = 8,
    .notify_interval_ms = 255,
    .out_ep = 0x02,
    .in_ep = 0x81,
    .data_bytes = 64,
    .high_speed = false,
};

const k_demo_usb_cdc_hs = Ra8UsbDescCdcAcm{
    .notify_ep = 0x83,
    .notify_bytes = 8,
    .notify_interval_ms = 8,
    .out_ep = 0x02,
    .in_ep = 0x81,
    .data_bytes = 512,
    .high_speed = true,
};

pub var s_device_framework_fs: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
pub var s_device_framework_hs: [k_ra8_usb_desc_framework_bytes_max]u8 = @splat(0);
pub var s_string_framework: [k_ra8_usb_desc_strings_bytes_max]u8 = @splat(0);
pub var s_language_id_framework: [k_ra8_usb_desc_langid_bytes]u8 = @splat(0);
pub var s_device_framework_fs_len: u32 = 0;
pub var s_device_framework_hs_len: u32 = 0;
pub var s_string_framework_len: u32 = 0;
pub var s_language_id_framework_len: u32 = 0;

pub fn buildFrameworks() u16 {
    const cdc_fs = [_]Ra8UsbClass{.{ .kind = k_ra8_usb_class_cdc_acm, .payload = .{ .cdc_acm = k_demo_usb_cdc_fs } }};
    const cdc_hs = [_]Ra8UsbClass{.{ .kind = k_ra8_usb_class_cdc_acm, .payload = .{ .cdc_acm = k_demo_usb_cdc_hs } }};
    var cfg = Ra8UsbDeviceCfg{
        .desc = &k_demo_usb_device,
        .classes = &cdc_fs,
        .class_count = 1,
    };
    var fw = Ra8UsbDeviceFrameworks{
        .device = &s_device_framework_fs,
        .device_cap = s_device_framework_fs.len,
        .strings = &s_string_framework,
        .strings_cap = s_string_framework.len,
        .langid = &s_language_id_framework,
        .langid_cap = s_language_id_framework.len,
    };
    var err = ra8_usb_device_compose(&cfg, &fw);
    if (err != k_ra8_ok) return err;
    s_device_framework_fs_len = fw.device_len;

    cfg.classes = &cdc_hs;
    fw.device = &s_device_framework_hs;
    fw.device_cap = s_device_framework_hs.len;
    err = ra8_usb_device_compose(&cfg, &fw);
    if (err != k_ra8_ok) return err;
    s_device_framework_hs_len = fw.device_len;
    s_string_framework_len = fw.strings_len;
    s_language_id_framework_len = fw.langid_len;
    return k_ra8_ok;
}

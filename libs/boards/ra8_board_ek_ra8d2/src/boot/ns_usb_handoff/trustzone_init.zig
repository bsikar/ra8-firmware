//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Single-core TrustZone bring-up for a RAM-resident NS image (bit[28]=1 IDAU
//! aliases; SRAM2 split via runtime `SRAMSABAR2`, no option-byte writes).
//! [Ring 1 / Boot] {World: S}
//!
//! Gate: `boot_options.trust_zone` (maps `RA8_TRUSTZONE_ENABLE`).
//! Safety: validates non-empty veneer bounds before building region 0 and
//! latches any `ra8_tz_secure_boot_jump_ns` denial in `g_tz_jump_ns_err`.

const boot_options = @import("boot_options");
const fw_core = @import("fw_core");
const hal_abi = @import("ra8_hal").abi;
const ra8_board = @import("ra8_board");
const tz_boot = @import("ra8_tz_secure_boot");

/// `ra8_err_t` is `enum : uint16_t`; 0 is success.
const ErrCode = u16;

// Fixed NS-image addresses matching libs/boards/ra8_board_ek_ra8d2/ld/ns_memory_map.zon.
const ns_load_base: usize = 0x02080000; // Secure MRAM LMA.
const ns_ospi_run_base: usize = 0x90000000; // OSPI0 CS1 XIP window (separate CS1 aperture, not a bit[28] NS alias of CS0 at 0x8000_0000).
const ns_sram_run_base: usize = 0x32100000; // SRAM2 NS alias VMA.
const ns_run_base: usize = if (boot_options.ns_xip) ns_ospi_run_base else ns_sram_run_base;
const ns_copy_size: usize = 0x00040000; // 256 KB LMA->VMA window.

const psarb_addr: usize = 0x40204004; // PSCU PSARB (peripheral S/NS attr).
const psarc_addr: usize = 0x40204008; // PSCU PSARC (peripheral S/NS attr).

const sau_granule_mask: u32 = 0xFFFFFFE0; // 32-byte SAU quantum.
const psarb_usbfs_ns: u32 = 0x00000800; // PSARB11: USBFS0 NS.
const psarb_usbhs_ns: u32 = 0x00001000; // PSARB12: USBHS NS.
const psarb_usb_ns: u32 = 0x00001800; // PSARB11|12: both USB ctrls NS.
const psarc_sdhi_ns: u32 = 0x00001800; // PSARC11|12: SDHI1 and SDHI0 NS.

// EK-RA8D2 USB pin codes `(port << 8) | pin` (UM Table 22 / USB-FS J11).
const usb_pin_vbus: u16 = 0x0407; // P4_07 FS VBUS.
const usb_pin_vbusen: u16 = 0x0500; // P5_00 FS role.
const usb_pin_dp: u16 = 0x080E; // P8_14 FS D+.
const usb_pin_dm: u16 = 0x080F; // P8_15 FS D-.
const usb_pin_hs_vbus: u16 = 0x0408; // P4_08 HS VBUS.
const usb_pin_hs_pwr: u16 = 0x0D07; // PD07 J7 pwr.

const psel_usb_fs: u32 = 0x13;
const psel_usb_hs: u32 = 0x14;
const level_low: u8 = 0;
const level_high: u8 = 1;
const err_invalid_state: u16 = 0x104;
const err_busy: u16 = 0x109;

fn ra8_tz_partition_apply(partition: *const TzPartition) ErrCode {
    return tz_boot.abi.ra8_tz_partition_apply(@ptrCast(partition));
}
fn ra8_tz_psar_set_ns(psar_addr: usize, ns_mask: u32, out_seen: *u32) ErrCode {
    return tz_boot.abi.ra8_tz_psar_set_ns(psar_addr, ns_mask, out_seen);
}
fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) ErrCode {
    return hal_abi.ra8_pfs_route_peripheral(pin, psel, owner);
}
fn ra8_gpio_output_init(pin: u16, init_level: u8) ErrCode {
    return hal_abi.ra8_gpio_output_init(pin, init_level);
}
fn ra8_pin_validator_reset() void {
    fw_core.pin_validator.reset();
}
fn ra8_cgc_usbhs_pll_enable() ErrCode {
    return hal_abi.ra8_cgc_usbhs_pll_enable();
}
fn ra8_board_io_expander_set_usbhs_host_mode() ErrCode {
    return ra8_board.io_expander.setUsbhsHostMode();
}
fn ra8_tz_secure_boot_jump_ns(ns_vector_table: *const u32) ErrCode {
    return tz_boot.abi.ra8_tz_secure_boot_jump_ns(@ptrCast(ns_vector_table));
}

const SauRegion = extern struct {
    base: usize,
    size: u32,
    attr: u8,
};

const TzPartition = extern struct {
    sau_regions: [*]const SauRegion,
    sram_boundary: ?[*]const u32,
    sau_region_count: u8,
    sau_all_ns: bool,
};

const sau_attr_ns: u8 = 0;
const sau_attr_nsc: u8 = 1;
const sau_region_granule: u32 = 32;
const sram_bank_count: usize = 4;

extern const g_ra8_ls_sgstubs_start: u32;
extern const g_ra8_ls_sgstubs_end: u32;

// J-Link probe globals inspected on bench halts.
/// Confirmed PSARB readback after USBFS0/USBHS NS delegation (HUM p3301).
export var g_tz_usb_psarb_readback: u32 = 0;
export var g_tz_usb_psarb_err: u32 = 0;
export var g_tz_usb_pins_err: u32 = 0;
/// Separate from `g_tz_usb_pins_err`: RIIC1 BBSY can persist across warm resets.
export var g_tz_usb_expander_err: u32 = 0;
/// Non-zero only if `ra8_tz_secure_boot_jump_ns` refused to branch.
export var g_tz_jump_ns_err: u32 = 0;

// IDAU-NS aliases (HUM p3267) and SRAMSABAR boundaries putting SRAM2 [0x10_0000, 0x18_0000) NS.
const ns_code_base: u32 = 0x10000000;
const ns_code_size: u32 = 0x10000000;
const ns_sram_base: u32 = 0x30000000;
const ns_sram_size: u32 = 0x10000000;
const ns_per_base: u32 = 0x50000000;
const ns_per_size: u32 = 0x90000000;
// RA8D2 4-bank SRAMSABAR0..3: SRAM0..1 Secure, SRAM2 [0x10_0000, 0x18_0000) NS, SRAM3 Secure.
const sramsabar_ra8d2 = [sram_bank_count]u32{
    0x00080000, // SRAM0 (512 KiB) all Secure.
    0x00100000, // SRAM1 (512 KiB) all Secure.
    0x00100000, // SRAM2 (512 KiB) all NS.
    0x001A0000, // SRAM3 (128 KiB) all Secure.
};
// RA8P1 2-bank SRAMSABAR0..1: SRAM0 (1024 KiB) all Secure, SRAM1 (640 KiB) NS; slots 2..3 unused.
const sramsabar_ra8p1 = [sram_bank_count]u32{
    0x00100000, // SRAM0 (1024 KiB) all Secure.
    0x00100000, // SRAM1 (640 KiB) NS from 0x10_0000.
    0x00000000, // Unused on RA8P1 (2-bank SRAM).
    0x00000000, // Unused on RA8P1 (2-bank SRAM).
};

/// Do not wrap in `RA8_PROTECTED_WRITE`: `ra8_tz_partition_apply` owns PRC4.
fn tzPartitionApply() ErrCode {
    const nsc_start: usize = @intFromPtr(&g_ra8_ls_sgstubs_start) & @as(usize, sau_granule_mask);
    const nsc_end: usize = @intFromPtr(&g_ra8_ls_sgstubs_end);
    if (nsc_end <= nsc_start) {
        return err_invalid_state;
    }
    const nsc_last: usize = (nsc_end - 1) & @as(usize, sau_granule_mask);
    const nsc_base: u32 = @intCast(nsc_start);
    const nsc_size: u32 = @intCast((nsc_last - nsc_start) + sau_region_granule);

    const regions = [_]SauRegion{
        .{ .base = nsc_base, .size = nsc_size, .attr = sau_attr_nsc },
        .{ .base = ns_code_base, .size = ns_code_size, .attr = sau_attr_ns },
        .{ .base = ns_sram_base, .size = ns_sram_size, .attr = sau_attr_ns },
        .{ .base = ns_per_base, .size = ns_per_size, .attr = sau_attr_ns },
    };

    const sram_boundary = if (boot_options.is_ra8p1) sramsabar_ra8p1 else sramsabar_ra8d2;

    const partition = TzPartition{
        .sau_regions = &regions,
        .sram_boundary = &sram_boundary,
        .sau_region_count = regions.len,
        .sau_all_ns = false,
    };
    return ra8_tz_partition_apply(&partition);
}

fn tzCopyNsImage() void {
    const src_start: usize = ns_load_base;
    const src_end: usize = src_start + ns_copy_size;
    var dst: usize = ns_run_base;
    var src: usize = src_start;
    while (src < src_end) : (src += 4) {
        const dst_p: *volatile u32 = @ptrFromInt(dst);
        const src_p: *const volatile u32 = @ptrFromInt(src);
        dst_p.* = src_p.*;
        dst += 4;
    }
}

fn tzUsbRoutePins() ErrCode {
    // Reset stale validator claims surviving warm resets (SRAM survives SYSRESETREQ).
    ra8_pin_validator_reset();

    var err = ra8_pfs_route_peripheral(usb_pin_vbus, psel_usb_fs, "tz_usb.fs_vbus");
    if (err == 0) {
        err = ra8_gpio_output_init(usb_pin_vbusen, level_low);
    }
    if (err == 0) {
        err = ra8_pfs_route_peripheral(usb_pin_dp, psel_usb_fs, "tz_usb.fs_dp");
    }
    if (err == 0) {
        err = ra8_pfs_route_peripheral(usb_pin_dm, psel_usb_fs, "tz_usb.fs_dm");
    }
    if (err == 0) {
        err = ra8_gpio_output_init(usb_pin_hs_pwr, level_high);
    }
    if (err == 0) {
        err = ra8_pfs_route_peripheral(usb_pin_hs_vbus, psel_usb_hs, "tz_usb.hs_vbus");
    }
    // Warm resets leave the USBHS UTMI PLL locked; `err_busy` means already running.
    if (err == 0) {
        const pll_err = ra8_cgc_usbhs_pll_enable();
        if (pll_err != 0 and pll_err != err_busy) {
            err = pll_err;
        }
    }
    return err;
}

fn tzUsbMarkNs() void {
    var seen: u32 = 0;
    const err = ra8_tz_psar_set_ns(psarb_addr, psarb_usb_ns, &seen);
    g_tz_usb_psarb_readback = seen;
    g_tz_usb_psarb_err = err;

    var seen_c: u32 = 0;
    _ = ra8_tz_psar_set_ns(psarc_addr, psarc_sdhi_ns, &seen_c);
}

fn tzUsbHandoffPrepare() void {
    const pins_err = tzUsbRoutePins();
    g_tz_usb_pins_err = pins_err;

    // Best-effort: RIIC1 BBSY can persist across warm reset while the external
    // PI4IOE latches host mode. Do not retry (second call faults pin validator).
    const exp_err = ra8_board_io_expander_set_usbhs_host_mode();
    g_tz_usb_expander_err = exp_err;

    tzUsbMarkNs();
}

pub fn trustzoneInit() void {
    if (!boot_options.trust_zone) return;

    tzUsbHandoffPrepare();

    if (tzPartitionApply() != 0) {
        return;
    }

    // Under `ns_xip`, enable OSPI XIP and map the OSPI NS alias in SAU before BLXNS.
    if (!boot_options.ns_xip) {
        tzCopyNsImage();
    }

    // PRIMASK_S masks NS exceptions too and cannot be cleared by NS code.
    asm volatile ("cpsie i" ::: .{ .memory = true });

    const jump_err = ra8_tz_secure_boot_jump_ns(@ptrFromInt(ns_run_base));
    if (jump_err != 0) {
        g_tz_jump_ns_err = jump_err;
        return;
    }
}

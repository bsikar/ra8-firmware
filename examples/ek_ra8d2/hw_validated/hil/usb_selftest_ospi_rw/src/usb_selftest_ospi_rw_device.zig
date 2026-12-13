//! OSPI flash provisioning helper for usb_selftest_ospi_rw.

const abi = @import("usb_abi.zig");

var s_dbg_ospi_prov: u32 = abi.k_ospirw_no_mismatch;
var s_dbg_ospi_id: u32 = 0;

pub fn ospiProvision() u16 {
    _ = abi.ra8_board_io_expander_set_octospi_active();
    var err = abi.ra8_board_xspi_pins_init();
    if (err != abi.k_ra8_ok_u16) {
        @as(*volatile u32, &s_dbg_ospi_prov).* = err;
        return err;
    }
    err = abi.ra8_xspi_init(abi.k_ospirw_instance, abi.k_ra8_xspi_lio_1s1s1s);
    if (err != abi.k_ra8_ok_u16) {
        @as(*volatile u32, &s_dbg_ospi_prov).* = err;
        return err;
    }
    var id: u32 = 0;
    _ = abi.ra8_xspi_flash_read_id(abi.k_ospirw_instance, &id);
    @as(*volatile u32, &s_dbg_ospi_id).* = id;
    const windows = (abi.k_ospirw_sectors * abi.k_ospirw_block_size) / abi.k_ospirw_erase_sector;
    for (0..windows) |e| {
        const addr = abi.k_ospirw_offset + (@as(u32, @intCast(e)) * abi.k_ospirw_erase_sector);
        err = abi.ra8_xspi_flash_erase_sector(abi.k_ospirw_instance, addr);
        if (err != abi.k_ra8_ok_u16) {
            @as(*volatile u32, &s_dbg_ospi_prov).* = err;
            return err;
        }
    }
    @as(*volatile u32, &s_dbg_ospi_prov).* = 0;
    return abi.k_ra8_ok_u16;
}

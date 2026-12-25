//! SMBus 3.2 WHO_AM_I probe against LSM6DSO over I3C-in-I2C-compat.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");

const k_uart_baud: u32 = 115200;
const k_bus_hz: u32 = 100000;
const k_iic_chan: u8 = 0;
const k_lsm_addr: u8 = 0x6B;
const k_reg_whoami: u8 = 0x0F;
const k_whoami_val: u8 = 0x6C;
const k_ra8_ok: u16 = core.err.ok;
const k_ra8_err_hw_init_failed: u16 = 513;
const k_ra8_psel_iic: u8 = 7;
const k_ra8_i3c_mode_i2c: u8 = 1;
const k_pin_scl: u16 = 1292;
const k_pin_sda: u16 = 1291;

const ra8_err_t = core.ra8_err_t;
const ra8_board_bringup_cfg_t = board.bringup.Cfg;
const ra8_board_bringup_out_t = board.bringup.Rates;
const ra8_i3c_cfg_t = extern struct { mode: u8 = 0, bus_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_io_i2c_bus_t = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const ra8_i2c_bus_ops_t = extern struct { write: ?*const anyopaque = null, read: ?*const anyopaque = null, transfer: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const ra8_smbus_cfg_t = extern struct { bus: ra8_i2c_bus_ops_t = .{}, pec_enabled: bool = false };

extern fn ra8_smbus_init(cfg: *const ra8_smbus_cfg_t) callconv(.c) ra8_err_t;
extern fn ra8_smbus_read_byte_data(target_7b: u8, cmd: u8, out_data: *u8) callconv(.c) ra8_err_t;
extern fn ra8_smbus_send_byte(target_7b: u8, data: u8) callconv(.c) ra8_err_t;
extern fn ra8_smbus_receive_byte(target_7b: u8, out_data: *u8) callconv(.c) ra8_err_t;

var s_bus: ra8_io_i2c_bus_t = .{};

fn puts(msg: []const u8) void {
    _ = board.console.write(msg);
}

fn panicHalt(msg: []const u8) noreturn {
    puts(msg);
    asm volatile ("bkpt #0");
    while (true) asm volatile ("wfi");
}

fn printHex8(val: u8) void {
    const k_hex = "0123456789ABCDEF";
    const buf = [2]u8{ k_hex[val >> 4], k_hex[val & 0xF] };
    puts(&buf);
}

fn pinsInit() ra8_err_t {
    if (hal.abi.ra8_pfs_route_peripheral(k_pin_scl, k_ra8_psel_iic, "smbus.scl1") != k_ra8_ok) return k_ra8_err_hw_init_failed;
    return hal.abi.ra8_pfs_route_peripheral(k_pin_sda, k_ra8_psel_iic, "smbus.sda1");
}

pub fn main() void {
    const bcfg = ra8_board_bringup_cfg_t{ .console_baud = k_uart_baud };
    var bout = ra8_board_bringup_out_t{};
    if (board.bringup.run(&bcfg, &bout) != k_ra8_ok) panicHalt("smbus: FAIL bringup\r\n");
    if (pinsInit() != k_ra8_ok) panicHalt("smbus: FAIL bringup\r\n");
    hal.isr.enableGlobals();
    puts("smbus: boot\r\n");
    const iic_cfg = ra8_i3c_cfg_t{ .mode = k_ra8_i3c_mode_i2c, .bus_hz = k_bus_hz, .pclka_hz = bout.pclka_hz };
    var bus_ops = ra8_i2c_bus_ops_t{};
    if (hal.abi.ra8_i3c_init(k_iic_chan, &iic_cfg) != k_ra8_ok or
        io.abi.ra8_io_i2c_bus_bind_i3c(&s_bus, k_iic_chan) != k_ra8_ok or
        io.abi.ra8_io_i2c_bus_as_ops(&s_bus, &bus_ops) != k_ra8_ok)
    {
        panicHalt("smbus: FAIL init\r\n");
    }
    const smbus_cfg = ra8_smbus_cfg_t{ .bus = bus_ops, .pec_enabled = false };
    if (ra8_smbus_init(&smbus_cfg) != k_ra8_ok) panicHalt("smbus: FAIL init\r\n");
    var a: u8 = 0;
    var b: u8 = 0;
    if (ra8_smbus_read_byte_data(k_lsm_addr, k_reg_whoami, &a) != k_ra8_ok or
        ra8_smbus_send_byte(k_lsm_addr, k_reg_whoami) != k_ra8_ok or
        ra8_smbus_receive_byte(k_lsm_addr, &b) != k_ra8_ok)
    {
        panicHalt("smbus: NAK (no LSM6DSO)\r\n");
    }
    if (a != k_whoami_val or b != k_whoami_val) panicHalt("smbus: BAD WHO_AM_I\r\n");
    puts("smbus: whoami=");
    printHex8(a);
    puts(" sendrecv=");
    printHex8(b);
    puts(" PASS\r\n");
    while (true) asm volatile ("wfi");
}

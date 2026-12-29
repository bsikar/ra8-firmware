//! SMBus 3.2 WHO_AM_I probe against LSM6DSO over I3C-in-I2C-compat.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");

const uart_baud: u32 = 115200;
const bus_hz_val: u32 = 100000;
const iic_chan: u8 = 0;
const lsm_addr: u8 = 0x6B;
const reg_whoami: u8 = 0x0F;
const whoami_val: u8 = 0x6C;
const hw_init_failed: u16 = 513;
const ra8_psel_iic: u8 = 7;
const ra8_i3c_mode_i2c: u8 = 1;
const pin_scl: u16 = 1292;
const pin_sda: u16 = 1291;

const Ra8Err = core.err.Err;
const Ra8BoardBringupCfg = board.bringup.Cfg;
const Ra8BoardBringupOut = board.bringup.Rates;
const Ra8I3cCfg = extern struct { mode: u8 = 0, bus_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8IoI2cBus = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const Ra8I2cBusOps = extern struct { write: ?*const anyopaque = null, read: ?*const anyopaque = null, transfer: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const Ra8SmbusCfg = extern struct { bus: Ra8I2cBusOps = .{}, pec_enabled: bool = false };

fn ra8_smbus_init(cfg: *const Ra8SmbusCfg) Ra8Err {
    return hal.abi.ra8_smbus_init(cfg);
}
fn ra8_smbus_read_byte_data(target_7b: u8, cmd: u8, out_data: *u8) Ra8Err {
    return hal.abi.ra8_smbus_read_byte_data(target_7b, cmd, out_data);
}
fn ra8_smbus_send_byte(target_7b: u8, data: u8) Ra8Err {
    return hal.abi.ra8_smbus_send_byte(target_7b, data);
}
fn ra8_smbus_receive_byte(target_7b: u8, out_data: *u8) Ra8Err {
    return hal.abi.ra8_smbus_receive_byte(target_7b, out_data);
}

var bus_state: Ra8IoI2cBus = .{};

fn puts(msg: []const u8) void {
    _ = board.console.write(msg);
}

fn panicHalt(msg: []const u8) noreturn {
    puts(msg);
    asm volatile ("bkpt #0");
    while (true) asm volatile ("wfi");
}

fn printHex8(val: u8) void {
    const hex = "0123456789ABCDEF";
    const buf = [2]u8{ hex[val >> 4], hex[val & 0xF] };
    puts(&buf);
}

fn pinsInit() Ra8Err {
    if (hal.abi.ra8_pfs_route_peripheral(pin_scl, ra8_psel_iic, "smbus.scl1") != core.err.ok) return hw_init_failed;
    return hal.abi.ra8_pfs_route_peripheral(pin_sda, ra8_psel_iic, "smbus.sda1");
}

pub fn main() void {
    const bcfg = Ra8BoardBringupCfg{ .console_baud = uart_baud };
    var bout = Ra8BoardBringupOut{};
    if (board.bringup.run(&bcfg, &bout) != core.err.ok) panicHalt("smbus: FAIL bringup\r\n");
    if (pinsInit() != core.err.ok) panicHalt("smbus: FAIL bringup\r\n");
    hal.isr.enableGlobals();
    puts("smbus: boot\r\n");
    const iic_cfg = Ra8I3cCfg{ .mode = ra8_i3c_mode_i2c, .bus_hz = bus_hz_val, .pclka_hz = bout.pclka_hz };
    var bus_ops = Ra8I2cBusOps{};
    if (hal.abi.ra8_i3c_init(iic_chan, &iic_cfg) != core.err.ok or
        io.abi.ra8_io_i2c_bus_bind_i3c(&bus_state, iic_chan) != core.err.ok or
        io.abi.ra8_io_i2c_bus_as_ops(&bus_state, &bus_ops) != core.err.ok)
    {
        panicHalt("smbus: FAIL init\r\n");
    }
    const smbus_cfg = Ra8SmbusCfg{ .bus = bus_ops, .pec_enabled = false };
    if (ra8_smbus_init(&smbus_cfg) != core.err.ok) panicHalt("smbus: FAIL init\r\n");
    var a: u8 = 0;
    var b: u8 = 0;
    if (ra8_smbus_read_byte_data(lsm_addr, reg_whoami, &a) != core.err.ok or
        ra8_smbus_send_byte(lsm_addr, reg_whoami) != core.err.ok or
        ra8_smbus_receive_byte(lsm_addr, &b) != core.err.ok)
    {
        panicHalt("smbus: NAK (no LSM6DSO)\r\n");
    }
    if (a != whoami_val or b != whoami_val) panicHalt("smbus: BAD WHO_AM_I\r\n");
    puts("smbus: whoami=");
    printHex8(a);
    puts(" sendrecv=");
    printHex8(b);
    puts(" PASS\r\n");
    while (true) asm volatile ("wfi");
}

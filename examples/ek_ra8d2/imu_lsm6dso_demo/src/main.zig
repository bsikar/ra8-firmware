// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! LSM6DSO 6-DoF IMU bring-up demo over IIC_B.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");
const lsm6dso = @import("fw_lsm6dso");

const imu_decimal_base: u32 = 10;
const imu_demo_baud: u32 = 115200;
const imu_demo_period_ms: u32 = 250;
const imu_demo_bus_hz: u32 = 100000;
const imu_demo_iic_channel: u8 = 0;
const imu_demo_pin_scl: u16 = 1292;
const imu_demo_pin_sda: u16 = 1291;
const imu_demo_int_str_cap: usize = 8;

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_board_led1: u8 = board.leds.led1;
const k_ra8_board_led2: u8 = board.leds.led2;
const k_ra8_psel_iic: u8 = 7;
const k_ra8_i3c_mode_i2c: u8 = 1;
const lsm6dso_who_am_i_value: u8 = 0x6C;
const lsm6dso_i2c_addr_sa0_high: u8 = 0x6B;
const lsm6dso_xl_fs_2g: u8 = 0x00;
const lsm6dso_g_fs_250dps: u8 = 0x01;
const lsm6dso_odr_104hz: u8 = 0x04;

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;

const I3cCfg = extern struct {
    mode: u8 = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const IoI2cBus = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const I2cBusOps = extern struct {
    write: ?*const anyopaque = null,
    read: ?*const anyopaque = null,
    transfer: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const Lsm6dsoI2cCtx = lsm6dso.I2cCtx;
const Lsm6dsoBus = lsm6dso.Bus;
const Lsm6dso = lsm6dso.Device;
const Lsm6dsoXyz = lsm6dso.Xyz;

const banner_ok = "lsm6dso: who_am_i=0x6c\r\n";
const banner_bad = "lsm6dso: who_am_i mismatch\r\n";
const banner_nak = "lsm6dso: I2C NAK\r\n";
const banner_err = "lsm6dso: read error\r\n";

var imu_bus: IoI2cBus = .{};
var imu_ctx: Lsm6dsoI2cCtx = .{};

fn imuDemoPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn imuDemoI32ToDec(value: i32, out: *[imu_demo_int_str_cap]u8) usize {
    var tmp: [imu_demo_int_str_cap]u8 = @splat(0);
    var n: usize = 0;
    var neg = false;
    var v = value;
    if (v < 0) {
        neg = true;
        v = -v;
    }
    if (v == 0) {
        tmp[n] = '0';
        n += 1;
    } else {
        while (v > 0 and n < imu_demo_int_str_cap) {
            const uv: u32 = @intCast(v);
            tmp[n] = '0' + @as(u8, @intCast(uv % imu_decimal_base));
            n += 1;
            v = @intCast(uv / imu_decimal_base);
        }
    }
    if (neg and n < imu_demo_int_str_cap) {
        tmp[n] = '-';
        n += 1;
    }
    for (0..n) |i| {
        out[i] = tmp[n - 1 - i];
    }
    if (n < imu_demo_int_str_cap) out[n] = 0;
    return n;
}

fn imuDemoTx(bytes: []const u8) void {
    if (bytes.len == 0) return;
    _ = board.console.write(bytes);
}

fn imuDemoEmitKv(label: []const u8, value: i32) void {
    var buf: [imu_demo_int_str_cap]u8 = @splat(0);
    imuDemoTx(label);
    const n = imuDemoI32ToDec(value, &buf);
    imuDemoTx(buf[0..n]);
}

fn imuDemoSetupOrHalt() void {
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) imuDemoPanicHalt();
    const pclka_hz = bringup_out.pclka_hz;
    if (hal.abi.ra8_pfs_route_peripheral(imu_demo_pin_scl, k_ra8_psel_iic, "imu_demo.scl1") != k_ra8_ok) imuDemoPanicHalt();
    if (hal.abi.ra8_pfs_route_peripheral(imu_demo_pin_sda, k_ra8_psel_iic, "imu_demo.sda1") != k_ra8_ok) imuDemoPanicHalt();
    if (board.console.init(imu_demo_baud) != k_ra8_ok) imuDemoPanicHalt();

    const iic_cfg = I3cCfg{
        .mode = k_ra8_i3c_mode_i2c,
        .bus_hz = imu_demo_bus_hz,
        .pclka_hz = pclka_hz,
    };
    if (hal.abi.ra8_i3c_init(imu_demo_iic_channel, &iic_cfg) != k_ra8_ok) imuDemoPanicHalt();
    if (board.leds.init(k_ra8_board_led1) != k_ra8_ok) imuDemoPanicHalt();
    if (board.leds.init(k_ra8_board_led2) != k_ra8_ok) imuDemoPanicHalt();
}

fn imuDemoCheckWhoAmI(dev: *Lsm6dso) void {
    var who: u8 = 0;
    if (lsm6dso.whoAmI(dev, &who) != k_ra8_ok) {
        imuDemoTx(banner_nak);
        _ = board.leds.on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }
    if (who != lsm6dso_who_am_i_value) {
        imuDemoTx(banner_bad);
        _ = board.leds.on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }
    imuDemoTx(banner_ok);
}

fn imuDemoConfigure(dev: *Lsm6dso) void {
    if (lsm6dso.setAccelRange(dev, lsm6dso_xl_fs_2g) != k_ra8_ok) {
        _ = board.leds.on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }
    if (lsm6dso.setGyroRange(dev, lsm6dso_g_fs_250dps) != k_ra8_ok) {
        _ = board.leds.on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }
    if (lsm6dso.setOdr(dev, lsm6dso_odr_104hz) != k_ra8_ok) {
        _ = board.leds.on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }
}

fn imuDemoSampleAndEmit(dev: *Lsm6dso) void {
    var a = Lsm6dsoXyz{};
    var g = Lsm6dsoXyz{};
    var tcenti: i32 = 0;
    const ra = lsm6dso.readAccel(dev, &a);
    const rg = lsm6dso.readGyro(dev, &g);
    const rt = lsm6dso.readTemp(dev, &tcenti);
    if (ra != k_ra8_ok or rg != k_ra8_ok or rt != k_ra8_ok) {
        imuDemoTx(banner_err);
        _ = board.leds.on(k_ra8_board_led2);
        return;
    }
    imuDemoEmitKv("lsm6dso: ax=", a.x);
    imuDemoEmitKv(" ay=", a.y);
    imuDemoEmitKv(" az=", a.z);
    imuDemoEmitKv(" gx=", g.x);
    imuDemoEmitKv(" gy=", g.y);
    imuDemoEmitKv(" gz=", g.z);
    imuDemoEmitKv(" temp=", tcenti);
    imuDemoTx("\r\n");
}

pub fn main() void {
    imuDemoSetupOrHalt();
    hal.isr.enableGlobals();

    var bus_ops = I2cBusOps{};
    if (io.abi.ra8_io_i2c_bus_bind_i3c(&imu_bus, imu_demo_iic_channel) != k_ra8_ok or
        io.abi.ra8_io_i2c_bus_as_ops(&imu_bus, &bus_ops) != k_ra8_ok)
    {
        imuDemoTx(banner_err);
        _ = board.leds.on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }

    var dev = Lsm6dso{};
    if (lsm6dso.bindI2c(&dev, &imu_ctx, @ptrCast(&bus_ops), lsm6dso_i2c_addr_sa0_high) != k_ra8_ok) {
        imuDemoTx(banner_err);
        _ = board.leds.on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }

    imuDemoCheckWhoAmI(&dev);
    imuDemoConfigure(&dev);

    while (true) {
        imuDemoSampleAndEmit(&dev);
        _ = board.leds.toggle(k_ra8_board_led1);
        core.time.delayMs(imu_demo_period_ms);
    }
}

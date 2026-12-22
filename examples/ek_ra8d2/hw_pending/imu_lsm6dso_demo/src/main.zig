// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! LSM6DSO 6-DoF IMU bring-up demo over IIC_B.

const k_imu_decimal_base: u32 = 10;
const k_imu_demo_baud: u32 = 115200;
const k_imu_demo_period_ms: u32 = 250;
const k_imu_demo_bus_hz: u32 = 100000;
const k_imu_demo_iic_channel: u8 = 0;
const k_imu_demo_pin_scl: u16 = 1292;
const k_imu_demo_pin_sda: u16 = 1291;
const k_imu_demo_int_str_cap: usize = 8;

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_psel_iic: u8 = 7;
const k_ra8_i3c_mode_i2c: u8 = 1;
const k_lsm6dso_who_am_i_value: u8 = 0x6C;
const k_lsm6dso_i2c_addr_sa0_high: u8 = 0x6B;
const k_lsm6dso_xl_fs_2g: u8 = 0x00;
const k_lsm6dso_g_fs_250dps: u8 = 0x01;
const k_lsm6dso_odr_104hz: u8 = 0x04;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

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

const Lsm6dsoI2cCtx = extern struct {
    bus: I2cBusOps = .{},
    target_7b: u8 = 0,
};

const Lsm6dsoBus = extern struct {
    read_regs: ?*const anyopaque = null,
    write_regs: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const Lsm6dso = extern struct {
    bus: Lsm6dsoBus = .{},
    accel_fs_code: u8 = 0,
    gyro_fs_code: u8 = 0,
    odr_code: u8 = 0,
    initialized: bool = false,
};

const Lsm6dsoXyz = extern struct {
    x: i16 = 0,
    y: i16 = 0,
    z: i16 = 0,
};

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_init(baud: u32) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_init(baud));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_init(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
inline fn ra8_board_led_on(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) callconv(.c) u16;
extern fn ra8_i3c_init(channel: u8, cfg: *const I3cCfg) callconv(.c) u16;
extern fn ra8_io_i2c_bus_bind_i3c(bus: *IoI2cBus, channel: u8) callconv(.c) u16;
extern fn ra8_io_i2c_bus_as_ops(bus: *const IoI2cBus, out: *I2cBusOps) callconv(.c) u16;
extern fn fw_lsm6dso_bind_i2c(out_dev: *Lsm6dso, out_ctx: *Lsm6dsoI2cCtx, ops: *const I2cBusOps, target_7b: u8) callconv(.c) u16;
extern fn fw_lsm6dso_who_am_i(dev: *Lsm6dso, out_id: *u8) callconv(.c) u16;
extern fn fw_lsm6dso_set_accel_range(dev: *Lsm6dso, fs: u8) callconv(.c) u16;
extern fn fw_lsm6dso_set_gyro_range(dev: *Lsm6dso, fs: u8) callconv(.c) u16;
extern fn fw_lsm6dso_set_odr(dev: *Lsm6dso, odr: u8) callconv(.c) u16;
extern fn fw_lsm6dso_read_accel(dev: *Lsm6dso, out: *Lsm6dsoXyz) callconv(.c) u16;
extern fn fw_lsm6dso_read_gyro(dev: *Lsm6dso, out: *Lsm6dsoXyz) callconv(.c) u16;
extern fn fw_lsm6dso_read_temp(dev: *Lsm6dso, out_centi_c: *i32) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

const k_banner_ok = "lsm6dso: who_am_i=0x6c\r\n";
const k_banner_bad = "lsm6dso: who_am_i mismatch\r\n";
const k_banner_nak = "lsm6dso: I2C NAK\r\n";
const k_banner_err = "lsm6dso: read error\r\n";

var s_imu_bus: IoI2cBus = .{};
var s_imu_ctx: Lsm6dsoI2cCtx = .{};

fn imuDemoPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn imuDemoI32ToDec(value: i32, out: *[k_imu_demo_int_str_cap]u8) usize {
    var tmp: [k_imu_demo_int_str_cap]u8 = @splat(0);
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
        while (v > 0 and n < k_imu_demo_int_str_cap) {
            const uv: u32 = @intCast(v);
            tmp[n] = '0' + @as(u8, @intCast(uv % k_imu_decimal_base));
            n += 1;
            v = @intCast(uv / k_imu_decimal_base);
        }
    }
    if (neg and n < k_imu_demo_int_str_cap) {
        tmp[n] = '-';
        n += 1;
    }
    for (0..n) |i| {
        out[i] = tmp[n - 1 - i];
    }
    if (n < k_imu_demo_int_str_cap) out[n] = 0;
    return n;
}

fn imuDemoTx(bytes: []const u8) void {
    if (bytes.len == 0) return;
    _ = ra8_board_uart_console_write(bytes.ptr, bytes.len);
}

fn imuDemoEmitKv(label: []const u8, value: i32) void {
    var buf: [k_imu_demo_int_str_cap]u8 = @splat(0);
    imuDemoTx(label);
    const n = imuDemoI32ToDec(value, &buf);
    imuDemoTx(buf[0..n]);
}

fn imuDemoSetupOrHalt() void {
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) imuDemoPanicHalt();
    const pclka_hz = bringup_out.pclka_hz;
    if (ra8_pfs_route_peripheral(k_imu_demo_pin_scl, k_ra8_psel_iic, "imu_demo.scl1") != k_ra8_ok) imuDemoPanicHalt();
    if (ra8_pfs_route_peripheral(k_imu_demo_pin_sda, k_ra8_psel_iic, "imu_demo.sda1") != k_ra8_ok) imuDemoPanicHalt();
    if (ra8_board_uart_console_init(k_imu_demo_baud) != k_ra8_ok) imuDemoPanicHalt();

    const iic_cfg = I3cCfg{
        .mode = k_ra8_i3c_mode_i2c,
        .bus_hz = k_imu_demo_bus_hz,
        .pclka_hz = pclka_hz,
    };
    if (ra8_i3c_init(k_imu_demo_iic_channel, &iic_cfg) != k_ra8_ok) imuDemoPanicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) imuDemoPanicHalt();
    if (ra8_board_led_init(k_ra8_board_led2) != k_ra8_ok) imuDemoPanicHalt();
}

fn imuDemoCheckWhoAmI(dev: *Lsm6dso) void {
    var who: u8 = 0;
    if (fw_lsm6dso_who_am_i(dev, &who) != k_ra8_ok) {
        imuDemoTx(k_banner_nak);
        _ = ra8_board_led_on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }
    if (who != k_lsm6dso_who_am_i_value) {
        imuDemoTx(k_banner_bad);
        _ = ra8_board_led_on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }
    imuDemoTx(k_banner_ok);
}

fn imuDemoConfigure(dev: *Lsm6dso) void {
    if (fw_lsm6dso_set_accel_range(dev, k_lsm6dso_xl_fs_2g) != k_ra8_ok) {
        _ = ra8_board_led_on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }
    if (fw_lsm6dso_set_gyro_range(dev, k_lsm6dso_g_fs_250dps) != k_ra8_ok) {
        _ = ra8_board_led_on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }
    if (fw_lsm6dso_set_odr(dev, k_lsm6dso_odr_104hz) != k_ra8_ok) {
        _ = ra8_board_led_on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }
}

fn imuDemoSampleAndEmit(dev: *Lsm6dso) void {
    var a = Lsm6dsoXyz{};
    var g = Lsm6dsoXyz{};
    var tcenti: i32 = 0;
    const ra = fw_lsm6dso_read_accel(dev, &a);
    const rg = fw_lsm6dso_read_gyro(dev, &g);
    const rt = fw_lsm6dso_read_temp(dev, &tcenti);
    if (ra != k_ra8_ok or rg != k_ra8_ok or rt != k_ra8_ok) {
        imuDemoTx(k_banner_err);
        _ = ra8_board_led_on(k_ra8_board_led2);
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
    ra8_isr_globals_enable();

    var bus_ops = I2cBusOps{};
    if (ra8_io_i2c_bus_bind_i3c(&s_imu_bus, k_imu_demo_iic_channel) != k_ra8_ok or
        ra8_io_i2c_bus_as_ops(&s_imu_bus, &bus_ops) != k_ra8_ok)
    {
        imuDemoTx(k_banner_err);
        _ = ra8_board_led_on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }

    var dev = Lsm6dso{};
    if (fw_lsm6dso_bind_i2c(&dev, &s_imu_ctx, &bus_ops, k_lsm6dso_i2c_addr_sa0_high) != k_ra8_ok) {
        imuDemoTx(k_banner_err);
        _ = ra8_board_led_on(k_ra8_board_led2);
        imuDemoPanicHalt();
    }

    imuDemoCheckWhoAmI(&dev);
    imuDemoConfigure(&dev);

    while (true) {
        imuDemoSampleAndEmit(&dev);
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        ra8_delay_ms(k_imu_demo_period_ms);
    }
}

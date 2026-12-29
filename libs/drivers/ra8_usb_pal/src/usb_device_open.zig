//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported `ra8_usb_device_open` entry point for
//! the USB device-open ABI. Validates configuration, port rules, and framework
//! buffers, runs `ra8_usb_device_compose` when `device_cfg` is supplied, and
//! dispatches stack initialisation through the stack-agnostic `ra8_usb_stack_ops_t`
//! seam without referencing any middleware symbol in this archive.

const std = @import("std");
const compose_mod = @import("usb_compose.zig");
const device_open = @import("internal/device_open.zig");

pub const compose = compose_mod;

const err_ok: u16 = 0;
const err_invalid_arg: u16 = 0x103;
const err_invalid_state: u16 = 0x104;

pub const ErrorCb = *const fn (system_level: u32, system_context: u32, error_code: u32) void;
pub const ClassEntryFn = *const fn (command: ?*anyopaque) u32;

/// `ra8_usb_device_class_driver_t`.
pub const CClassDriver = extern struct {
    name: ?[*:0]const u8,
    entry: ?ClassEntryFn,
};

/// `ra8_usb_stack_ops_t`.
pub const CStackOps = extern struct {
    system_init: ?*const fn (pool: ?*anyopaque, pool_bytes: u32) u16,
    error_cb_register: ?*const fn (error_cb: ?ErrorCb) u16,
    device_stack_init: ?*const fn (
        hs_device_fw: ?[*]u8,
        hs_device_fw_len: u32,
        fs_device_fw: ?[*]u8,
        fs_device_fw_len: u32,
        strings_fw: ?[*]u8,
        strings_fw_len: u32,
        langid_fw: ?[*]u8,
        langid_fw_len: u32,
    ) u16,
    class_register: ?*const fn (
        class_name: [*:0]const u8,
        class_entry: ClassEntryFn,
        configuration: u8,
        interface: u8,
        class_param: ?*anyopaque,
    ) u16,
    dcd_open: ?*const fn (port: u8) u16,
};

/// `ra8_usb_device_open_cfg_t`.
pub const COpenConfig = extern struct {
    port: u8,
    configuration: u8,
    interface: u8,
    pool_bytes: u32,
    pool: ?*anyopaque,
    device_cfg: ?*const compose_mod.CConfig,
    frameworks: ?*compose_mod.CFrameworks,
    hs_device_framework: ?[*]u8,
    ops: ?*const CStackOps,
    class_driver: ?*const CClassDriver,
    class_param: ?*anyopaque,
    error_cb: ?ErrorCb,
    hs_device_framework_len: u32,
};

comptime {
    const pointer_bytes = @sizeOf(usize);
    std.debug.assert(@sizeOf(CClassDriver) == 2 * pointer_bytes);
    std.debug.assert(@offsetOf(CClassDriver, "entry") == pointer_bytes);
    std.debug.assert(@sizeOf(CStackOps) == 5 * pointer_bytes);
    std.debug.assert(@offsetOf(CStackOps, "dcd_open") == 4 * pointer_bytes);
    std.debug.assert(@offsetOf(COpenConfig, "pool_bytes") == 4);
    std.debug.assert(@offsetOf(COpenConfig, "pool") == 8);
    std.debug.assert(@offsetOf(COpenConfig, "device_cfg") == 8 + pointer_bytes);
    std.debug.assert(@offsetOf(COpenConfig, "frameworks") == 8 + 2 * pointer_bytes);
    std.debug.assert(@offsetOf(COpenConfig, "ops") == 8 + 4 * pointer_bytes);
    std.debug.assert(@offsetOf(COpenConfig, "error_cb") == 8 + 7 * pointer_bytes);
    std.debug.assert(@offsetOf(COpenConfig, "hs_device_framework_len") == 8 + 8 * pointer_bytes);
    std.debug.assert(device_open.class_name_max_len == 63);
}

fn boundedClassNameLen(maybe_name: ?[*:0]const u8) usize {
    const name_z = maybe_name orelse return 0;
    var len: usize = 0;
    while (len <= device_open.class_name_max_len and name_z[len] != 0) : (len += 1) {}
    return len;
}

fn buildSpec(cfg: *const COpenConfig) device_open.OpenSpec {
    const fw = cfg.frameworks;
    const ops = cfg.ops;
    const driver = cfg.class_driver;
    const class_name = if (driver) |d| d.name else null;
    return .{
        .port = cfg.port,
        .configuration = cfg.configuration,
        .interface = cfg.interface,
        .has_pool = cfg.pool != null,
        .pool_bytes = cfg.pool_bytes,
        .has_device_cfg = cfg.device_cfg != null,
        .has_frameworks = fw != null,
        .has_fs_device = if (fw) |f| f.device != null else false,
        .fs_device_len = if (fw) |f| f.device_len else 0,
        .has_strings = if (fw) |f| f.strings != null else false,
        .strings_len = if (fw) |f| f.strings_len else 0,
        .has_langid = if (fw) |f| f.langid != null else false,
        .langid_len = if (fw) |f| f.langid_len else 0,
        .has_hs_device = cfg.hs_device_framework != null,
        .hs_device_len = cfg.hs_device_framework_len,
        .has_ops = ops != null,
        .has_system_init = if (ops) |o| o.system_init != null else false,
        .has_device_stack_init = if (ops) |o| o.device_stack_init != null else false,
        .has_class_register = if (ops) |o| o.class_register != null else false,
        .has_error_cb_register = if (ops) |o| o.error_cb_register != null else false,
        .has_dcd_open = if (ops) |o| o.dcd_open != null else false,
        .has_class_driver = driver != null,
        .has_class_name = class_name != null,
        .class_name_len = boundedClassNameLen(class_name),
        .has_class_entry = if (driver) |d| d.entry != null else false,
        .has_class_param = cfg.class_param != null,
        .has_error_cb = cfg.error_cb != null,
    };
}

const CBackend = struct {
    cfg: *const COpenConfig,
    last_err: u16 = err_ok,

    fn failWith(self: *CBackend, rc: u16) bool {
        if (rc == err_ok) return true;
        self.last_err = rc;
        return false;
    }

    pub fn compose(self: *CBackend) device_open.Error!void {
        const rc = compose_mod.composeNullable(self.cfg.device_cfg, self.cfg.frameworks);
        if (rc != err_ok) {
            self.last_err = rc;
            return device_open.Error.InvalidState;
        }
        const fw = self.cfg.frameworks orelse return device_open.Error.InvalidArg;
        if (fw.device == null or fw.device_len == 0 or
            fw.strings == null or fw.strings_len == 0 or
            fw.langid == null or fw.langid_len == 0)
        {
            return device_open.Error.InvalidArg;
        }
    }

    pub fn systemInit(self: *CBackend) bool {
        const ops = self.cfg.ops orelse return self.failWith(err_invalid_arg);
        const f = ops.system_init orelse return self.failWith(err_invalid_arg);
        return self.failWith(f(self.cfg.pool, self.cfg.pool_bytes));
    }

    pub fn registerErrorCb(self: *CBackend) bool {
        const ops = self.cfg.ops orelse return self.failWith(err_invalid_arg);
        const f = ops.error_cb_register orelse return self.failWith(err_invalid_arg);
        return self.failWith(f(self.cfg.error_cb));
    }

    pub fn deviceStackInit(self: *CBackend) bool {
        const ops = self.cfg.ops orelse return self.failWith(err_invalid_arg);
        const f = ops.device_stack_init orelse return self.failWith(err_invalid_arg);
        const fw = self.cfg.frameworks orelse return self.failWith(err_invalid_arg);
        return self.failWith(f(
            self.cfg.hs_device_framework,
            self.cfg.hs_device_framework_len,
            fw.device,
            fw.device_len,
            fw.strings,
            fw.strings_len,
            fw.langid,
            fw.langid_len,
        ));
    }

    pub fn classRegister(self: *CBackend) bool {
        const ops = self.cfg.ops orelse return self.failWith(err_invalid_arg);
        const f = ops.class_register orelse return self.failWith(err_invalid_arg);
        const driver = self.cfg.class_driver orelse return self.failWith(err_invalid_arg);
        const name = driver.name orelse return self.failWith(err_invalid_arg);
        const entry = driver.entry orelse return self.failWith(err_invalid_arg);
        return self.failWith(f(
            name,
            entry,
            self.cfg.configuration,
            self.cfg.interface,
            self.cfg.class_param,
        ));
    }

    pub fn dcdOpen(self: *CBackend) bool {
        const ops = self.cfg.ops orelse return self.failWith(err_invalid_arg);
        const f = ops.dcd_open orelse return true;
        return self.failWith(f(self.cfg.port));
    }
};

// C ABI export

pub fn ra8_usb_device_open(cfg: ?*const COpenConfig) u16 {
    const c_cfg = cfg orelse return err_invalid_arg;
    const spec = buildSpec(c_cfg);
    var backend = CBackend{ .cfg = c_cfg };
    device_open.execute(spec, &backend) catch |err| {
        if (backend.last_err != err_ok) return backend.last_err;
        return switch (err) {
            device_open.Error.InvalidArg => err_invalid_arg,
            device_open.Error.InvalidState => err_invalid_state,
        };
    };
    return err_ok;
}

test {
    _ = device_open_abi_tests;
}

const device_open_abi_tests = struct {
    const open_abi = @import("usb_device_open.zig");
    const compose_abi = open_abi.compose;

    const err_no_mem: u16 = 0x102;
    const err_invalid_size: u16 = 0x105;
    const err_hw_init_failed: u16 = 0x201;

    var pool_buf: [4096]u8 = undefined;
    var fs_buf: [256]u8 = undefined;
    var hs_buf: [256]u8 = undefined;
    var strings_buf: [256]u8 = undefined;
    var langid_buf: [8]u8 = undefined;
    var class_param_dummy: u32 = 0x12345678;

    const dev_desc = compose_abi.desc.CDevice{
        .vid = 0x1209,
        .pid = 0x000A,
        .bcd_device = 0x0100,
        .manufacturer = "Brighton",
        .product = "RA8 Open Test",
        .serial = "0001",
        .langid = 0x0409,
        .max_power_ma = 100,
        .self_powered = 0,
        .remote_wakeup = 0,
    };

    const cdc_cfg = compose_abi.desc.CCdcAcm{
        .notify_ep = 0x83,
        .notify_bytes = 8,
        .notify_interval_ms = 255,
        .out_ep = 0x02,
        .in_ep = 0x81,
        .data_bytes = 64,
        .high_speed = 0,
    };

    const classes = [_]compose_abi.CClass{
        .{ .kind = 1, .body = .{ .cdc_acm = cdc_cfg } },
    };

    const compose_cfg = compose_abi.CConfig{
        .desc = &dev_desc,
        .classes = &classes,
        .class_count = 1,
    };

    const Spy = struct {
        var seq_len: usize = 0;
        var seq: [8]u8 = @splat(0);
        var system_err: u16 = err_ok;
        var error_reg_err: u16 = err_ok;
        var stack_err: u16 = err_ok;
        var class_err: u16 = err_ok;
        var dcd_err: u16 = err_ok;
        var last_port: u8 = 255;
        var last_hs_len: u32 = 0;
        var last_fs_len: u32 = 0;
        var last_cfg: u8 = 0;
        var last_iface: u8 = 255;
        var last_param: ?*anyopaque = null;
        var last_cb: ?open_abi.ErrorCb = null;

        fn reset() void {
            seq_len = 0;
            seq = @splat(0);
            system_err = err_ok;
            error_reg_err = err_ok;
            stack_err = err_ok;
            class_err = err_ok;
            dcd_err = err_ok;
            last_port = 255;
            last_hs_len = 0;
            last_fs_len = 0;
            last_cfg = 0;
            last_iface = 255;
            last_param = null;
            last_cb = null;
        }

        fn push(tag: u8) void {
            seq[seq_len] = tag;
            seq_len += 1;
        }

        fn systemInit(pool: ?*anyopaque, pool_bytes: u32) u16 {
            _ = pool;
            _ = pool_bytes;
            push('S');
            return system_err;
        }

        fn errorCbReg(cb: ?open_abi.ErrorCb) u16 {
            push('E');
            last_cb = cb;
            return error_reg_err;
        }

        fn stackInit(
            hs_fw: ?[*]u8,
            hs_len: u32,
            fs_fw: ?[*]u8,
            fs_len: u32,
            strings_fw: ?[*]u8,
            strings_len: u32,
            langid_fw: ?[*]u8,
            langid_len: u32,
        ) u16 {
            _ = hs_fw;
            _ = fs_fw;
            _ = strings_fw;
            _ = strings_len;
            _ = langid_fw;
            _ = langid_len;
            push('D');
            last_hs_len = hs_len;
            last_fs_len = fs_len;
            return stack_err;
        }

        fn classRegister(
            name: [*:0]const u8,
            entry: open_abi.ClassEntryFn,
            cfg_num: u8,
            if_num: u8,
            param: ?*anyopaque,
        ) u16 {
            _ = name;
            _ = entry;
            push('R');
            last_cfg = cfg_num;
            last_iface = if_num;
            last_param = param;
            return class_err;
        }

        fn dcdOpen(port: u8) u16 {
            push('O');
            last_port = port;
            return dcd_err;
        }

        fn trace() []const u8 {
            return seq[0..seq_len];
        }
    };

    fn fakeClassEntry(command: ?*anyopaque) u32 {
        _ = command;
        return 0;
    }

    fn fakeErrorCb(_: u32, _: u32, _: u32) void {}

    const driver = open_abi.CClassDriver{
        .name = "test_class_cdc",
        .entry = fakeClassEntry,
    };

    const full_ops = open_abi.CStackOps{
        .system_init = Spy.systemInit,
        .error_cb_register = Spy.errorCbReg,
        .device_stack_init = Spy.stackInit,
        .class_register = Spy.classRegister,
        .dcd_open = Spy.dcdOpen,
    };

    fn frameworksTemplate() compose_abi.CFrameworks {
        return .{
            .device = &fs_buf,
            .device_cap = fs_buf.len,
            .device_len = 0,
            .strings = &strings_buf,
            .strings_cap = strings_buf.len,
            .strings_len = 0,
            .langid = &langid_buf,
            .langid_cap = langid_buf.len,
            .langid_len = 0,
        };
    }

    fn validCfg(fw: *compose_abi.CFrameworks) open_abi.COpenConfig {
        return .{
            .port = 0,
            .configuration = 1,
            .interface = 0,
            .pool_bytes = pool_buf.len,
            .pool = &pool_buf,
            .device_cfg = &compose_cfg,
            .frameworks = fw,
            .hs_device_framework = null,
            .ops = &full_ops,
            .class_driver = &driver,
            .class_param = &class_param_dummy,
            .error_cb = null,
            .hs_device_framework_len = 0,
        };
    }

    test "open composes descriptors and runs stack ops in exact order" {
        Spy.reset();
        var fw = frameworksTemplate();
        var cfg = validCfg(&fw);
        cfg.error_cb = fakeErrorCb;

        try std.testing.expectEqual(err_ok, ra8_usb_device_open(&cfg));
        try std.testing.expectEqualStrings("SEDRO", Spy.trace());
        try std.testing.expectEqual(@as(u32, 93), fw.device_len);
        try std.testing.expectEqual(@as(u32, 93), Spy.last_fs_len);
        try std.testing.expectEqual(@as(u32, 0), Spy.last_hs_len);
        try std.testing.expectEqual(@as(u8, 0), Spy.last_port);
        try std.testing.expectEqual(@as(u8, 1), Spy.last_cfg);
        try std.testing.expectEqual(@as(u8, 0), Spy.last_iface);
        try std.testing.expectEqual(@as(?*anyopaque, &class_param_dummy), Spy.last_param);
        try std.testing.expect(Spy.last_cb == fakeErrorCb);
    }

    test "open accepts pre-built HS and FS frameworks on HS port" {
        Spy.reset();
        var fw = frameworksTemplate();
        fw.device_len = 93;
        fw.strings_len = 32;
        fw.langid_len = 2;

        var cfg = validCfg(&fw);
        cfg.port = 1;
        cfg.device_cfg = null;
        cfg.hs_device_framework = &hs_buf;
        cfg.hs_device_framework_len = 103;

        try std.testing.expectEqual(err_ok, ra8_usb_device_open(&cfg));
        try std.testing.expectEqualStrings("SDRO", Spy.trace());
        try std.testing.expectEqual(@as(u8, 1), Spy.last_port);
        try std.testing.expectEqual(@as(u32, 103), Spy.last_hs_len);
        try std.testing.expectEqual(@as(u32, 93), Spy.last_fs_len);
    }

    test "compose error stops before any ops callback executes" {
        Spy.reset();
        var fw = frameworksTemplate();
        fw.device_cap = 8;
        const cfg = validCfg(&fw);

        try std.testing.expectEqual(err_invalid_size, ra8_usb_device_open(&cfg));
        try std.testing.expectEqual(@as(usize, 0), Spy.seq_len);
    }

    test "failing ops callback returns exact caller error code and halts sequence" {
        Spy.reset();
        var fw = frameworksTemplate();
        const cfg = validCfg(&fw);

        Spy.system_err = err_no_mem;
        try std.testing.expectEqual(err_no_mem, ra8_usb_device_open(&cfg));
        try std.testing.expectEqualStrings("S", Spy.trace());

        Spy.reset();
        Spy.dcd_err = err_hw_init_failed;
        try std.testing.expectEqual(err_hw_init_failed, ra8_usb_device_open(&cfg));
        try std.testing.expectEqualStrings("SDRO", Spy.trace());
    }

    test "null cfg and bad arguments return err_invalid_arg without calling ops" {
        Spy.reset();
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_open(null));

        var fw = frameworksTemplate();
        var bad = validCfg(&fw);
        bad.pool = null;
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_open(&bad));

        bad = validCfg(&fw);
        bad.ops = null;
        try std.testing.expectEqual(err_invalid_arg, ra8_usb_device_open(&bad));
        try std.testing.expectEqual(@as(usize, 0), Spy.seq_len);
    }
};

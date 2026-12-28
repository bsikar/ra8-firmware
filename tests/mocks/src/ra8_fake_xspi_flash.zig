// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Register-level host NOR-flash model for xSPI / OSPI driver tests.

const err = @import("fw_core").err;
const ospi = @import("ra8_regs").ospi;
const fake_mmio = @import("ra8_fake_mmio.zig");

pub const Err = err.Err;
pub const flash_bytes: u32 = 0x1000000;
pub const jedec_id: u32 = 0x9D5A1A;
pub const status_idle: u32 = 0x02;
pub const busy_forever: u32 = 0xFFFF_FFFF;

pub const ra8_fake_xspi_flash_bytes: u32 = flash_bytes;
pub const ra8_fake_xspi_flash_jedec_id: u32 = jedec_id;
pub const ra8_fake_xspi_flash_status_idle: u32 = status_idle;
pub const ra8_fake_xspi_flash_busy_forever: u32 = busy_forever;

const cdbuf_idx_cdt: u8 = 0;
const cdbuf_idx_addr: u8 = 1;
const cdbuf_idx_data0: u8 = 2;
const cdbuf_idx_data1: u8 = 3;

const op_pp: u8 = 0x02;
const op_read: u8 = 0x03;
const op_rdsr: u8 = 0x05;
const op_erase: u8 = 0x20;
const op_rdid: u8 = 0x9F;

const byte_bits: u5 = 8;
const word_bytes: u32 = 4;
const cmd_field_bytes: u32 = 2;
const status_wip: u32 = 0x01;
const erased_byte: u8 = 0xFF;
const jedec_cdd0: u32 = 0x1A5A9D;

var s_fake_xspi_flash_neg: [ospi.ra8_xspi_instance_count][flash_bytes]u8 =
    @splat(@splat(0));
var s_fake_xspi_dirty_hi: [ospi.ra8_xspi_instance_count]u32 = @splat(0);
var s_fake_xspi_busy_cfg: [ospi.ra8_xspi_instance_count]u32 = @splat(0);
var s_fake_xspi_busy_left: [ospi.ra8_xspi_instance_count]u32 = @splat(0);

fn internalOpcode(cdt: u32) u8 {
    const cmdsize = (cdt >> @intCast(ospi.ra8_xspi_cdt_pos_cmdsize)) & ospi.ra8_xspi_cdt_mask_cmdsize;
    const cmdfield = (cdt >> @intCast(ospi.ra8_xspi_cdt_pos_cmd)) & ospi.ra8_xspi_cdt_mask_cmd;
    const shift: u5 = @intCast(byte_bits * (cmd_field_bytes - (cmdsize & ospi.ra8_xspi_cdt_mask_cmdsize)));
    return @truncate(cmdfield >> shift);
}

fn internalRead(instance: u8, reg: *volatile ospi.RXspiRegs, addr: u32, n: u32) void {
    var d0: u32 = 0;
    var d1: u32 = 0;
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        var b: u8 = erased_byte;
        const pos = @as(u64, addr) + @as(u64, i);
        if (pos < flash_bytes) {
            b = ~s_fake_xspi_flash_neg[instance][@intCast(pos)];
        }
        if (i < word_bytes) {
            d0 |= @as(u32, b) << @intCast(i * byte_bits);
        } else {
            d1 |= @as(u32, b) << @intCast((i - word_bytes) * byte_bits);
        }
    }
    reg.CDBUF[cdbuf_idx_data0] = d0;
    reg.CDBUF[cdbuf_idx_data1] = d1;
}

fn internalProgram(instance: u8, reg: *volatile ospi.RXspiRegs, addr: u32, n: u32) void {
    const d0 = reg.CDBUF[cdbuf_idx_data0];
    const d1 = reg.CDBUF[cdbuf_idx_data1];
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const pos = @as(u64, addr) + @as(u64, i);
        if (pos >= flash_bytes) continue;
        const w = if (i < word_bytes) d0 else d1;
        const s = if (i < word_bytes) i else (i - word_bytes);
        const b: u8 = @truncate(w >> @intCast(s * byte_bits));
        const idx: u32 = @intCast(pos);
        s_fake_xspi_flash_neg[instance][idx] |= ~b;
        if (idx + 1 > s_fake_xspi_dirty_hi[instance]) {
            s_fake_xspi_dirty_hi[instance] = idx + 1;
        }
    }
    s_fake_xspi_busy_left[instance] = s_fake_xspi_busy_cfg[instance];
}

fn internalErase(instance: u8, addr: u32) void {
    const base = addr & ~(@as(u32, ospi.ra8_xspi_sector_len) - 1);
    if (base < flash_bytes) {
        var i: u32 = 0;
        while (i < ospi.ra8_xspi_sector_len) : (i += 1) {
            s_fake_xspi_flash_neg[instance][base + i] = 0;
        }
        if (base + ospi.ra8_xspi_sector_len > s_fake_xspi_dirty_hi[instance]) {
            s_fake_xspi_dirty_hi[instance] = base + ospi.ra8_xspi_sector_len;
        }
    }
    s_fake_xspi_busy_left[instance] = s_fake_xspi_busy_cfg[instance];
}

fn internalStatus(instance: u8, reg: *volatile ospi.RXspiRegs) void {
    var status: u32 = status_idle;
    if (s_fake_xspi_busy_left[instance] > 0) {
        status |= status_wip;
        s_fake_xspi_busy_left[instance] -= 1;
    }
    reg.CDBUF[cdbuf_idx_data0] = status;
}

fn internalExec(instance: u8, reg: *volatile ospi.RXspiRegs) void {
    const cdt = reg.CDBUF[cdbuf_idx_cdt];
    const addr = reg.CDBUF[cdbuf_idx_addr];
    const n = (cdt >> @intCast(ospi.ra8_xspi_cdt_pos_datasize)) & ospi.ra8_xspi_cdt_mask_datasize;
    switch (internalOpcode(cdt)) {
        op_rdid => reg.CDBUF[cdbuf_idx_data0] = jedec_cdd0,
        op_rdsr => internalStatus(instance, reg),
        op_read => internalRead(instance, reg, addr, n),
        op_pp => internalProgram(instance, reg, addr, n),
        op_erase => internalErase(instance, addr),
        else => {},
    }
    reg.INTS = reg.INTS | ospi.ra8_xspi_ints_mask_cmdcmp;
    reg.CDCTL0 = reg.CDCTL0 & ~@as(u32, ospi.ra8_xspi_cdctl0_mask_trreq);
}

fn internalPollHook() void {
    var i: u8 = 0;
    while (i < ospi.ra8_xspi_instance_count) : (i += 1) {
        const reg: *volatile ospi.RXspiRegs = @volatileCast(ospi.ra8_xspi(i).?);
        const w1c = reg.INTC;
        if (w1c != 0) {
            reg.INTS = reg.INTS & ~w1c;
            reg.INTC = 0;
        }
        if ((reg.CDCTL0 & ospi.ra8_xspi_cdctl0_mask_trreq) != 0) {
            internalExec(i, reg);
        }
    }
}

pub fn install() void {
    var i: u8 = 0;
    while (i < ospi.ra8_xspi_instance_count) : (i += 1) {
        var b: u32 = 0;
        while (b < s_fake_xspi_dirty_hi[i]) : (b += 1) {
            s_fake_xspi_flash_neg[i][b] = 0;
        }
        s_fake_xspi_dirty_hi[i] = 0;
        s_fake_xspi_busy_cfg[i] = 0;
        s_fake_xspi_busy_left[i] = 0;
    }
    fake_mmio.setPollHook(&internalPollHook);
}

pub fn setBusyPolls(instance: u8, n: u32) Err {
    if (instance >= ospi.ra8_xspi_instance_count) {
        return err.invalid_arg;
    }
    s_fake_xspi_busy_cfg[instance] = n;
    return err.ok;
}

pub const ra8_fake_xspi_flash_install = install;
pub const ra8_fake_xspi_flash_set_busy_polls = setBusyPolls;

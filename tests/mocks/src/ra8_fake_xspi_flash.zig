// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Register-level host NOR-flash model for xSPI / OSPI driver tests.

const c = @import("mocks_src_compat");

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

var s_fake_xspi_flash_neg: [c.k_ra8_xspi_instance_count][c.k_ra8_fake_xspi_flash_bytes]u8 =
    @splat(@splat(0));
var s_fake_xspi_dirty_hi: [c.k_ra8_xspi_instance_count]u32 = @splat(0);
var s_fake_xspi_busy_cfg: [c.k_ra8_xspi_instance_count]u32 = @splat(0);
var s_fake_xspi_busy_left: [c.k_ra8_xspi_instance_count]u32 = @splat(0);

fn internalOpcode(cdt: u32) u8 {
    const cmdsize = (cdt >> @intCast(c.k_ra8_xspi_cdt_pos_cmdsize)) & c.k_ra8_xspi_cdt_mask_cmdsize;
    const cmdfield = (cdt >> @intCast(c.k_ra8_xspi_cdt_pos_cmd)) & c.k_ra8_xspi_cdt_mask_cmd;
    const shift: u5 = @intCast(byte_bits * (cmd_field_bytes - (cmdsize & c.k_ra8_xspi_cdt_mask_cmdsize)));
    return @truncate(cmdfield >> shift);
}

fn internalRead(instance: u8, reg: *volatile c.r_xspi_regs_t, addr: u32, n: u32) void {
    var d0: u32 = 0;
    var d1: u32 = 0;
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        var b: u8 = erased_byte;
        const pos = @as(u64, addr) + @as(u64, i);
        if (pos < c.k_ra8_fake_xspi_flash_bytes) {
            b = ~s_fake_xspi_flash_neg[instance][@intCast(pos)];
        }
        if (i < word_bytes) {
            d0 |= @as(u32, b) << @intCast(i * byte_bits);
        } else {
            d1 |= @as(u32, b) << @intCast((i - word_bytes) * byte_bits);
        }
    }
    reg.CDBUF[c.k_ra8_xspi_cdbuf_idx_data0] = d0;
    reg.CDBUF[c.k_ra8_xspi_cdbuf_idx_data1] = d1;
}

fn internalProgram(instance: u8, reg: *volatile c.r_xspi_regs_t, addr: u32, n: u32) void {
    const d0 = reg.CDBUF[c.k_ra8_xspi_cdbuf_idx_data0];
    const d1 = reg.CDBUF[c.k_ra8_xspi_cdbuf_idx_data1];
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const pos = @as(u64, addr) + @as(u64, i);
        if (pos >= c.k_ra8_fake_xspi_flash_bytes) continue;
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
    const base = addr & ~(@as(u32, c.k_ra8_xspi_sector_len) - 1);
    if (base < c.k_ra8_fake_xspi_flash_bytes) {
        var i: u32 = 0;
        while (i < c.k_ra8_xspi_sector_len) : (i += 1) {
            s_fake_xspi_flash_neg[instance][base + i] = 0;
        }
        if (base + c.k_ra8_xspi_sector_len > s_fake_xspi_dirty_hi[instance]) {
            s_fake_xspi_dirty_hi[instance] = base + c.k_ra8_xspi_sector_len;
        }
    }
    s_fake_xspi_busy_left[instance] = s_fake_xspi_busy_cfg[instance];
}

fn internalStatus(instance: u8, reg: *volatile c.r_xspi_regs_t) void {
    var status: u32 = c.k_ra8_fake_xspi_flash_status_idle;
    if (s_fake_xspi_busy_left[instance] > 0) {
        status |= status_wip;
        s_fake_xspi_busy_left[instance] -= 1;
    }
    reg.CDBUF[c.k_ra8_xspi_cdbuf_idx_data0] = status;
}

fn internalExec(instance: u8, reg: *volatile c.r_xspi_regs_t) void {
    const cdt = reg.CDBUF[c.k_ra8_xspi_cdbuf_idx_cdt];
    const addr = reg.CDBUF[c.k_ra8_xspi_cdbuf_idx_addr];
    const n = (cdt >> @intCast(c.k_ra8_xspi_cdt_pos_datasize)) & c.k_ra8_xspi_cdt_mask_datasize;
    switch (internalOpcode(cdt)) {
        op_rdid => reg.CDBUF[c.k_ra8_xspi_cdbuf_idx_data0] = jedec_cdd0,
        op_rdsr => internalStatus(instance, reg),
        op_read => internalRead(instance, reg, addr, n),
        op_pp => internalProgram(instance, reg, addr, n),
        op_erase => internalErase(instance, addr),
        else => {},
    }
    reg.INTS = reg.INTS | c.k_ra8_xspi_ints_mask_cmdcmp;
    reg.CDCTL0 = reg.CDCTL0 & ~@as(u32, c.k_ra8_xspi_cdctl0_mask_trreq);
}

fn internalPollHook() callconv(.c) void {
    var i: u8 = 0;
    while (i < c.k_ra8_xspi_instance_count) : (i += 1) {
        const reg: *volatile c.r_xspi_regs_t = @volatileCast(c.ra8_xspi(i).?);
        const w1c = reg.INTC;
        if (w1c != 0) {
            reg.INTS = reg.INTS & ~w1c;
            reg.INTC = 0;
        }
        if ((reg.CDCTL0 & c.k_ra8_xspi_cdctl0_mask_trreq) != 0) {
            internalExec(i, reg);
        }
    }
}

export fn ra8_fake_xspi_flash_install() callconv(.c) void {
    var i: u8 = 0;
    while (i < c.k_ra8_xspi_instance_count) : (i += 1) {
        var b: u32 = 0;
        while (b < s_fake_xspi_dirty_hi[i]) : (b += 1) {
            s_fake_xspi_flash_neg[i][b] = 0;
        }
        s_fake_xspi_dirty_hi[i] = 0;
        s_fake_xspi_busy_cfg[i] = 0;
        s_fake_xspi_busy_left[i] = 0;
    }
    c.ra8_fake_mmio_set_poll_hook(&internalPollHook);
}

export fn ra8_fake_xspi_flash_set_busy_polls(instance: u8, n: u32) callconv(.c) c.ra8_err_t {
    if (instance >= c.k_ra8_xspi_instance_count) {
        return c.k_ra8_err_invalid_arg;
    }
    s_fake_xspi_busy_cfg[instance] = n;
    return c.k_ra8_ok;
}

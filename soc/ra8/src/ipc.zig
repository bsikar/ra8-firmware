//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `ipc` peripheral register definitions and MMIO accessors.

pub const ra8_ipc_addr_t = usize;
pub const k_ra8_ipc_base_addr: ra8_ipc_addr_t = 0x40020000;
pub const k_ra8_ipc_cpscu_addr: ra8_ipc_addr_t = 0x40008000;
pub const k_ra8_ipc_ipcsar_addr: ra8_ipc_addr_t = 0x40008610;
pub const k_ra8_ipc_ipcpar_addr: ra8_ipc_addr_t = 0x40008614;

pub const ra8_ipc_offset_t = u16;
pub const k_ra8_ipc_offset_ipcsem0: ra8_ipc_offset_t = 0x000;
pub const k_ra8_ipc_offset_ipcsem15: ra8_ipc_offset_t = 0x03C;
pub const k_ra8_ipc_offset_ipc0nmista: ra8_ipc_offset_t = 0x080;
pub const k_ra8_ipc_offset_ipc0nmiset: ra8_ipc_offset_t = 0x084;
pub const k_ra8_ipc_offset_ipc0nmiclr: ra8_ipc_offset_t = 0x088;
pub const k_ra8_ipc_offset_ipc1nmista: ra8_ipc_offset_t = 0x090;
pub const k_ra8_ipc_offset_ipc1nmiset: ra8_ipc_offset_t = 0x094;
pub const k_ra8_ipc_offset_ipc1nmiclr: ra8_ipc_offset_t = 0x098;
pub const k_ra8_ipc_offset_ipc0_ch0: ra8_ipc_offset_t = 0x0C0;
pub const k_ra8_ipc_offset_ipc0_ch1: ra8_ipc_offset_t = 0x0E0;
pub const k_ra8_ipc_offset_ipc1_ch0: ra8_ipc_offset_t = 0x100;
pub const k_ra8_ipc_offset_ipc1_ch1: ra8_ipc_offset_t = 0x120;

pub const ra8_ipc_limits_t = u8;
pub const k_ra8_ipc_sem_count: ra8_ipc_limits_t = 16;
pub const k_ra8_ipc_nmi_unit_count: ra8_ipc_limits_t = 2;
pub const k_ra8_ipc_channel_count: ra8_ipc_limits_t = 4;
pub const k_ra8_ipc_irq_event_count: ra8_ipc_limits_t = 8;
pub const k_ra8_ipc_fifo_depth: ra8_ipc_limits_t = 4;
pub const k_ra8_ipc_channel_stride: ra8_ipc_limits_t = 0x20;
pub const k_ra8_ipc_nmi_stride: ra8_ipc_limits_t = 0x10;

pub const ra8_ipc_unit_id_t = u8;
pub const k_ra8_ipc_unit_ipc0: ra8_ipc_unit_id_t = 0;
pub const k_ra8_ipc_unit_ipc1: ra8_ipc_unit_id_t = 1;

pub const ra8_ipc_core_id_t = u8;
pub const k_ra8_ipc_core_cpu0: ra8_ipc_core_id_t = 0;
pub const k_ra8_ipc_core_cpu1: ra8_ipc_core_id_t = 1;

pub const ra8_ipc_sta_mask_t = u32;
pub const k_ra8_ipc_sta_mask_irq0: ra8_ipc_sta_mask_t = 0x00000001;
pub const k_ra8_ipc_sta_mask_irq1: ra8_ipc_sta_mask_t = 0x00000002;
pub const k_ra8_ipc_sta_mask_irq2: ra8_ipc_sta_mask_t = 0x00000004;
pub const k_ra8_ipc_sta_mask_irq3: ra8_ipc_sta_mask_t = 0x00000008;
pub const k_ra8_ipc_sta_mask_irq4: ra8_ipc_sta_mask_t = 0x00000010;
pub const k_ra8_ipc_sta_mask_irq5: ra8_ipc_sta_mask_t = 0x00000020;
pub const k_ra8_ipc_sta_mask_irq6: ra8_ipc_sta_mask_t = 0x00000040;
pub const k_ra8_ipc_sta_mask_irq7: ra8_ipc_sta_mask_t = 0x00000080;
pub const k_ra8_ipc_sta_mask_irq_all: ra8_ipc_sta_mask_t = 0x000000FF;
pub const k_ra8_ipc_sta_mask_rdy: ra8_ipc_sta_mask_t = 0x00010000;
pub const k_ra8_ipc_sta_mask_full: ra8_ipc_sta_mask_t = 0x00020000;
pub const k_ra8_ipc_sta_mask_rerr: ra8_ipc_sta_mask_t = 0x01000000;
pub const k_ra8_ipc_sta_mask_ferr: ra8_ipc_sta_mask_t = 0x02000000;
pub const k_ra8_ipc_sta_mask_event: ra8_ipc_sta_mask_t = 0x030000FF;
pub const k_ra8_ipc_sta_mask_err_any: ra8_ipc_sta_mask_t = 0x03000000;

pub const ra8_ipc_clr_mask_t = u32;
pub const k_ra8_ipc_clr_mask_clr0: ra8_ipc_clr_mask_t = 0x00000001;
pub const k_ra8_ipc_clr_mask_clr1: ra8_ipc_clr_mask_t = 0x00000002;
pub const k_ra8_ipc_clr_mask_clr2: ra8_ipc_clr_mask_t = 0x00000004;
pub const k_ra8_ipc_clr_mask_clr3: ra8_ipc_clr_mask_t = 0x00000008;
pub const k_ra8_ipc_clr_mask_clr4: ra8_ipc_clr_mask_t = 0x00000010;
pub const k_ra8_ipc_clr_mask_clr5: ra8_ipc_clr_mask_t = 0x00000020;
pub const k_ra8_ipc_clr_mask_clr6: ra8_ipc_clr_mask_t = 0x00000040;
pub const k_ra8_ipc_clr_mask_clr7: ra8_ipc_clr_mask_t = 0x00000080;
pub const k_ra8_ipc_clr_mask_irq_all: ra8_ipc_clr_mask_t = 0x000000FF;
pub const k_ra8_ipc_clr_mask_rst: ra8_ipc_clr_mask_t = 0x00010000;
pub const k_ra8_ipc_clr_mask_rclr: ra8_ipc_clr_mask_t = 0x01000000;
pub const k_ra8_ipc_clr_mask_fclr: ra8_ipc_clr_mask_t = 0x02000000;
pub const k_ra8_ipc_clr_mask_all: ra8_ipc_clr_mask_t = 0x030100FF;

pub const ra8_ipc_iset_mask_t = u32;
pub const k_ra8_ipc_iset_mask_set0: ra8_ipc_iset_mask_t = 0x00000001;
pub const k_ra8_ipc_iset_mask_set1: ra8_ipc_iset_mask_t = 0x00000002;
pub const k_ra8_ipc_iset_mask_set2: ra8_ipc_iset_mask_t = 0x00000004;
pub const k_ra8_ipc_iset_mask_set3: ra8_ipc_iset_mask_t = 0x00000008;
pub const k_ra8_ipc_iset_mask_set4: ra8_ipc_iset_mask_t = 0x00000010;
pub const k_ra8_ipc_iset_mask_set5: ra8_ipc_iset_mask_t = 0x00000020;
pub const k_ra8_ipc_iset_mask_set6: ra8_ipc_iset_mask_t = 0x00000040;
pub const k_ra8_ipc_iset_mask_set7: ra8_ipc_iset_mask_t = 0x00000080;
pub const k_ra8_ipc_iset_mask_all: ra8_ipc_iset_mask_t = 0x000000FF;

pub const ra8_ipc_nmi_mask_t = u32;
pub const k_ra8_ipc_nmi_mask_bit: ra8_ipc_nmi_mask_t = 0x00000001;

pub const ra8_ipc_sem_mask_t = u32;
pub const k_ra8_ipc_sem_mask_lock: ra8_ipc_sem_mask_t = 0x00000001;

pub const ra8_ipcsar_mask_t = u32;
pub const k_ra8_ipcsar_mask_saipcsem0: ra8_ipcsar_mask_t = 0x00000001;
pub const k_ra8_ipcsar_mask_saipcsem1: ra8_ipcsar_mask_t = 0x00000002;
pub const k_ra8_ipcsar_mask_saipcnmi0: ra8_ipcsar_mask_t = 0x00000100;
pub const k_ra8_ipcsar_mask_saipcnmi1: ra8_ipcsar_mask_t = 0x00000200;
pub const k_ra8_ipcsar_mask_saipcir0: ra8_ipcsar_mask_t = 0x00010000;
pub const k_ra8_ipcsar_mask_saipcir1: ra8_ipcsar_mask_t = 0x00020000;
pub const k_ra8_ipcsar_mask_saipcir2: ra8_ipcsar_mask_t = 0x00040000;
pub const k_ra8_ipcsar_mask_saipcir3: ra8_ipcsar_mask_t = 0x00080000;

pub const ra8_ipcpar_mask_t = u32;
pub const k_ra8_ipcpar_mask_paipcsem0: ra8_ipcpar_mask_t = 0x00000001;
pub const k_ra8_ipcpar_mask_paipcsem1: ra8_ipcpar_mask_t = 0x00000002;
pub const k_ra8_ipcpar_mask_paipcnmi0: ra8_ipcpar_mask_t = 0x00000100;
pub const k_ra8_ipcpar_mask_paipcnmi1: ra8_ipcpar_mask_t = 0x00000200;
pub const k_ra8_ipcpar_mask_paipcir0: ra8_ipcpar_mask_t = 0x00010000;
pub const k_ra8_ipcpar_mask_paipcir1: ra8_ipcpar_mask_t = 0x00020000;
pub const k_ra8_ipcpar_mask_paipcir2: ra8_ipcpar_mask_t = 0x00040000;
pub const k_ra8_ipcpar_mask_paipcir3: ra8_ipcpar_mask_t = 0x00080000;

pub const ra8_ipc_attr_shift_t = u8;
pub const k_ra8_ipc_attr_shift_ir_base: ra8_ipc_attr_shift_t = 16;
pub const k_ra8_ipc_attr_shift_nmi_base: ra8_ipc_attr_shift_t = 8;

pub const ra8_ipc_elc_event_t = u16;
pub const k_ra8_ipc_elc_event_irq0: ra8_ipc_elc_event_t = 0x05B;
pub const k_ra8_ipc_elc_event_irq1: ra8_ipc_elc_event_t = 0x05C;

pub const ra8_ipc_sem_attr_group_t = u8;
pub const k_ra8_ipc_sem_group_low: ra8_ipc_sem_attr_group_t = 0;
pub const k_ra8_ipc_sem_group_high: ra8_ipc_sem_attr_group_t = 1;

pub const r_ipc_channel_regs_t = extern struct {
    STA: u32,
    ISET: u32,
    TXD: u32,
    RXD: u32,
    CLR: u32,
    _pad: [3]u32,
};

pub const r_ipc_nmi_regs_t = extern struct {
    NMISTA: u32,
    NMISET: u32,
    NMICLR: u32,
    _pad: u32,
};

pub inline fn ra8_ipc_channel(channel: u8) ?*volatile r_ipc_channel_regs_t {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(@as(u16, k_ra8_ipc_channel_count)))) return null;
    const base: usize = @as(usize, @intCast(k_ra8_ipc_base_addr)) + @as(usize, k_ra8_ipc_offset_ipc0_ch0) + (@as(usize, channel) * @as(usize, k_ra8_ipc_channel_stride));
    return @ptrFromInt(@as(usize, @intCast(base)));
}

pub inline fn ra8_ipc_nmi(unit: u8) ?*volatile r_ipc_nmi_regs_t {
    if (@as(u32, @intCast(@as(u16, unit))) >= @as(u32, @intCast(@as(u16, k_ra8_ipc_nmi_unit_count)))) return null;
    const base: usize = @as(usize, @intCast(k_ra8_ipc_base_addr)) + @as(usize, k_ra8_ipc_offset_ipc0nmista) + (@as(usize, unit) * @as(usize, k_ra8_ipc_nmi_stride));
    return @ptrFromInt(@as(usize, @intCast(base)));
}

pub inline fn ra8_ipc_ipcsar() *volatile u32 {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_ipc_ipcsar_addr)));
}

pub inline fn ra8_ipc_ipcpar() *volatile u32 {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_ipc_ipcpar_addr)));
}

pub inline fn ra8_ipc_sem(sem_id: u8) ?*volatile u32 {
    if (@as(u32, @intCast(@as(u16, sem_id))) >= @as(u32, @intCast(@as(u16, k_ra8_ipc_sem_count)))) return null;
    const base: usize = @as(usize, @intCast(k_ra8_ipc_base_addr)) + (@as(usize, sem_id) * @as(usize, @sizeOf(u32)));
    return @ptrFromInt(@as(usize, @intCast(base)));
}

pub inline fn ra8_ipc_channel_to_unit(channel: u8) u8 {
    if (@as(u16, channel) >= @as(u16, k_ra8_ipc_channel_count)) return @intCast(k_ra8_ipc_nmi_unit_count);
    return channel >> 1;
}

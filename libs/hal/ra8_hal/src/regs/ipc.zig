//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `ipc` peripheral register definitions and MMIO accessors.

pub const Ra8IpcAddr = usize;
pub const k_ra8_ipc_base_addr: Ra8IpcAddr = 0x40020000;
pub const k_ra8_ipc_cpscu_addr: Ra8IpcAddr = 0x40008000;
pub const k_ra8_ipc_ipcsar_addr: Ra8IpcAddr = 0x40008610;
pub const k_ra8_ipc_ipcpar_addr: Ra8IpcAddr = 0x40008614;

pub const Ra8IpcOffset = u16;
pub const k_ra8_ipc_offset_ipcsem0: Ra8IpcOffset = 0x000;
pub const k_ra8_ipc_offset_ipcsem15: Ra8IpcOffset = 0x03C;
pub const k_ra8_ipc_offset_ipc0nmista: Ra8IpcOffset = 0x080;
pub const k_ra8_ipc_offset_ipc0nmiset: Ra8IpcOffset = 0x084;
pub const k_ra8_ipc_offset_ipc0nmiclr: Ra8IpcOffset = 0x088;
pub const k_ra8_ipc_offset_ipc1nmista: Ra8IpcOffset = 0x090;
pub const k_ra8_ipc_offset_ipc1nmiset: Ra8IpcOffset = 0x094;
pub const k_ra8_ipc_offset_ipc1nmiclr: Ra8IpcOffset = 0x098;
pub const k_ra8_ipc_offset_ipc0_ch0: Ra8IpcOffset = 0x0C0;
pub const k_ra8_ipc_offset_ipc0_ch1: Ra8IpcOffset = 0x0E0;
pub const k_ra8_ipc_offset_ipc1_ch0: Ra8IpcOffset = 0x100;
pub const k_ra8_ipc_offset_ipc1_ch1: Ra8IpcOffset = 0x120;

pub const Ra8IpcLimits = u8;
pub const k_ra8_ipc_sem_count: Ra8IpcLimits = 16;
pub const k_ra8_ipc_nmi_unit_count: Ra8IpcLimits = 2;
pub const k_ra8_ipc_channel_count: Ra8IpcLimits = 4;
pub const k_ra8_ipc_irq_event_count: Ra8IpcLimits = 8;
pub const k_ra8_ipc_fifo_depth: Ra8IpcLimits = 4;
pub const k_ra8_ipc_channel_stride: Ra8IpcLimits = 0x20;
pub const k_ra8_ipc_nmi_stride: Ra8IpcLimits = 0x10;

pub const Ra8IpcUnitId = u8;
pub const k_ra8_ipc_unit_ipc0: Ra8IpcUnitId = 0;
pub const k_ra8_ipc_unit_ipc1: Ra8IpcUnitId = 1;

pub const Ra8IpcCoreId = u8;
pub const k_ra8_ipc_core_cpu0: Ra8IpcCoreId = 0;
pub const k_ra8_ipc_core_cpu1: Ra8IpcCoreId = 1;

pub const Ra8IpcStaMask = u32;
pub const k_ra8_ipc_sta_mask_irq0: Ra8IpcStaMask = 0x00000001;
pub const k_ra8_ipc_sta_mask_irq1: Ra8IpcStaMask = 0x00000002;
pub const k_ra8_ipc_sta_mask_irq2: Ra8IpcStaMask = 0x00000004;
pub const k_ra8_ipc_sta_mask_irq3: Ra8IpcStaMask = 0x00000008;
pub const k_ra8_ipc_sta_mask_irq4: Ra8IpcStaMask = 0x00000010;
pub const k_ra8_ipc_sta_mask_irq5: Ra8IpcStaMask = 0x00000020;
pub const k_ra8_ipc_sta_mask_irq6: Ra8IpcStaMask = 0x00000040;
pub const k_ra8_ipc_sta_mask_irq7: Ra8IpcStaMask = 0x00000080;
pub const k_ra8_ipc_sta_mask_irq_all: Ra8IpcStaMask = 0x000000FF;
pub const k_ra8_ipc_sta_mask_rdy: Ra8IpcStaMask = 0x00010000;
pub const k_ra8_ipc_sta_mask_full: Ra8IpcStaMask = 0x00020000;
pub const k_ra8_ipc_sta_mask_rerr: Ra8IpcStaMask = 0x01000000;
pub const k_ra8_ipc_sta_mask_ferr: Ra8IpcStaMask = 0x02000000;
pub const k_ra8_ipc_sta_mask_event: Ra8IpcStaMask = 0x030000FF;
pub const k_ra8_ipc_sta_mask_err_any: Ra8IpcStaMask = 0x03000000;

pub const Ra8IpcClrMask = u32;
pub const k_ra8_ipc_clr_mask_clr0: Ra8IpcClrMask = 0x00000001;
pub const k_ra8_ipc_clr_mask_clr1: Ra8IpcClrMask = 0x00000002;
pub const k_ra8_ipc_clr_mask_clr2: Ra8IpcClrMask = 0x00000004;
pub const k_ra8_ipc_clr_mask_clr3: Ra8IpcClrMask = 0x00000008;
pub const k_ra8_ipc_clr_mask_clr4: Ra8IpcClrMask = 0x00000010;
pub const k_ra8_ipc_clr_mask_clr5: Ra8IpcClrMask = 0x00000020;
pub const k_ra8_ipc_clr_mask_clr6: Ra8IpcClrMask = 0x00000040;
pub const k_ra8_ipc_clr_mask_clr7: Ra8IpcClrMask = 0x00000080;
pub const k_ra8_ipc_clr_mask_irq_all: Ra8IpcClrMask = 0x000000FF;
pub const k_ra8_ipc_clr_mask_rst: Ra8IpcClrMask = 0x00010000;
pub const k_ra8_ipc_clr_mask_rclr: Ra8IpcClrMask = 0x01000000;
pub const k_ra8_ipc_clr_mask_fclr: Ra8IpcClrMask = 0x02000000;
pub const k_ra8_ipc_clr_mask_all: Ra8IpcClrMask = 0x030100FF;

pub const Ra8IpcIsetMask = u32;
pub const k_ra8_ipc_iset_mask_set0: Ra8IpcIsetMask = 0x00000001;
pub const k_ra8_ipc_iset_mask_set1: Ra8IpcIsetMask = 0x00000002;
pub const k_ra8_ipc_iset_mask_set2: Ra8IpcIsetMask = 0x00000004;
pub const k_ra8_ipc_iset_mask_set3: Ra8IpcIsetMask = 0x00000008;
pub const k_ra8_ipc_iset_mask_set4: Ra8IpcIsetMask = 0x00000010;
pub const k_ra8_ipc_iset_mask_set5: Ra8IpcIsetMask = 0x00000020;
pub const k_ra8_ipc_iset_mask_set6: Ra8IpcIsetMask = 0x00000040;
pub const k_ra8_ipc_iset_mask_set7: Ra8IpcIsetMask = 0x00000080;
pub const k_ra8_ipc_iset_mask_all: Ra8IpcIsetMask = 0x000000FF;

pub const Ra8IpcNmiMask = u32;
pub const k_ra8_ipc_nmi_mask_bit: Ra8IpcNmiMask = 0x00000001;

pub const Ra8IpcSemMask = u32;
pub const k_ra8_ipc_sem_mask_lock: Ra8IpcSemMask = 0x00000001;

pub const Ra8IpcsarMask = u32;
pub const k_ra8_ipcsar_mask_saipcsem0: Ra8IpcsarMask = 0x00000001;
pub const k_ra8_ipcsar_mask_saipcsem1: Ra8IpcsarMask = 0x00000002;
pub const k_ra8_ipcsar_mask_saipcnmi0: Ra8IpcsarMask = 0x00000100;
pub const k_ra8_ipcsar_mask_saipcnmi1: Ra8IpcsarMask = 0x00000200;
pub const k_ra8_ipcsar_mask_saipcir0: Ra8IpcsarMask = 0x00010000;
pub const k_ra8_ipcsar_mask_saipcir1: Ra8IpcsarMask = 0x00020000;
pub const k_ra8_ipcsar_mask_saipcir2: Ra8IpcsarMask = 0x00040000;
pub const k_ra8_ipcsar_mask_saipcir3: Ra8IpcsarMask = 0x00080000;

pub const Ra8IpcparMask = u32;
pub const k_ra8_ipcpar_mask_paipcsem0: Ra8IpcparMask = 0x00000001;
pub const k_ra8_ipcpar_mask_paipcsem1: Ra8IpcparMask = 0x00000002;
pub const k_ra8_ipcpar_mask_paipcnmi0: Ra8IpcparMask = 0x00000100;
pub const k_ra8_ipcpar_mask_paipcnmi1: Ra8IpcparMask = 0x00000200;
pub const k_ra8_ipcpar_mask_paipcir0: Ra8IpcparMask = 0x00010000;
pub const k_ra8_ipcpar_mask_paipcir1: Ra8IpcparMask = 0x00020000;
pub const k_ra8_ipcpar_mask_paipcir2: Ra8IpcparMask = 0x00040000;
pub const k_ra8_ipcpar_mask_paipcir3: Ra8IpcparMask = 0x00080000;

pub const Ra8IpcAttrShift = u8;
pub const k_ra8_ipc_attr_shift_ir_base: Ra8IpcAttrShift = 16;
pub const k_ra8_ipc_attr_shift_nmi_base: Ra8IpcAttrShift = 8;

pub const Ra8IpcElcEvent = u16;
pub const k_ra8_ipc_elc_event_irq0: Ra8IpcElcEvent = 0x05B;
pub const k_ra8_ipc_elc_event_irq1: Ra8IpcElcEvent = 0x05C;

pub const Ra8IpcSemAttrGroup = u8;
pub const k_ra8_ipc_sem_group_low: Ra8IpcSemAttrGroup = 0;
pub const k_ra8_ipc_sem_group_high: Ra8IpcSemAttrGroup = 1;

pub const RIpcChannelRegs = extern struct {
    STA: u32,
    ISET: u32,
    TXD: u32,
    RXD: u32,
    CLR: u32,
    _pad: [3]u32,
};

pub const RIpcNmiRegs = extern struct {
    NMISTA: u32,
    NMISET: u32,
    NMICLR: u32,
    _pad: u32,
};

pub inline fn ra8_ipc_channel(channel: u8) ?*volatile RIpcChannelRegs {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(@as(u16, k_ra8_ipc_channel_count)))) return null;
    const base: usize = @as(usize, @intCast(k_ra8_ipc_base_addr)) + @as(usize, k_ra8_ipc_offset_ipc0_ch0) + (@as(usize, channel) * @as(usize, k_ra8_ipc_channel_stride));
    return @ptrFromInt(@as(usize, @intCast(base)));
}

pub inline fn ra8_ipc_nmi(unit: u8) ?*volatile RIpcNmiRegs {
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

// Phase B compat aliases for external callers outside libs/hal.
pub const ra8_ipc_core_id_t = Ra8IpcCoreId;
pub const ra8_ipc_sem_attr_group_t = Ra8IpcSemAttrGroup;

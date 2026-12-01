//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Portable fault classification from Armv8-M SCB fault-status registers,
//! matching `arch_fault_kind_t` and `arch_fault_info_t` in `arch/arch.h`.

const scb = @import("fault_scb");

/// Portable fault classification (`arch_fault_kind_t` in `arch/arch.h`).
pub const Kind = enum(u8) {
    unknown = 0,
    hard = 1,
    memory = 2,
    bus = 3,
    usage = 4,
    secure = 5,
    debug = 6,
};

/// `K_ARCH_FAULT_RAW_MAX` from `arch/arch.h`.
pub const raw_max: usize = 8;

/// Portable fault snapshot (`arch_fault_info_t` in `arch/arch.h`).
pub const Info = extern struct {
    kind: Kind,
    address_valid: bool,
    address: u32,
    pc: u32,
    raw_count: u8,
    raw: [raw_max]u32,
};

const cfsr_mmfsr_mask: u32 = 0x0000_00FF;
const cfsr_bfsr_mask: u32 = 0x0000_FF00;
const cfsr_ufsr_mask: u32 = 0xFFFF_0000;
const cfsr_mmarvalid: u32 = 1 << 7;
const cfsr_bfarvalid: u32 = 1 << 15;
const sfsr_sfarvalid: u32 = 1 << 6;

/// Classify an Armv8-M SCB fault snapshot into the portable `arch_fault_info_t`.
/// Precedence follows specificity: SecureFault, MemManage, BusFault, UsageFault,
/// DebugMonitor, HardFault, else unknown.
pub fn fromScb(fs: scb.FaultStatus, pc: u32) Info {
    var kind: Kind = .unknown;
    var addr_valid = false;
    var fault_addr: u32 = 0;

    if (fs.sfsr != 0) {
        kind = .secure;
        if (fs.sfsr & sfsr_sfarvalid != 0) {
            addr_valid = true;
            fault_addr = fs.sfar;
        }
    } else if (fs.cfsr & cfsr_mmfsr_mask != 0) {
        kind = .memory;
        if (fs.cfsr & cfsr_mmarvalid != 0) {
            addr_valid = true;
            fault_addr = fs.mmfar;
        }
    } else if (fs.cfsr & cfsr_bfsr_mask != 0) {
        kind = .bus;
        if (fs.cfsr & cfsr_bfarvalid != 0) {
            addr_valid = true;
            fault_addr = fs.bfar;
        }
    } else if (fs.cfsr & cfsr_ufsr_mask != 0) {
        kind = .usage;
    } else if (fs.dfsr != 0) {
        kind = .debug;
    } else if (fs.hfsr != 0) {
        kind = .hard;
    }

    return .{
        .kind = kind,
        .address_valid = addr_valid,
        .address = fault_addr,
        .pc = pc,
        .raw_count = raw_max,
        .raw = .{
            fs.cfsr,
            fs.hfsr,
            fs.dfsr,
            fs.mmfar,
            fs.bfar,
            fs.afsr,
            fs.sfsr,
            fs.sfar,
        },
    };
}

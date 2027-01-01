//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for Arm Ethos-U55 NPU driver foundation (RA8FW-1530).
//! Own archive member so RA8D2 images do not pull it.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const npu = @import("internal/npu.zig");

const tag = "NPU";

var state: npu.State = .{};

const Hw = common.FixedMmio(npu.base_addr);

const Ops = struct {
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const info = common.Log(tag).info;
    pub const err = common.Log(tag).err;
    pub fn errCode(_: Ops, msg: [:0]const u8, code: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", code);
    }
    pub fn wfi(_: Ops) void {
        if (comptime builtin.os.tag == .freestanding and builtin.cpu.arch == .thumb) {
            asm volatile ("wfi");
        }
    }
};

pub fn ra8_npu_init() u16 {
    return npu.init(Hw{}, Ops{}, &state);
}

pub fn ra8_npu_deinit() u16 {
    return npu.deinit(Ops{}, &state);
}

pub fn ra8_npu_reset() u16 {
    return npu.reset(Hw{}, Ops{}, &state);
}

pub fn ra8_npu_read_id(out_id: ?*u32) u16 {
    return npu.readReg(Hw{}, Ops{}, &state, npu.off_id, out_id, "out_id must not be nullptr", "npu_read_id: not initialized");
}

pub fn ra8_npu_read_config(out_config: ?*u32) u16 {
    return npu.readReg(Hw{}, Ops{}, &state, npu.off_config, out_config, "out_config must not be nullptr", "npu_read_config: not initialized");
}

pub fn ra8_npu_read_prot(out_prot: ?*u32) u16 {
    return npu.readReg(Hw{}, Ops{}, &state, npu.off_prot, out_prot, "out_prot must not be nullptr", "npu_read_prot: not initialized");
}

pub fn ra8_npu_read_qread(out_qread: ?*u32) u16 {
    return npu.readReg(Hw{}, Ops{}, &state, npu.off_qread, out_qread, "out_qread must not be nullptr", "npu_read_qread: not initialized");
}

pub fn ra8_npu_submit(job: ?*const npu.NpuJob) u16 {
    return npu.submit(Hw{}, Ops{}, &state, job);
}

pub fn ra8_npu_run() u16 {
    return npu.run(Hw{}, Ops{}, &state);
}

pub fn ra8_npu_read_status(out: ?*npu.NpuStatus) u16 {
    return npu.readStatus(Hw{}, Ops{}, &state, out);
}

pub fn ra8_npu_poll(out_done: ?*bool) u16 {
    return npu.poll(Hw{}, Ops{}, &state, out_done);
}

pub fn ra8_npu_wait() u16 {
    return npu.wait(Hw{}, Ops{}, &state);
}

pub fn ra8_npu_clear_irq() u16 {
    return npu.clearIrq(Hw{}, Ops{}, &state);
}

pub fn ra8_npu_irq_arm() u16 {
    return npu.irqArm(Ops{}, &state);
}

pub fn ra8_npu_irq_handler(_: ?*anyopaque) void {
    npu.irqHandler(Hw{}, Ops{}, &state);
}

pub fn ra8_npu_wait_irq() u16 {
    return npu.waitIrq(Ops{}, &state);
}

pub fn ra8_npu_configure_memory(qconfig: u32, regioncfg: u32) u16 {
    return npu.configureMemory(Hw{}, Ops{}, &state, qconfig, regioncfg);
}

pub fn ra8_npu_pmu_enable() u16 {
    return npu.pmuEnable(Hw{}, Ops{}, &state);
}

pub fn ra8_npu_pmu_read_cycles(out_cycles: ?*u64) u16 {
    return npu.pmuReadCycles(Hw{}, Ops{}, &state, out_cycles);
}

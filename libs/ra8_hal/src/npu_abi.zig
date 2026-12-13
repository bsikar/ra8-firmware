//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for Arm Ethos-U55 NPU driver foundation (RA8FW-1530),
//! replacing ra8_npu.c. Own archive member so RA8D2 images do not pull it.

const builtin = @import("builtin");
const common = @import("abi_common.zig");
const npu = @import("internal/npu.zig");

const tag = "NPU";

extern fn ra8_mstp_enable(id: u16) u16;
extern fn ra8_mstp_disable(id: u16) u16;

var state: npu.State = .{};

const Hw = struct {
    fn ptr(off: usize) *volatile u32 {
        return @ptrFromInt(npu.base_addr + off);
    }
    pub fn read32(_: Hw, off: usize) u32 {
        return ptr(off).*;
    }
    pub fn write32(_: Hw, off: usize, val: u32) void {
        ptr(off).* = val;
    }
};

const Ops = struct {
    pub fn mstpEnable(_: Ops, id: u16) u16 {
        return ra8_mstp_enable(id);
    }
    pub fn mstpDisable(_: Ops, id: u16) u16 {
        return ra8_mstp_disable(id);
    }
    pub fn info(_: Ops, msg: [*:0]const u8) void {
        common.ra8_log_emit_info(tag, msg);
    }
    pub fn err(_: Ops, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn errCode(_: Ops, msg: [*:0]const u8, code: u16) void {
        common.ra8_log_emit_error(tag, msg);
        common.ra8_log_emit_error_val(tag, "Error", code);
    }
    pub fn wfi(_: Ops) void {
        if (comptime builtin.os.tag == .freestanding and builtin.cpu.arch == .thumb) {
            asm volatile ("wfi");
        }
    }
};

export fn ra8_npu_init() u16 {
    return npu.init(Hw{}, Ops{}, &state);
}

export fn ra8_npu_deinit() u16 {
    return npu.deinit(Ops{}, &state);
}

export fn ra8_npu_reset() u16 {
    return npu.reset(Hw{}, Ops{}, &state);
}

export fn ra8_npu_read_id(out_id: ?*u32) u16 {
    return npu.readReg(Hw{}, Ops{}, &state, npu.off_id, out_id, "out_id must not be nullptr", "npu_read_id: not initialized");
}

export fn ra8_npu_read_config(out_config: ?*u32) u16 {
    return npu.readReg(Hw{}, Ops{}, &state, npu.off_config, out_config, "out_config must not be nullptr", "npu_read_config: not initialized");
}

export fn ra8_npu_read_prot(out_prot: ?*u32) u16 {
    return npu.readReg(Hw{}, Ops{}, &state, npu.off_prot, out_prot, "out_prot must not be nullptr", "npu_read_prot: not initialized");
}

export fn ra8_npu_read_qread(out_qread: ?*u32) u16 {
    return npu.readReg(Hw{}, Ops{}, &state, npu.off_qread, out_qread, "out_qread must not be nullptr", "npu_read_qread: not initialized");
}

export fn ra8_npu_submit(job: ?*const npu.NpuJob) u16 {
    return npu.submit(Hw{}, Ops{}, &state, job);
}

export fn ra8_npu_run() u16 {
    return npu.run(Hw{}, Ops{}, &state);
}

export fn ra8_npu_read_status(out: ?*npu.NpuStatus) u16 {
    return npu.readStatus(Hw{}, Ops{}, &state, out);
}

export fn ra8_npu_poll(out_done: ?*bool) u16 {
    return npu.poll(Hw{}, Ops{}, &state, out_done);
}

export fn ra8_npu_wait() u16 {
    return npu.wait(Hw{}, Ops{}, &state);
}

export fn ra8_npu_clear_irq() u16 {
    return npu.clearIrq(Hw{}, Ops{}, &state);
}

export fn ra8_npu_irq_arm() u16 {
    return npu.irqArm(Ops{}, &state);
}

export fn ra8_npu_irq_handler(_: ?*anyopaque) void {
    npu.irqHandler(Hw{}, Ops{}, &state);
}

export fn ra8_npu_wait_irq() u16 {
    return npu.waitIrq(Ops{}, &state);
}

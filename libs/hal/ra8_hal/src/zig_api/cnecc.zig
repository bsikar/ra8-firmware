//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` CANFD MRAM ECC (CNECC).

const cnecc_mod = @import("../internal/cnecc.zig");

pub const InstanceCfg = cnecc_mod.InstanceCfg;
pub const Config = cnecc_mod.Config;
pub const Status = cnecc_mod.Status;
pub const Counters = cnecc_mod.Counters;
pub const Inject = cnecc_mod.Inject;
pub const ErrorFn = cnecc_mod.ErrorFn;

pub const ra8_cnecc_init = @import("../cnecc.zig").ra8_cnecc_init;
pub const ra8_cnecc_deinit = @import("../cnecc.zig").ra8_cnecc_deinit;
pub const ra8_cnecc_enable_instance = @import("../cnecc.zig").ra8_cnecc_enable_instance;
pub const ra8_cnecc_disable_instance = @import("../cnecc.zig").ra8_cnecc_disable_instance;
pub const ra8_cnecc_enter_standby = @import("../cnecc.zig").ra8_cnecc_enter_standby;
pub const ra8_cnecc_exit_standby = @import("../cnecc.zig").ra8_cnecc_exit_standby;
pub const ra8_cnecc_set_irq_enables = @import("../cnecc.zig").ra8_cnecc_set_irq_enables;
pub const ra8_cnecc_set_correction_permission = @import("../cnecc.zig").ra8_cnecc_set_correction_permission;
pub const ra8_cnecc_get_status = @import("../cnecc.zig").ra8_cnecc_get_status;
pub const ra8_cnecc_get_counters = @import("../cnecc.zig").ra8_cnecc_get_counters;
pub const ra8_cnecc_reset_counters = @import("../cnecc.zig").ra8_cnecc_reset_counters;
pub const ra8_cnecc_set_counter_mirror = @import("../cnecc.zig").ra8_cnecc_set_counter_mirror;
pub const ra8_cnecc_clear_status = @import("../cnecc.zig").ra8_cnecc_clear_status;
pub const ra8_cnecc_inject_fault = @import("../cnecc.zig").ra8_cnecc_inject_fault;
pub const ra8_cnecc_test_mode_disable = @import("../cnecc.zig").ra8_cnecc_test_mode_disable;
pub const ra8_cnecc_test_mode_active = @import("../cnecc.zig").ra8_cnecc_test_mode_active;
pub const ra8_cnecc_attach_handler = @import("../cnecc.zig").ra8_cnecc_attach_handler;
pub const ra8_cnecc_attach_isr = @import("../cnecc.zig").ra8_cnecc_attach_isr;
pub const ra8_cnecc_detach_isr = @import("../cnecc.zig").ra8_cnecc_detach_isr;
pub const ra8_cnecc_dispatch = @import("../cnecc.zig").ra8_cnecc_dispatch;
pub const ra8_cnecc_dispatch_overflow = @import("../cnecc.zig").ra8_cnecc_dispatch_overflow;
pub const ra8_cnecc_open = @import("../cnecc.zig").ra8_cnecc_open;
pub const ra8_cnecc_compute = @import("../cnecc.zig").ra8_cnecc_compute;
pub const ra8_cnecc_verify = @import("../cnecc.zig").ra8_cnecc_verify;

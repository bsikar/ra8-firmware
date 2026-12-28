// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig host-test mock module (`ra8_test_mocks`).
//!
//! Exposes both structured sub-modules (`fake_mmap`, `fake_mmio`, `fake_time`,
//! `fake_xspi_flash`, `fake_irq`, `fake_dma`, `fake_world`, `host_asm_stub`)
//! and flat top-level `ra8_fake_*` aliases.
//!
//! Also forces emission of the remaining W5C-only C-ABI boundary exports in
//! `ra8_host_asm_stub.zig` (7 `ra8_hw_*`) and `ra8_fake_mmio.zig` (4
//! `ra8_fake_mmio_{wait_eval,poll,read_to_set32,write1_clear32}`).

pub const fake_mmap = @import("ra8_fake_mmap_regions.zig");
pub const fake_mmio = @import("ra8_fake_mmio.zig");
pub const fake_time = @import("ra8_fake_time.zig");
pub const fake_xspi_flash = @import("ra8_fake_xspi_flash.zig");
pub const fake_irq = @import("ra8_fake_irq.zig");
pub const fake_dma = @import("ra8_fake_dma.zig");
pub const fake_world = @import("ra8_fake_world.zig");
pub const host_asm_stub = @import("ra8_host_asm_stub.zig");

// Flat top-level re-exports matching the canonical Wave 5B mock contract.
pub const ra8_fake_mmap_reset = fake_mmap.reset;

pub const ra8_fake_mmio_max_faults = fake_mmio.ra8_fake_mmio_max_faults;
pub const PollHook = fake_mmio.PollHook;
pub const WaitHook = fake_mmio.WaitHook;
pub const ra8_fake_mmio_reset = fake_mmio.reset;
pub const ra8_fake_mmio_fail_wait = fake_mmio.failWait;
pub const ra8_fake_mmio_satisfy_after = fake_mmio.satisfyAfter;
pub const ra8_fake_mmio_fail_nth_wait = fake_mmio.failNthWait;
pub const ra8_fake_mmio_set_poll_hook = fake_mmio.setPollHook;
pub const ra8_fake_mmio_set_wait_hook = fake_mmio.setWaitHook;
pub const ra8_fake_mmio_wait_eval = fake_mmio.ra8_fake_mmio_wait_eval;
pub const ra8_fake_mmio_poll = fake_mmio.ra8_fake_mmio_poll;
pub const ra8_fake_mmio_read_to_set32 = fake_mmio.ra8_fake_mmio_read_to_set32;
pub const ra8_fake_mmio_write1_clear32 = fake_mmio.ra8_fake_mmio_write1_clear32;

pub const ra8_fake_time_reset = fake_time.reset;
pub const ra8_fake_time_advance_ms = fake_time.advanceMs;

pub const ra8_fake_xspi_flash_bytes = fake_xspi_flash.flash_bytes;
pub const ra8_fake_xspi_flash_jedec_id = fake_xspi_flash.jedec_id;
pub const ra8_fake_xspi_flash_status_idle = fake_xspi_flash.status_idle;
pub const ra8_fake_xspi_flash_busy_forever = fake_xspi_flash.busy_forever;
pub const ra8_fake_xspi_flash_install = fake_xspi_flash.install;
pub const ra8_fake_xspi_flash_set_busy_polls = fake_xspi_flash.setBusyPolls;

pub const ra8_fake_irq_fire = fake_irq.fire;

pub const ra8_fake_dma_memcpy = fake_dma.memcpy;
pub const ra8_fake_dma_complete = fake_dma.complete;

pub const ra8_fake_world_max_regions = fake_world.ra8_fake_world_max_regions;
pub const Ra8FakeWorldAttr = fake_world.WorldAttr;
pub const ra8_fake_world_attr_secure = fake_world.attr_secure;
pub const ra8_fake_world_attr_ns = fake_world.attr_ns;
pub const ra8_fake_world_reset = fake_world.reset;
pub const ra8_fake_world_mark_ns = fake_world.markNs;
pub const ra8_fake_world_mark_s = fake_world.markS;
pub const ra8_fake_world_check_ns_range = fake_world.checkNsRange;

comptime {
    _ = host_asm_stub;
    _ = fake_mmio;
}

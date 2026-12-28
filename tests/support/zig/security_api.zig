// FILE-SIZE-OK: pure-Zig test ABI compatibility definitions migrated from deleted C headers
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig C-ABI compatibility surface for `tests/security/tests/*.zig`,
//! replacing per-suite `translate-c` header imports without altering test behavior.

const common = @import("host_common_api");
const soc = @import("ra8_regs");
const fw_secure_app = @import("fw_secure_app");
const fw_crypto = @import("fw_crypto");
const ra8_rot = @import("ra8_rot");
const ra8_tz = @import("ra8_tz_secure_boot");

// ---- fw_core.err (via host_common_api) ----------------------------------
pub const Ra8Err = common.Ra8Err;
pub const k_ra8_ok = common.k_ra8_ok;
pub const k_ra8_fail = common.k_ra8_fail;
pub const k_ra8_err_no_mem = common.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = common.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = common.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = common.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = common.k_ra8_err_not_supported;
pub const k_ra8_err_timeout = common.k_ra8_err_timeout;
pub const k_ra8_err_busy = common.k_ra8_err_busy;
pub const k_ra8_err_no_data = common.k_ra8_err_no_data;
pub const k_ra8_err_would_block = common.k_ra8_err_would_block;
pub const k_ra8_err_exists = common.k_ra8_err_exists;
pub const k_ra8_err_empty = common.k_ra8_err_empty;
pub const k_ra8_err_cancelled = common.k_ra8_err_cancelled;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_estop = common.k_ra8_err_estop;
pub const k_ra8_err_not_empty = common.k_ra8_err_not_empty;
pub const k_ra8_err_access_denied = common.k_ra8_err_access_denied;

pub const k_ra8_err_hw_init_failed = common.k_ra8_err_hw_init_failed;
pub const k_ra8_err_hw_not_ready = common.k_ra8_err_hw_not_ready;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_hw_error = common.k_ra8_err_hw_error;
pub const k_ra8_err_gpio_conflict = common.k_ra8_err_gpio_conflict;
pub const k_ra8_err_gpio_invalid_port = common.k_ra8_err_gpio_invalid_port;
pub const k_ra8_err_gpio_invalid_pin = common.k_ra8_err_gpio_invalid_pin;
pub const k_ra8_err_out_of_range = common.k_ra8_err_out_of_range;
pub const k_ra8_err_hw_unmapped = common.k_ra8_err_hw_unmapped;

pub const k_ra8_err_rtos_error = common.k_ra8_err_rtos_error;
pub const k_ra8_err_rtos_thread_create = common.k_ra8_err_rtos_thread_create;
pub const k_ra8_err_rtos_semaphore = common.k_ra8_err_rtos_semaphore;
pub const k_ra8_err_rtos_mutex = common.k_ra8_err_rtos_mutex;
pub const k_ra8_err_rtos_queue = common.k_ra8_err_rtos_queue;
pub const k_ra8_err_rtos_timer = common.k_ra8_err_rtos_timer;

pub const k_ra8_err_comm_error = common.k_ra8_err_comm_error;
pub const k_ra8_err_spi_error = common.k_ra8_err_spi_error;
pub const k_ra8_err_uart_error = common.k_ra8_err_uart_error;
pub const k_ra8_err_i2c_error = common.k_ra8_err_i2c_error;
pub const k_ra8_err_crc_mismatch = common.k_ra8_err_crc_mismatch;
pub const k_ra8_err_protocol_error = common.k_ra8_err_protocol_error;
pub const k_ra8_err_nack = common.k_ra8_err_nack;
pub const k_ra8_err_conflict = common.k_ra8_err_conflict;
pub const k_ra8_err_retry_limit = common.k_ra8_err_retry_limit;

pub const k_ra8_err_validation_failed = common.k_ra8_err_validation_failed;
pub const k_ra8_err_checksum_mismatch = common.k_ra8_err_checksum_mismatch;
pub const k_ra8_err_range_check_failed = common.k_ra8_err_range_check_failed;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;
pub const k_ra8_err_decomp_output_cap = common.k_ra8_err_decomp_output_cap;
pub const k_ra8_err_decomp_ratio = common.k_ra8_err_decomp_ratio;
pub const k_ra8_err_decomp_entries = common.k_ra8_err_decomp_entries;
pub const k_ra8_err_decomp_depth = common.k_ra8_err_decomp_depth;
pub const k_ra8_err_decomp_iterations = common.k_ra8_err_decomp_iterations;

// ---- Host fake MMAP / MMIO / MSTP (via host_common_api) -----------------
pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const Ra8FakeMmioLimits = common.Ra8FakeMmioLimits;
pub const k_ra8_fake_mmio_max_faults = common.k_ra8_fake_mmio_max_faults;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_mmio_set_wait_hook = common.ra8_fake_mmio_set_wait_hook;

pub const Ra8Mstp = common.Ra8Mstp;
pub const k_ra8_mstp_rsip = common.k_ra8_mstp_rsip;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;

// ---- Logging (`libs/core/fw_core/inc/ra8_log.h` + `log_abi.zig`) ----------------
// Note: `ra8_log_byte_sink_fn_t` is per-byte `(void* ctx, uint8_t byte)`.
pub const Ra8LogByteSinkFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;
pub extern fn ra8_log_set_byte_sink(sink: Ra8LogByteSinkFn, ctx: ?*anyopaque) callconv(.c) void;

// ---- Port / pin constants (`soc.common` / `ra8_port_constants.h`) ----------
pub const Ra8Port = soc.common.ra8_port_t;
pub const k_ra8_port_count = soc.common.k_ra8_port_count;
pub const k_ra8_port_max = soc.common.k_ra8_port_max;
pub const Ra8Pin = soc.common.ra8_pin_t;
pub const k_ra8_pin_count = soc.common.k_ra8_pin_count;
pub const k_ra8_pin_max = soc.common.k_ra8_pin_max;
pub const Ra8PortPin = soc.common.ra8_port_pin_t;
pub const k_ra8_pin_none = soc.common.k_ra8_pin_none;
pub const k_ra8_pin_led1 = soc.common.k_ra8_pin_led1;
pub const k_ra8_pin_led2 = soc.common.k_ra8_pin_led2;
pub const k_ra8_pin_led3 = soc.common.k_ra8_pin_led3;

// ---- DLM registers (`soc.dlm` / `ra8_dlm_regs.h`) --------------------------
pub const Ra8DlmRegAddr = soc.dlm.ra8_dlm_reg_addr_t;
pub const k_ra8_pscu_base_addr = soc.dlm.k_ra8_pscu_base_addr;
pub const k_ra8_pscu_ns_base_addr = soc.dlm.k_ra8_pscu_ns_base_addr;
pub const k_ra8_dlmmon_addr = soc.dlm.k_ra8_dlmmon_addr;
pub const k_ra8_dlmmon_ns_addr = soc.dlm.k_ra8_dlmmon_ns_addr;
pub const k_ra8_cpu_dbg_base_addr = soc.dlm.k_ra8_cpu_dbg_base_addr;
pub const k_ra8_cpu_dbg_ns_base_addr = soc.dlm.k_ra8_cpu_dbg_ns_base_addr;
pub const k_ra8_cpu_dbg_dbgstr_addr = soc.dlm.k_ra8_cpu_dbg_dbgstr_addr;
pub const k_ra8_cpu_dbg_dbgstopcr_addr = soc.dlm.k_ra8_cpu_dbg_dbgstopcr_addr;
pub const k_ra8_cpu_dbg_dbgauth0_addr = soc.dlm.k_ra8_cpu_dbg_dbgauth0_addr;
pub const k_ra8_cpu_dbg_alctrl_addr = soc.dlm.k_ra8_cpu_dbg_alctrl_addr;
pub const k_ra8_dlmmon_state_mask = soc.dlm.k_ra8_dlmmon_state_mask;
pub const k_ra8_dlmmon_state_oem_default = soc.dlm.k_ra8_dlmmon_state_oem_default;
pub const k_ra8_dlmmon_state_rma_req = soc.dlm.k_ra8_dlmmon_state_rma_req;
pub const k_ra8_dlmmon_state_rma_ack = soc.dlm.k_ra8_dlmmon_state_rma_ack;
pub const k_ra8_dlmmon_state_rma_ret = soc.dlm.k_ra8_dlmmon_state_rma_ret;
pub const k_ra8_dbgauth0_dbgen0 = soc.dlm.k_ra8_dbgauth0_dbgen0;
pub const k_ra8_dbgauth0_dbgen1 = soc.dlm.k_ra8_dbgauth0_dbgen1;
pub const k_ra8_dbgauth0_niden0 = soc.dlm.k_ra8_dbgauth0_niden0;
pub const k_ra8_dbgauth0_niden1 = soc.dlm.k_ra8_dbgauth0_niden1;
pub const k_ra8_dbgauth0_deviceen = soc.dlm.k_ra8_dbgauth0_deviceen;
pub const k_ra8_dbgauth0_swdbg = soc.dlm.k_ra8_dbgauth0_swdbg;
pub const k_ra8_dbgauth0_all_enables = soc.dlm.k_ra8_dbgauth0_all_enables;
pub const k_ra8_dbgstr_cdbgpwrupreq = soc.dlm.k_ra8_dbgstr_cdbgpwrupreq;
pub const k_ra8_dbgstr_cdbgpwrupack = soc.dlm.k_ra8_dbgstr_cdbgpwrupack;
pub const k_ra8_alctrl_al_mask = soc.dlm.k_ra8_alctrl_al_mask;
pub const k_ra8_alctrl_failcnt_mask = soc.dlm.k_ra8_alctrl_failcnt_mask;
pub const k_ra8_alctrl_failcnt_shift = soc.dlm.k_ra8_alctrl_failcnt_shift;
pub const k_ra8_alctrl_al0 = soc.dlm.k_ra8_alctrl_al0;
pub const k_ra8_alctrl_al1 = soc.dlm.k_ra8_alctrl_al1;
pub const k_ra8_alctrl_al2 = soc.dlm.k_ra8_alctrl_al2;

// ---- Board memmap & target model (`ra8_board_memmap.h`, `ra8_target_model.h`)
pub const Ra8BoardMemmapBase = usize;
pub const k_ra8_board_mram_base: Ra8BoardMemmapBase = 0x02000000;
pub const k_ra8_board_ofs_cfg_base: Ra8BoardMemmapBase = 0x02C9F000;
pub const k_ra8_board_ofs_otp_base: Ra8BoardMemmapBase = 0x02E07000;
pub const k_ra8_board_itcm_base: Ra8BoardMemmapBase = 0x00000000;
pub const k_ra8_board_dtcm_base: Ra8BoardMemmapBase = 0x20000000;
pub const k_ra8_board_sram_base: Ra8BoardMemmapBase = 0x22000000;
pub const k_ra8_board_noinit_base: Ra8BoardMemmapBase = 0x220FFF00;
pub const k_ra8_board_sdram_base: Ra8BoardMemmapBase = 0x68000000;
pub const k_ra8_board_ns_mram_base: Ra8BoardMemmapBase = 0x12080000;
pub const k_ra8_board_ns_sram_base: Ra8BoardMemmapBase = 0x32100000;

pub const Ra8BoardMemmapSize = u32;
pub const k_ra8_board_mram_size: Ra8BoardMemmapSize = 0x00100000;
pub const k_ra8_board_sram_size: Ra8BoardMemmapSize = 0x000FFF00;
pub const k_ra8_board_noinit_size: Ra8BoardMemmapSize = 0x00000100;
pub const k_ra8_board_ns_mram_size: Ra8BoardMemmapSize = 0x00080000;
pub const k_ra8_board_ns_sram_size: Ra8BoardMemmapSize = 0x000A0000;

pub const k_ra8_periph_bus_base_addr: usize = 0x40000000;
pub const k_ra8_periph_bus_ns_base_addr: usize = 0x50000000;

// ---- SAU (`soc.sau` + `ra8_sau.h`) -----------------------------------------
pub const RSauRegs = soc.sau.r_sau_regs_t;
pub const k_ra8_sau_ctrl_enable = soc.sau.k_ra8_sau_ctrl_enable;
pub const k_ra8_sau_ctrl_allns = soc.sau.k_ra8_sau_ctrl_allns;
pub const k_ra8_sau_rlar_enable = soc.sau.k_ra8_sau_rlar_enable;
pub const k_ra8_sau_rlar_nsc = soc.sau.k_ra8_sau_rlar_nsc;
pub const ra8_sau_regs = soc.sau.ra8_sau_regs;

pub extern fn ra8_sau_is_enabled() callconv(.c) bool;
pub extern fn ra8_sau_region_count() callconv(.c) u8;

// ---- TrustZone IPC attribution & secure boot (`ra8_tz_ipc_attr.h`, `ra8_tz_secure_boot.h`)
pub const Ra8TzIpcWorld = u8;
pub const k_ra8_tz_ipc_world_secure: Ra8TzIpcWorld = 0;
pub const k_ra8_tz_ipc_world_non_secure: Ra8TzIpcWorld = 1;

pub const Ra8TzIpcAccess = u8;
pub const k_ra8_tz_ipc_access_privileged: Ra8TzIpcAccess = 0;
pub const k_ra8_tz_ipc_access_unprivileged: Ra8TzIpcAccess = 1;

pub const Ra8TzIpcTarget = u8;
pub const k_ra8_tz_ipc_target_sem_low: Ra8TzIpcTarget = 0;
pub const k_ra8_tz_ipc_target_sem_high: Ra8TzIpcTarget = 1;
pub const k_ra8_tz_ipc_target_nmi_unit0: Ra8TzIpcTarget = 2;
pub const k_ra8_tz_ipc_target_nmi_unit1: Ra8TzIpcTarget = 3;
pub const k_ra8_tz_ipc_target_channel0: Ra8TzIpcTarget = 4;
pub const k_ra8_tz_ipc_target_channel1: Ra8TzIpcTarget = 5;
pub const k_ra8_tz_ipc_target_channel2: Ra8TzIpcTarget = 6;
pub const k_ra8_tz_ipc_target_channel3: Ra8TzIpcTarget = 7;
pub const k_ra8_tz_ipc_target_count: Ra8TzIpcTarget = 8;

pub const Ra8TzIpcTargetAttr = extern struct {
    world: Ra8TzIpcWorld = 0,
    access: Ra8TzIpcAccess = 0,
};

pub const Ra8TzIpcAttribution = extern struct {
    target: [k_ra8_tz_ipc_target_count]Ra8TzIpcTargetAttr = @splat(.{}),
};

pub fn ra8_tz_ipc_attribution_encode(
    cfg: ?*const Ra8TzIpcAttribution,
    out_ipcsar: ?*u32,
    out_ipcpar: ?*u32,
) Ra8Err {
    return ra8_tz.abi.ra8_tz_ipc_attribution_encode(@ptrCast(@alignCast(cfg)), out_ipcsar, out_ipcpar);
}
pub fn ra8_tz_ipc_attribution_cpu1_pingpong(out_cfg: ?*Ra8TzIpcAttribution) Ra8Err {
    return ra8_tz.abi.ra8_tz_ipc_attribution_cpu1_pingpong(@ptrCast(@alignCast(out_cfg)));
}
pub fn ra8_tz_secure_boot_security_init_map(cfg: ?*const Ra8TzIpcAttribution) Ra8Err {
    return ra8_tz.abi.ra8_tz_secure_boot_security_init_map(@ptrCast(@alignCast(cfg)));
}

pub const Ra8TzSauRegion = u8;
pub const k_ra8_tz_sau_region_code_nsc: Ra8TzSauRegion = 0;
pub const k_ra8_tz_sau_region_ns_mram: Ra8TzSauRegion = 1;
pub const k_ra8_tz_sau_region_sram_nsc: Ra8TzSauRegion = 2;
pub const k_ra8_tz_sau_region_ns_sram: Ra8TzSauRegion = 3;
pub const k_ra8_tz_sau_region_ns_periph: Ra8TzSauRegion = 4;
pub const k_ra8_tz_sau_region_count: Ra8TzSauRegion = 5;

pub const Ra8TzSecureBootStep = u8;
pub const k_ra8_tz_secure_boot_step_idle: Ra8TzSecureBootStep = 0;
pub const k_ra8_tz_secure_boot_step_sau_done: Ra8TzSecureBootStep = 1;
pub const k_ra8_tz_secure_boot_step_prcr_unlocked: Ra8TzSecureBootStep = 2;
pub const k_ra8_tz_secure_boot_step_ipcsar_written: Ra8TzSecureBootStep = 3;
pub const k_ra8_tz_secure_boot_step_prcr_relocked: Ra8TzSecureBootStep = 4;
pub const k_ra8_tz_secure_boot_step_blxns_armed: Ra8TzSecureBootStep = 5;
pub const k_ra8_tz_secure_boot_step_branched: Ra8TzSecureBootStep = 6;

pub const k_ra8_tz_ns_rot_header_magic: u32 = 0x3152534E;
pub const k_ra8_tz_ns_rot_header_offset: u8 = 0x40;

pub const Ra8NsRotHeader = extern struct {
    magic: u32 = 0,
    body_len: u32 = 0,
};

pub const ra8_tz_ns_signed_body_len = ra8_tz.abi.ra8_tz_ns_signed_body_len;
pub const ra8_tz_secure_boot_sau_init = ra8_tz.abi.ra8_tz_secure_boot_sau_init;
pub const ra8_tz_secure_boot_security_init = ra8_tz.abi.ra8_tz_secure_boot_security_init;
pub const ra8_tz_secure_boot_jump_ns = ra8_tz.abi.ra8_tz_secure_boot_jump_ns;
pub const ra8_tz_secure_boot_run = ra8_tz.abi.ra8_tz_secure_boot_run;
pub const ra8_tz_secure_boot_host_reset = ra8_tz.abi.ra8_tz_secure_boot_host_reset;
pub fn ra8_tz_secure_boot_get_step() Ra8TzSecureBootStep {
    return ra8_tz.abi.ra8_tz_secure_boot_get_step();
}
pub const ra8_tz_secure_boot_host_blxns_target = ra8_tz.abi.ra8_tz_secure_boot_host_blxns_target;

// ---- fw_secure_app (`key_vault.h`, `ota_commit.h`, internal headers) -------
pub const FwKeyVaultLimits = u16;
pub const k_ra8_key_vault_slots: FwKeyVaultLimits = 8;
pub const k_ra8_key_vault_key_bytes: FwKeyVaultLimits = 32;
pub const k_ra8_key_vault_chal_bytes: FwKeyVaultLimits = 32;
pub const k_ra8_key_vault_digest_bytes: FwKeyVaultLimits = 32;
pub const k_ra8_key_vault_mac_key_bytes: FwKeyVaultLimits = 32;

pub const fw_key_vault_init = fw_secure_app.abi.fw_key_vault_init;
pub const fw_key_vault_store = fw_secure_app.abi.fw_key_vault_store;
pub const fw_key_vault_sha256_xor_challenge = fw_secure_app.abi.fw_key_vault_sha256_xor_challenge;
pub const fw_key_vault_set_mac_key = fw_secure_app.abi.fw_key_vault_set_mac_key;
pub const fw_key_vault_load_mac_key = fw_secure_app.abi.fw_key_vault_load_mac_key;

pub const FwOtaBank = u8;
pub const k_ra8_ota_bank_a: FwOtaBank = 0;
pub const k_ra8_ota_bank_b: FwOtaBank = 1;
pub const k_ra8_ota_bank_config_allowed: u32 = 0x00000003;

pub const fw_ota_commit_reset = fw_secure_app.abi.fw_ota_commit_reset;
pub const fw_ota_commit_swap_bank = fw_secure_app.abi.fw_ota_commit_swap_bank;
pub const fw_ota_commit_pending = fw_secure_app.abi.fw_ota_commit_pending;
pub const fw_ota_commit_set_bank_config = fw_secure_app.abi.fw_ota_commit_set_bank_config;
pub const fw_ota_commit_get_bank_config = fw_secure_app.abi.fw_ota_commit_get_bank_config;

pub const k_ra8_secure_trng_max_bytes: u16 = 256;
pub const priv_ra8_secure_trng_reset = fw_secure_app.abi.trngReset;
pub const priv_ra8_secure_trng_read = fw_secure_app.abi.trngRead;

pub const k_ra8_key_import_blob_bytes: u16 = 48;
pub const k_ra8_key_import_mac_bytes: u16 = 16;
pub const k_ra8_key_import_key_bytes: u16 = 32;
pub const k_ra8_key_import_handle_zero: u16 = 0;
pub const priv_ra8_key_import_reset = fw_secure_app.abi.keyImportReset;
pub const priv_ra8_key_import_seal = fw_secure_app.abi.keyImportSeal;
pub const priv_ra8_key_import_resolve = fw_secure_app.abi.keyImportResolve;
pub const priv_ra8_key_import_build_blob = fw_secure_app.abi.keyImportBuildBlob;

pub const k_ra8_sec_cmac_tag_bytes: u16 = 16;
pub const k_ra8_sec_cmac_key_128: u16 = 16;
pub const k_ra8_sec_cmac_key_256: u16 = 32;
pub const k_ra8_sec_cmac_max_msg_bytes: u16 = 256;
pub const priv_ra8_sec_cmac_compute = fw_secure_app.abi.cmacCompute;
pub const priv_ra8_sec_cmac_verify = fw_secure_app.abi.cmacVerify;

// ---- NSC (`ra8_nsc.h`) -----------------------------------------------------
pub extern fn ra8_nsc_key_vault_challenge(slot: u16, ns_chal: ?[*]const u8, ns_digest: ?[*]u8) callconv(.c) Ra8Err;

// ---- Keycache (`fw_keycache.h`) --------------------------------------------
pub const FwKeycacheEvict = u8;
pub const k_ra8_keycache_evict_lru: FwKeycacheEvict = 0;
pub const k_ra8_keycache_evict_slru: FwKeycacheEvict = 1;

pub const fw_keycache_hash_fn = ?*const fn (?*const anyopaque, u32, ?*anyopaque) callconv(.c) u32;
pub const fw_keycache_render_fn = ?*const fn (?*anyopaque, ?*const anyopaque, ?[*]u8, u32, ?*anyopaque) callconv(.c) Ra8Err;

pub const FwKeycacheCell = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

pub const FwKeycacheCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    key_mem: ?[*]u8 = null,
    key_bytes: u32 = 0,
    user_mem: ?[*]u8 = null,
    user_bytes: u32 = 0,
    meta: ?[*]FwKeycacheCell = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    render: fw_keycache_render_fn = null,
    render_ctx: ?*anyopaque = null,
    evict: FwKeycacheEvict = 0,
    protected_pct: u8 = 0,
    hash: fw_keycache_hash_fn = null,
    hash_ctx: ?*anyopaque = null,
};

pub const FwKeycache = extern struct {
    cfg: FwKeycacheCfg = .{},
    pb_head: i32 = 0,
    pb_tail: i32 = 0,
    pt_head: i32 = 0,
    pt_tail: i32 = 0,
    protected_count: u32 = 0,
    protected_cap: u32 = 0,
    hits: u32 = 0,
    misses: u32 = 0,
    evictions: u32 = 0,
};

pub const FwKeycacheView = extern struct {
    data: ?[*]u8 = null,
    user: ?*anyopaque = null,
};

pub extern fn fw_keycache_init(kc: ?*FwKeycache, cfg: ?*const FwKeycacheCfg) callconv(.c) Ra8Err;
pub extern fn fw_keycache_get(kc: ?*FwKeycache, key: ?*const anyopaque, out_view: ?*FwKeycacheView) callconv(.c) Ra8Err;
pub extern fn fw_keycache_prefetch(kc: ?*FwKeycache, key: ?*const anyopaque) callconv(.c) Ra8Err;
pub extern fn fw_keycache_put(kc: ?*FwKeycache, data: ?[*]const u8) callconv(.c) Ra8Err;
pub extern fn fw_keycache_stats(
    kc: ?*const FwKeycache,
    out_hits: ?*u32,
    out_misses: ?*u32,
    out_evictions: ?*u32,
) callconv(.c) Ra8Err;

// ---- Keyboard & UI rect (`fw_ui.h`, `fw_keyboard.h`) -----------------------
pub const FwUiRect = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

pub const Ra8KbdLimits = u8;
pub const k_ra8_kbd_rows: Ra8KbdLimits = 4;
pub const k_ra8_kbd_max_keys: Ra8KbdLimits = 40;
pub const k_ra8_kbd_text_max: Ra8KbdLimits = 64;
pub const k_ra8_kbd_no_hit: Ra8KbdLimits = 255;

pub const Ra8KbdLayer = u8;
pub const k_ra8_kbd_layer_letters: Ra8KbdLayer = 0;
pub const k_ra8_kbd_layer_numbers: Ra8KbdLayer = 1;
pub const k_ra8_kbd_layer_symbols: Ra8KbdLayer = 2;

pub const Ra8KbdKeyKind = u8;
pub const k_ra8_kbd_key_char: Ra8KbdKeyKind = 0;
pub const k_ra8_kbd_key_space: Ra8KbdKeyKind = 1;
pub const k_ra8_kbd_key_backspace: Ra8KbdKeyKind = 2;
pub const k_ra8_kbd_key_enter: Ra8KbdKeyKind = 3;
pub const k_ra8_kbd_key_shift: Ra8KbdKeyKind = 4;
pub const k_ra8_kbd_key_layer: Ra8KbdKeyKind = 5;

pub const Ra8KbdKey = extern struct {
    rect: FwUiRect = .{},
    ch_lower: u8 = 0,
    ch_upper: u8 = 0,
    kind: Ra8KbdKeyKind = 0,
    aux: u8 = 0,
};

pub const Ra8KbdLayout = extern struct {
    keys: [k_ra8_kbd_max_keys]Ra8KbdKey = @splat(.{}),
    count: u8 = 0,
    shift: bool = false,
    layer: u8 = 0,
    frame: FwUiRect = .{},
};

pub const Ra8KbdText = extern struct {
    buf: [k_ra8_kbd_text_max]u8 = @splat(0),
    len: u8 = 0,
    committed: bool = false,
};

const fw_keyboard = @import("fw_keyboard");

fn kbdFromWire(src: *const Ra8KbdLayout) fw_keyboard.Layout {
    var dst: fw_keyboard.Layout = .{
        .count = src.count,
        .shift = src.shift,
        .layer = src.layer,
        .frame = .{ .x = src.frame.x, .y = src.frame.y, .w = src.frame.w, .h = src.frame.h },
    };
    for (0..@min(@as(usize, src.count), fw_keyboard.max_keys)) |i| {
        dst.keys[i] = .{
            .rect = .{ .x = src.keys[i].rect.x, .y = src.keys[i].rect.y, .w = src.keys[i].rect.w, .h = src.keys[i].rect.h },
            .ch_lower = src.keys[i].ch_lower,
            .ch_upper = src.keys[i].ch_upper,
            .kind = src.keys[i].kind,
            .aux = src.keys[i].aux,
        };
    }
    return dst;
}

fn kbdToWire(dst: *Ra8KbdLayout, src: *const fw_keyboard.Layout) void {
    dst.count = src.count;
    dst.shift = src.shift;
    dst.layer = src.layer;
    dst.frame = .{ .x = src.frame.x, .y = src.frame.y, .w = src.frame.w, .h = src.frame.h };
    for (0..@min(@as(usize, src.count), k_ra8_kbd_max_keys)) |i| {
        dst.keys[i] = .{
            .rect = .{ .x = src.keys[i].rect.x, .y = src.keys[i].rect.y, .w = src.keys[i].rect.w, .h = src.keys[i].rect.h },
            .ch_lower = src.keys[i].ch_lower,
            .ch_upper = src.keys[i].ch_upper,
            .kind = src.keys[i].kind,
            .aux = src.keys[i].aux,
        };
    }
}

pub fn ra8_kbd_layout_init(kb: ?*Ra8KbdLayout, frame: ?*const FwUiRect) Ra8Err {
    const dst = kb orelse return k_ra8_err_null_ptr;
    const f = frame orelse return k_ra8_err_null_ptr;
    var native: fw_keyboard.Layout = .{};
    const r: fw_keyboard.Rect = .{ .x = f.x, .y = f.y, .w = f.w, .h = f.h };
    fw_keyboard.layoutInit(&native, &r) catch return k_ra8_err_invalid_arg;
    kbdToWire(dst, &native);
    return k_ra8_ok;
}

pub fn ra8_kbd_hit(kb: ?*const Ra8KbdLayout, px: i32, py: i32) u8 {
    const src = kb orelse return k_ra8_kbd_no_hit;
    const native = kbdFromWire(src);
    return fw_keyboard.hit(&native, px, py) orelse k_ra8_kbd_no_hit;
}

pub fn ra8_kbd_key_glyph(kb: ?*const Ra8KbdLayout, key_idx: u8) u8 {
    const src = kb orelse return 0;
    const native = kbdFromWire(src);
    return fw_keyboard.keyGlyph(&native, key_idx);
}

pub fn ra8_kbd_text_init(t: ?*Ra8KbdText) Ra8Err {
    const dst = t orelse return k_ra8_err_null_ptr;
    dst.len = 0;
    dst.buf[0] = 0;
    dst.committed = false;
    return k_ra8_ok;
}

pub fn ra8_kbd_apply(t: ?*Ra8KbdText, kb: ?*Ra8KbdLayout, key_idx: u8) Ra8Err {
    const txt = t orelse return k_ra8_err_null_ptr;
    const layout = kb orelse return k_ra8_err_null_ptr;
    var native_kb = kbdFromWire(layout);
    var native_t: fw_keyboard.Text = .{ .buf = txt.buf, .len = txt.len, .committed = txt.committed };
    fw_keyboard.apply(&native_t, &native_kb, key_idx);
    txt.buf = native_t.buf;
    txt.len = native_t.len;
    txt.committed = native_t.committed;
    kbdToWire(layout, &native_kb);
    return k_ra8_ok;
}

// ---- PSA Crypto (`fw_crypto.h`) ----------------------------------------
pub const FwPsaLimits = u8;
pub const k_ra8_psa_max_keys: FwPsaLimits = 16;
pub const k_ra8_psa_max_key_bytes: FwPsaLimits = 96;
pub const k_ra8_psa_sha256_len: FwPsaLimits = 32;
pub const k_ra8_psa_gcm_nonce_len: FwPsaLimits = 12;
pub const k_ra8_psa_gcm_tag_len: FwPsaLimits = 16;
pub const k_ra8_psa_max_sig_bytes: FwPsaLimits = 96;

pub const FwPsaKeyType = u8;
pub const k_ra8_psa_key_type_raw: FwPsaKeyType = 0;
pub const k_ra8_psa_key_type_aes: FwPsaKeyType = 1;
pub const k_ra8_psa_key_type_hmac: FwPsaKeyType = 2;
pub const k_ra8_psa_key_type_ecc_p256_priv: FwPsaKeyType = 3;
pub const k_ra8_psa_key_type_ecc_p256_pub: FwPsaKeyType = 4;

pub const FwPsaAlg = u8;
pub const k_ra8_psa_alg_none: FwPsaAlg = 0;
pub const k_ra8_psa_alg_sha_256: FwPsaAlg = 1;
pub const k_ra8_psa_alg_aes_gcm: FwPsaAlg = 2;
pub const k_ra8_psa_alg_ecdsa_sha_256: FwPsaAlg = 3;

pub const FwPsaKeyUsage = u32;
pub const k_ra8_psa_usage_none: FwPsaKeyUsage = 0x00;
pub const k_ra8_psa_usage_sign: FwPsaKeyUsage = 0x01;
pub const k_ra8_psa_usage_verify: FwPsaKeyUsage = 0x02;
pub const k_ra8_psa_usage_encrypt: FwPsaKeyUsage = 0x04;
pub const k_ra8_psa_usage_decrypt: FwPsaKeyUsage = 0x08;
pub const k_ra8_psa_usage_derive: FwPsaKeyUsage = 0x10;

pub const struct_fw_psa_key_handle = opaque {};
pub const FwPsaKey = ?*struct_fw_psa_key_handle;

pub const FwPsaKeyAttr = extern struct {
    type: FwPsaKeyType = 0,
    alg: FwPsaAlg = 0,
    usage: FwPsaKeyUsage = 0,
};

pub const fw_crypto_init = fw_crypto.abi.fw_crypto_init;
pub const fw_crypto_deinit = fw_crypto.abi.fw_crypto_deinit;
pub fn fw_psa_key_import(
    out_handle: ?*FwPsaKey,
    attr: ?*const FwPsaKeyAttr,
    data: ?[*]const u8,
    data_len: usize,
) Ra8Err {
    return fw_crypto.abi.fw_psa_key_import(@ptrCast(@alignCast(out_handle)), @ptrCast(@alignCast(attr)), data, data_len);
}
pub fn fw_psa_key_destroy(handle: FwPsaKey) Ra8Err {
    return fw_crypto.abi.fw_psa_key_destroy(handle);
}
pub const fw_psa_hash_compute = fw_crypto.abi.fw_psa_hash_compute;
pub fn fw_psa_sign_hash(
    handle: FwPsaKey,
    alg: FwPsaAlg,
    hash: ?[*]const u8,
    hash_len: usize,
    sig: ?[*]u8,
    sig_cap: usize,
    sig_len: ?*usize,
) Ra8Err {
    return fw_crypto.abi.fw_psa_sign_hash(handle, alg, hash, hash_len, sig, sig_cap, sig_len);
}
pub fn fw_psa_verify_hash(
    handle: FwPsaKey,
    alg: FwPsaAlg,
    hash: ?[*]const u8,
    hash_len: usize,
    sig: ?[*]const u8,
    sig_len: usize,
) Ra8Err {
    return fw_crypto.abi.fw_psa_verify_hash(handle, alg, hash, hash_len, sig, sig_len);
}
pub fn fw_psa_aead_encrypt(
    handle: FwPsaKey,
    alg: FwPsaAlg,
    nonce: ?[*]const u8,
    nonce_len: usize,
    aad: ?[*]const u8,
    aad_len: usize,
    plain: ?[*]const u8,
    plain_len: usize,
    out: ?[*]u8,
    out_cap: usize,
    out_len: ?*usize,
) Ra8Err {
    return fw_crypto.abi.fw_psa_aead_encrypt(handle, alg, nonce, nonce_len, aad, aad_len, plain, plain_len, out, out_cap, out_len);
}
pub fn fw_psa_aead_decrypt(
    handle: FwPsaKey,
    alg: FwPsaAlg,
    nonce: ?[*]const u8,
    nonce_len: usize,
    aad: ?[*]const u8,
    aad_len: usize,
    cipher: ?[*]const u8,
    cipher_len: usize,
    out: ?[*]u8,
    out_cap: usize,
    out_len: ?*usize,
) Ra8Err {
    return fw_crypto.abi.fw_psa_aead_decrypt(handle, alg, nonce, nonce_len, aad, aad_len, cipher, cipher_len, out, out_cap, out_len);
}
pub const fw_crypto_random = fw_crypto.abi.fw_crypto_random;

// ---- Root of Trust (`ra8_rot.h`) -------------------------------------------
pub const Ra8RotSize = u8;
pub const k_ra8_rot_digest_bytes: Ra8RotSize = 32;
pub const k_ra8_rot_sig_bytes: Ra8RotSize = 64;
pub const k_ra8_rot_pubkey_bytes: Ra8RotSize = 65;

pub const Ra8RotConst = u32;
pub const k_ra8_rot_trailer_magic: Ra8RotConst = 0x524F5431;
pub const k_ra8_rot_version: Ra8RotConst = 0x00000001;
pub const k_ra8_rot_body_max: Ra8RotConst = 0x00100000;

pub const Ra8RotTrailer = extern struct {
    magic: u32 = 0,
    version: u32 = 0,
    img_version: u32 = 0,
    body_len: u32 = 0,
    sig_len: u32 = 0,
    digest: [k_ra8_rot_digest_bytes]u8 = @splat(0),
    sig: [k_ra8_rot_sig_bytes]u8 = @splat(0),
};

pub fn ra8_rot_verify_image(
    body: ?[*]const u8,
    body_len: u32,
    trailer: ?*const Ra8RotTrailer,
) Ra8Err {
    return ra8_rot.abi.ra8_rot_verify_image(body, body_len, @ptrCast(trailer));
}
pub fn ra8_rot_trailer_after(image_base: ?*const anyopaque, body_len: u32) ?*const Ra8RotTrailer {
    return @ptrCast(@alignCast(ra8_rot.abi.ra8_rot_trailer_after(image_base, body_len)));
}
pub fn ra8_rot_trailer_image_version(trailer: ?*const Ra8RotTrailer) u32 {
    return ra8_rot.abi.ra8_rot_trailer_image_version(@ptrCast(trailer));
}
pub const ra8_rot_root_public_key = ra8_rot.abi.ra8_rot_root_public_key;

// ---- DFU encrypted key & decrypt (`ra8_dfu_enc_key.h`, `ra8_dfu_decrypt.h`)
pub const Ra8DfuEncKeySize = u8;
pub const k_ra8_dfu_enc_privkey_bytes: Ra8DfuEncKeySize = 32;
pub const k_ra8_dfu_enc_pubkey_bytes: Ra8DfuEncKeySize = 65;
pub const k_ra8_dfu_enc_fingerprint_bytes: Ra8DfuEncKeySize = 12;
pub const k_ra8_dfu_enc_page_bytes: Ra8DfuEncKeySize = 32;
pub const k_ra8_dfu_enc_record_crc_span: Ra8DfuEncKeySize = 60;
pub const k_ra8_dfu_enc_record_bytes: Ra8DfuEncKeySize = 64;

pub const Ra8DfuEncKeyConst = u32;
pub const k_ra8_dfu_enc_record_magic: Ra8DfuEncKeyConst = 0x5238444B;
pub const k_ra8_dfu_enc_record_version: Ra8DfuEncKeyConst = 0x00000001;
pub const k_ra8_dfu_enc_extra_mram_offset: Ra8DfuEncKeyConst = 0x000000A0;
pub const k_ra8_dfu_enc_extra_mram_addr: Ra8DfuEncKeyConst = 0x02E076A0;

pub const Ra8DfuEncKeyBackend = u8;
pub const k_ra8_dfu_enc_backend_none: Ra8DfuEncKeyBackend = 0;
pub const k_ra8_dfu_enc_backend_rsip_slot: Ra8DfuEncKeyBackend = 1;
pub const k_ra8_dfu_enc_backend_otp: Ra8DfuEncKeyBackend = 2;
pub const k_ra8_dfu_enc_backend_dev_key: Ra8DfuEncKeyBackend = 3;

pub const Ra8DfuEncKeyFlags = u32;
pub const k_ra8_dfu_enc_flag_none: Ra8DfuEncKeyFlags = 0x00000000;
pub const k_ra8_dfu_enc_flag_ecies_p256: Ra8DfuEncKeyFlags = 0x00000001;
pub const k_ra8_dfu_enc_flag_dev_only: Ra8DfuEncKeyFlags = 0x80000000;
pub const k_ra8_dfu_enc_flag_valid_mask: Ra8DfuEncKeyFlags = 0x80000001;

pub const Ra8DfuEncKeyRecord = extern struct {
    magic: u32 = 0,
    version: u32 = 0,
    flags: u32 = 0,
    key_id: u32 = 0,
    priv_scalar: [k_ra8_dfu_enc_privkey_bytes]u8 = @splat(0),
    pub_fingerprint: [k_ra8_dfu_enc_fingerprint_bytes]u8 = @splat(0),
    crc32: u32 = 0,
};

pub const Ra8DfuEncKeySlot = extern struct {
    backend: u8 = 0,
    reserved0: u8 = 0,
    reserved1: u8 = 0,
    reserved2: u8 = 0,
    key_id: u32 = 0,
    flags: u32 = 0,
    priv_scalar: [k_ra8_dfu_enc_privkey_bytes]u8 = @splat(0),
    pub_fingerprint: [k_ra8_dfu_enc_fingerprint_bytes]u8 = @splat(0),
};

pub const Ra8DfuEncKeyReadRsipFn = ?*const fn (u32, ?*Ra8DfuEncKeySlot) callconv(.c) Ra8Err;
pub const Ra8DfuEncKeyReadOtpFn = ?*const fn (?*Ra8DfuEncKeyRecord) callconv(.c) Ra8Err;
pub const Ra8DfuEncKeyReadDevFn = ?*const fn (?*Ra8DfuEncKeyRecord) callconv(.c) Ra8Err;

pub const Ra8DfuEncKeyProvider = extern struct {
    read_rsip: Ra8DfuEncKeyReadRsipFn = null,
    read_otp: Ra8DfuEncKeyReadOtpFn = null,
    read_dev: Ra8DfuEncKeyReadDevFn = null,
    allow_dev: u8 = 0,
    reserved0: u8 = 0,
    reserved1: u8 = 0,
    reserved2: u8 = 0,
};

pub const ra8_dfu_enc_key_validate_scalar = ra8_rot.abi.ra8_dfu_enc_key_validate_scalar;
pub fn ra8_dfu_enc_key_record_validate(record: ?*const Ra8DfuEncKeyRecord) Ra8Err {
    return ra8_rot.abi.ra8_dfu_enc_key_record_validate(@ptrCast(@alignCast(record)));
}
pub fn ra8_dfu_enc_key_record_seal(
    key_id: u32,
    flags: u32,
    priv_scalar32: ?[*]const u8,
    pub_fingerprint12: ?[*]const u8,
    out_record: ?*Ra8DfuEncKeyRecord,
) Ra8Err {
    return ra8_rot.abi.ra8_dfu_enc_key_record_seal(key_id, flags, priv_scalar32, pub_fingerprint12, @ptrCast(@alignCast(out_record)));
}
pub fn ra8_dfu_enc_key_load(
    provider: ?*const Ra8DfuEncKeyProvider,
    key_id: u32,
    out_slot: ?*Ra8DfuEncKeySlot,
) Ra8Err {
    return ra8_rot.abi.ra8_dfu_enc_key_load(@ptrCast(provider), key_id, @ptrCast(out_slot));
}
pub fn ra8_dfu_enc_key_zeroize(slot: ?*Ra8DfuEncKeySlot) void {
    ra8_rot.abi.ra8_dfu_enc_key_zeroize(@ptrCast(slot));
}
pub fn ra8_dfu_enc_key_record_zeroize(record: ?*Ra8DfuEncKeyRecord) void {
    ra8_rot.abi.ra8_dfu_enc_key_record_zeroize(@ptrCast(@alignCast(record)));
}
pub fn ra8_dfu_enc_key_default_provider() *const Ra8DfuEncKeyProvider {
    return @ptrCast(@alignCast(ra8_rot.abi.ra8_dfu_enc_key_default_provider()));
}
pub fn ra8_dfu_enc_key_provision_otp(record: ?*const Ra8DfuEncKeyRecord) Ra8Err {
    return ra8_rot.abi.ra8_dfu_enc_key_provision_otp(@ptrCast(@alignCast(record)));
}
pub const ra8_dfu_enc_key_reset_host_otp = ra8_rot.abi.ra8_dfu_enc_key_reset_host_otp;

pub const Ra8DfuEncSize = u8;
pub const k_ra8_dfu_enc_reserved_bytes: Ra8DfuEncSize = 3;
pub const k_ra8_dfu_enc_nonce_counter_bytes: Ra8DfuEncSize = 4;
pub const k_ra8_dfu_enc_nonce_random_bytes: Ra8DfuEncSize = 12;
pub const k_ra8_dfu_enc_aes_key_bytes: Ra8DfuEncSize = 16;
pub const k_ra8_dfu_enc_nonce_iv_bytes: Ra8DfuEncSize = 16;
pub const k_ra8_dfu_enc_shared_secret_bytes: Ra8DfuEncSize = 32;
pub const k_ra8_dfu_enc_mac_key_bytes: Ra8DfuEncSize = 32;
pub const k_ra8_dfu_enc_mac_tag_bytes: Ra8DfuEncSize = 32;
pub const k_ra8_dfu_enc_envelope_mac_span: Ra8DfuEncSize = 116;
pub const k_ra8_dfu_enc_envelope_bytes: Ra8DfuEncSize = 148;

pub const Ra8DfuEncConst = u32;
pub const k_ra8_dfu_enc_envelope_magic: Ra8DfuEncConst = 0x5238454E;
pub const k_ra8_dfu_enc_envelope_version: Ra8DfuEncConst = 0x00000001;
pub const k_ra8_dfu_enc_envelope_flag_ecies_aes128_ctr: Ra8DfuEncConst = 0x00000001;
pub const k_ra8_dfu_enc_envelope_flag_valid_mask: Ra8DfuEncConst = 0x00000001;

pub const Ra8DfuEncImageKind = u8;
pub const k_ra8_dfu_img_kind_unknown: Ra8DfuEncImageKind = 0;
pub const k_ra8_dfu_img_kind_plaintext: Ra8DfuEncImageKind = 1;
pub const k_ra8_dfu_img_kind_encrypted: Ra8DfuEncImageKind = 2;

pub const Ra8DfuEncEnvelope = extern struct {
    magic: u32 = 0,
    version: u32 = 0,
    flags: u32 = 0,
    body_len: u32 = 0,
    ephem_pubkey: [k_ra8_dfu_enc_pubkey_bytes]u8 = @splat(0),
    reserved: [k_ra8_dfu_enc_reserved_bytes]u8 = @splat(0),
    nonce_iv: [k_ra8_dfu_enc_nonce_iv_bytes]u8 = @splat(0),
    wrapped_key: [k_ra8_dfu_enc_aes_key_bytes]u8 = @splat(0),
    mac_tag: [k_ra8_dfu_enc_mac_tag_bytes]u8 = @splat(0),
};

pub const Ra8DfuDecryptEcdhFn = ?*const fn (?[*]const u8, ?[*]const u8, ?[*]u8) callconv(.c) Ra8Err;
pub const Ra8DfuDecryptAesCtrFn = ?*const fn (?[*]const u8, ?[*]const u8, ?[*]const u8, ?[*]u8, u32) callconv(.c) Ra8Err;
pub const Ra8DfuDecryptSha256Fn = ?*const fn (?[*]const u8, u32, ?[*]u8) callconv(.c) Ra8Err;

pub const Ra8DfuDecryptCrypto = extern struct {
    ecdh_p256: Ra8DfuDecryptEcdhFn = null,
    aes128_ctr: Ra8DfuDecryptAesCtrFn = null,
    sha256: Ra8DfuDecryptSha256Fn = null,
};

pub fn ra8_dfu_enc_envelope_validate(env: ?*const Ra8DfuEncEnvelope, expected_body_len: u32) Ra8Err {
    return ra8_rot.abi.ra8_dfu_enc_envelope_validate(@ptrCast(@alignCast(env)), expected_body_len);
}
pub const ra8_dfu_enc_classify_image = ra8_rot.abi.ra8_dfu_enc_classify_image;
pub fn ra8_dfu_enc_envelope_after(slot_base: ?*const anyopaque, body_len: u32) ?*const Ra8DfuEncEnvelope {
    return @ptrCast(@alignCast(ra8_rot.abi.ra8_dfu_enc_envelope_after(slot_base, body_len)));
}
pub fn ra8_dfu_enc_rot_trailer_after(slot_base: ?*const anyopaque, body_len: u32) ?*const Ra8RotTrailer {
    return @ptrCast(@alignCast(ra8_rot.abi.ra8_dfu_enc_rot_trailer_after(slot_base, body_len)));
}
pub fn ra8_dfu_decrypt_set_crypto(crypto: ?*const Ra8DfuDecryptCrypto) Ra8Err {
    return ra8_rot.abi.ra8_dfu_decrypt_set_crypto(@ptrCast(@alignCast(crypto)));
}
pub fn ra8_dfu_decrypt_set_key_provider(provider: ?*const Ra8DfuEncKeyProvider) Ra8Err {
    return ra8_rot.abi.ra8_dfu_decrypt_set_key_provider(@ptrCast(@alignCast(provider)));
}
pub fn ra8_dfu_decrypt_body_with_key(
    ciphertext: ?[*]const u8,
    body_len: u32,
    envelope: ?*const Ra8DfuEncEnvelope,
    device_priv_scalar32: ?[*]const u8,
    out_plaintext: ?[*]u8,
) Ra8Err {
    return ra8_rot.abi.ra8_dfu_decrypt_body_with_key(ciphertext, body_len, @ptrCast(@alignCast(envelope)), device_priv_scalar32, out_plaintext);
}
pub fn ra8_dfu_decrypt_copy_and_verify(
    slot_base: ?*const anyopaque,
    body_len: u32,
    run_dst: ?[*]u8,
    run_dst_cap: u32,
    key_provider: ?*const Ra8DfuEncKeyProvider,
    out_img_version: ?*u32,
) Ra8Err {
    return ra8_rot.abi.ra8_dfu_decrypt_copy_and_verify(slot_base, body_len, run_dst, run_dst_cap, @ptrCast(key_provider), out_img_version);
}
pub const ra8_dfu_decrypt_zeroize = ra8_rot.abi.ra8_dfu_decrypt_zeroize;

// ---- RSIP registers & constants (`soc.rsip` / `ra8_rsip_regs.h`) -----------
pub const ra8_rsip_reg32 = soc.rsip.fields.ra8_rsip_reg32;
pub const k_ra8_rsip_base_addr = soc.rsip.offsets.k_ra8_rsip_base_addr;

pub const k_ra8_rsip_off_ctrl = soc.rsip.offsets.k_ra8_rsip_off_ctrl;
pub const k_ra8_rsip_off_status = soc.rsip.offsets.k_ra8_rsip_off_status;
pub const k_ra8_rsip_off_isr = soc.rsip.offsets.k_ra8_rsip_off_isr;
pub const k_ra8_rsip_off_dotf0_ctrl = soc.rsip.offsets.k_ra8_rsip_off_dotf0_ctrl;
pub const k_ra8_rsip_off_dotf1_ctrl = soc.rsip.offsets.k_ra8_rsip_off_dotf1_ctrl;
pub const k_ra8_rsip_off_kdf_out = soc.rsip.offsets.k_ra8_rsip_off_kdf_out;
pub const k_ra8_rsip_off_mbox_op = soc.rsip.offsets.k_ra8_rsip_off_mbox_op;
pub const k_ra8_rsip_off_mbox_ret = soc.rsip.offsets.k_ra8_rsip_off_mbox_ret;
pub const k_ra8_rsip_off_data_out0 = soc.rsip.offsets.k_ra8_rsip_off_data_out0;
pub const k_ra8_rsip_off_data_out1 = soc.rsip.offsets.k_ra8_rsip_off_data_out1;
pub const k_ra8_rsip_off_data_out2 = soc.rsip.offsets.k_ra8_rsip_off_data_out2;
pub const k_ra8_rsip_off_data_out3 = soc.rsip.offsets.k_ra8_rsip_off_data_out3;
pub const k_ra8_rsip_off_sym_iv3 = soc.rsip.offsets.k_ra8_rsip_off_sym_iv3;
pub const k_ra8_rsip_off_hash_status = soc.rsip.offsets.k_ra8_rsip_off_hash_status;
pub const k_ra8_rsip_off_asym_ctrl = soc.rsip.offsets.k_ra8_rsip_off_asym_ctrl;
pub const k_ra8_rsip_off_asym_curve = soc.rsip.offsets.k_ra8_rsip_off_asym_curve;
pub const k_ra8_rsip_off_asym_arg = soc.rsip.offsets.k_ra8_rsip_off_asym_arg;
pub const k_ra8_rsip_off_asym_rsa_size = soc.rsip.offsets.k_ra8_rsip_off_asym_rsa_size;
pub const k_ra8_rsip_off_kv_ctrl = soc.rsip.offsets.k_ra8_rsip_off_kv_ctrl;
pub const k_ra8_rsip_off_kv_slot = soc.rsip.offsets.k_ra8_rsip_off_kv_slot;
pub const k_ra8_rsip_off_kv_data = soc.rsip.offsets.k_ra8_rsip_off_kv_data;
pub const k_ra8_rsip_off_kw_handle = soc.rsip.offsets.k_ra8_rsip_off_kw_handle;

pub const k_ra8_rsip_mask_ctrl_enable = soc.rsip.fields.k_ra8_rsip_mask_ctrl_enable;
pub const k_ra8_rsip_mask_ctrl_dpa_arm = soc.rsip.fields.k_ra8_rsip_mask_ctrl_dpa_arm;
pub const k_ra8_rsip_mask_status_bistok = soc.rsip.fields.k_ra8_rsip_mask_status_bistok;
pub const k_ra8_rsip_mask_isr_done = soc.rsip.fields.k_ra8_rsip_mask_isr_done;
pub const k_ra8_rsip_mask_isr_rnd = soc.rsip.fields.k_ra8_rsip_mask_isr_rnd;

pub const Ra8RsipAesMode = soc.rsip.fields.ra8_rsip_aes_mode_t;
pub const k_ra8_rsip_aes_mode_ecb = soc.rsip.fields.k_ra8_rsip_aes_mode_ecb;
pub const k_ra8_rsip_aes_mode_cbc = soc.rsip.fields.k_ra8_rsip_aes_mode_cbc;
pub const k_ra8_rsip_aes_mode_ctr = soc.rsip.fields.k_ra8_rsip_aes_mode_ctr;
pub const k_ra8_rsip_aes_mode_gcm = soc.rsip.fields.k_ra8_rsip_aes_mode_gcm;
pub const k_ra8_rsip_aes_mode_ccm = soc.rsip.fields.k_ra8_rsip_aes_mode_ccm;
pub const k_ra8_rsip_aes_mode_cmac = soc.rsip.fields.k_ra8_rsip_aes_mode_cmac;
pub const k_ra8_rsip_aes_mode_gmac = soc.rsip.fields.k_ra8_rsip_aes_mode_gmac;

pub const Ra8RsipAesDir = soc.rsip.fields.ra8_rsip_aes_dir_t;
pub const k_ra8_rsip_dir_encrypt = soc.rsip.fields.k_ra8_rsip_dir_encrypt;
pub const k_ra8_rsip_dir_decrypt = soc.rsip.fields.k_ra8_rsip_dir_decrypt;

pub const k_ra8_rsip_sym_alg_aes128 = soc.rsip.fields.k_ra8_rsip_sym_alg_aes128;

pub const Ra8RsipHashAlg = soc.rsip.fields.ra8_rsip_hash_alg_t;
pub const k_ra8_rsip_hash_sha224 = soc.rsip.fields.k_ra8_rsip_hash_sha224;
pub const k_ra8_rsip_hash_sha256 = soc.rsip.fields.k_ra8_rsip_hash_sha256;
pub const k_ra8_rsip_hash_sha384 = soc.rsip.fields.k_ra8_rsip_hash_sha384;
pub const k_ra8_rsip_hash_sha512 = soc.rsip.fields.k_ra8_rsip_hash_sha512;
pub const k_ra8_rsip_hash_sha512_224 = soc.rsip.fields.k_ra8_rsip_hash_sha512_224;
pub const k_ra8_rsip_hash_sha512_256 = soc.rsip.fields.k_ra8_rsip_hash_sha512_256;
pub const k_ra8_rsip_hash_sha3_224 = soc.rsip.fields.k_ra8_rsip_hash_sha3_224;
pub const k_ra8_rsip_hash_sha3_256 = soc.rsip.fields.k_ra8_rsip_hash_sha3_256;
pub const k_ra8_rsip_hash_sha3_384 = soc.rsip.fields.k_ra8_rsip_hash_sha3_384;
pub const k_ra8_rsip_hash_sha3_512 = soc.rsip.fields.k_ra8_rsip_hash_sha3_512;
pub const k_ra8_rsip_hash_shake128 = soc.rsip.fields.k_ra8_rsip_hash_shake128;
pub const k_ra8_rsip_hash_shake256 = soc.rsip.fields.k_ra8_rsip_hash_shake256;

pub const Ra8RsipRsaSize = soc.rsip.fields.ra8_rsip_rsa_size_t;
pub const k_ra8_rsip_rsa_1024 = soc.rsip.fields.k_ra8_rsip_rsa_1024;
pub const k_ra8_rsip_rsa_2048 = soc.rsip.fields.k_ra8_rsip_rsa_2048;
pub const k_ra8_rsip_rsa_3072 = soc.rsip.fields.k_ra8_rsip_rsa_3072;
pub const k_ra8_rsip_rsa_4096 = soc.rsip.fields.k_ra8_rsip_rsa_4096;

pub const Ra8RsipRsaPad = soc.rsip.fields.ra8_rsip_rsa_pad_t;
pub const k_ra8_rsip_rsa_pad_oaep = soc.rsip.fields.k_ra8_rsip_rsa_pad_oaep;

pub const Ra8RsipCurve = soc.rsip.fields.ra8_rsip_curve_t;
pub const k_ra8_rsip_curve_secp192r1 = soc.rsip.fields.k_ra8_rsip_curve_secp192r1;
pub const k_ra8_rsip_curve_secp224r1 = soc.rsip.fields.k_ra8_rsip_curve_secp224r1;
pub const k_ra8_rsip_curve_secp256r1 = soc.rsip.fields.k_ra8_rsip_curve_secp256r1;
pub const k_ra8_rsip_curve_secp384r1 = soc.rsip.fields.k_ra8_rsip_curve_secp384r1;
pub const k_ra8_rsip_curve_secp521r1 = soc.rsip.fields.k_ra8_rsip_curve_secp521r1;
pub const k_ra8_rsip_curve_secp256k1 = soc.rsip.fields.k_ra8_rsip_curve_secp256k1;
pub const k_ra8_rsip_curve_brain384r1 = soc.rsip.fields.k_ra8_rsip_curve_brain384r1;
pub const k_ra8_rsip_curve_brain512r1 = soc.rsip.fields.k_ra8_rsip_curve_brain512r1;
pub const k_ra8_rsip_curve_ed25519 = soc.rsip.fields.k_ra8_rsip_curve_ed25519;

pub const k_ra8_rsip_asym_op_rsa_encrypt = soc.rsip.fields.k_ra8_rsip_asym_op_rsa_encrypt;
pub const k_ra8_rsip_asym_op_rsa_decrypt = soc.rsip.fields.k_ra8_rsip_asym_op_rsa_decrypt;
pub const k_ra8_rsip_asym_op_ecdsa_sign = soc.rsip.fields.k_ra8_rsip_asym_op_ecdsa_sign;
pub const k_ra8_rsip_asym_op_ecdsa_verify = soc.rsip.fields.k_ra8_rsip_asym_op_ecdsa_verify;
pub const k_ra8_rsip_asym_op_eddsa_sign = soc.rsip.fields.k_ra8_rsip_asym_op_eddsa_sign;
pub const k_ra8_rsip_asym_op_eddsa_verify = soc.rsip.fields.k_ra8_rsip_asym_op_eddsa_verify;

pub const Ra8RsipOemCmd = soc.rsip.fields.ra8_rsip_oem_cmd_t;
pub const k_ra8_rsip_oem_cmd_invalid = soc.rsip.fields.k_ra8_rsip_oem_cmd_invalid;
pub const k_ra8_rsip_oem_cmd_aes128 = soc.rsip.fields.k_ra8_rsip_oem_cmd_aes128;
pub const k_ra8_rsip_oem_cmd_aes192 = soc.rsip.fields.k_ra8_rsip_oem_cmd_aes192;
pub const k_ra8_rsip_oem_cmd_aes256 = soc.rsip.fields.k_ra8_rsip_oem_cmd_aes256;
pub const k_ra8_rsip_oem_cmd_aes128_xts = soc.rsip.fields.k_ra8_rsip_oem_cmd_aes128_xts;
pub const k_ra8_rsip_oem_cmd_chacha20 = soc.rsip.fields.k_ra8_rsip_oem_cmd_chacha20;
pub const k_ra8_rsip_oem_cmd_hmac_sha224 = soc.rsip.fields.k_ra8_rsip_oem_cmd_hmac_sha224;
pub const k_ra8_rsip_oem_cmd_hmac_sha256 = soc.rsip.fields.k_ra8_rsip_oem_cmd_hmac_sha256;
pub const k_ra8_rsip_oem_cmd_hmac_sha384 = soc.rsip.fields.k_ra8_rsip_oem_cmd_hmac_sha384;
pub const k_ra8_rsip_oem_cmd_hmac_sha512 = soc.rsip.fields.k_ra8_rsip_oem_cmd_hmac_sha512;
pub const k_ra8_rsip_oem_cmd_hmac_sha512_224 = soc.rsip.fields.k_ra8_rsip_oem_cmd_hmac_sha512_224;
pub const k_ra8_rsip_oem_cmd_hmac_sha512_256 = soc.rsip.fields.k_ra8_rsip_oem_cmd_hmac_sha512_256;
pub const k_ra8_rsip_oem_cmd_rsa2048_priv = soc.rsip.fields.k_ra8_rsip_oem_cmd_rsa2048_priv;
pub const k_ra8_rsip_oem_cmd_ecc_secp256r1_priv = soc.rsip.fields.k_ra8_rsip_oem_cmd_ecc_secp256r1_priv;
pub const k_ra8_rsip_oem_cmd_ecc_ed25519_priv = soc.rsip.fields.k_ra8_rsip_oem_cmd_ecc_ed25519_priv;

pub const k_ra8_rsip_handle_words_aes128 = soc.rsip.fields.k_ra8_rsip_handle_words_aes128;
pub const k_ra8_rsip_handle_words_aes192 = soc.rsip.fields.k_ra8_rsip_handle_words_aes192;
pub const k_ra8_rsip_handle_words_aes256 = soc.rsip.fields.k_ra8_rsip_handle_words_aes256;
pub const k_ra8_rsip_handle_words_chacha20 = soc.rsip.fields.k_ra8_rsip_handle_words_chacha20;
pub const k_ra8_rsip_handle_words_hmac_sha224 = soc.rsip.fields.k_ra8_rsip_handle_words_hmac_sha224;
pub const k_ra8_rsip_handle_words_hmac_sha256 = soc.rsip.fields.k_ra8_rsip_handle_words_hmac_sha256;
pub const k_ra8_rsip_handle_words_hmac_sha384 = soc.rsip.fields.k_ra8_rsip_handle_words_hmac_sha384;
pub const k_ra8_rsip_handle_words_hmac_sha512 = soc.rsip.fields.k_ra8_rsip_handle_words_hmac_sha512;
pub const k_ra8_rsip_handle_words_ecc256_priv = soc.rsip.fields.k_ra8_rsip_handle_words_ecc256_priv;
pub const k_ra8_rsip_handle_words_rsa2048_priv = soc.rsip.fields.k_ra8_rsip_handle_words_rsa2048_priv;
pub const k_ra8_rsip_handle_words_rsa4096_priv = soc.rsip.fields.k_ra8_rsip_handle_words_rsa4096_priv;

pub const Ra8RsipKdfOp = soc.rsip.fields.ra8_rsip_kdf_op_t;
pub const k_ra8_rsip_kdf_op_hkdf_sha256 = soc.rsip.fields.k_ra8_rsip_kdf_op_hkdf_sha256;
pub const k_ra8_rsip_kdf_op_hkdf_sha384 = soc.rsip.fields.k_ra8_rsip_kdf_op_hkdf_sha384;
pub const k_ra8_rsip_kdf_op_hkdf_sha512 = soc.rsip.fields.k_ra8_rsip_kdf_op_hkdf_sha512;
pub const k_ra8_rsip_kdf_op_huk_label = soc.rsip.fields.k_ra8_rsip_kdf_op_huk_label;
pub const k_ra8_rsip_kdf_op_uid_label = soc.rsip.fields.k_ra8_rsip_kdf_op_uid_label;

pub const k_ra8_rsip_kv_op_read = soc.rsip.fields.k_ra8_rsip_kv_op_read;
pub const k_ra8_rsip_kv_op_write = soc.rsip.fields.k_ra8_rsip_kv_op_write;
pub const k_ra8_rsip_kv_op_erase = soc.rsip.fields.k_ra8_rsip_kv_op_erase;

pub const Ra8RsipLifeState = soc.rsip.fields.ra8_rsip_life_state_t;
pub const k_ra8_rsip_life_cm = soc.rsip.fields.k_ra8_rsip_life_cm;
pub const k_ra8_rsip_life_dpl = soc.rsip.fields.k_ra8_rsip_life_dpl;

pub const Ra8RsipDebugLevel = soc.rsip.fields.ra8_rsip_debug_level_t;
pub const k_ra8_rsip_debug_al0 = soc.rsip.fields.k_ra8_rsip_debug_al0;
pub const k_ra8_rsip_debug_al1 = soc.rsip.fields.k_ra8_rsip_debug_al1;

pub const k_ra8_rsip_tamper_src_ext0 = soc.rsip.fields.k_ra8_rsip_tamper_src_ext0;
pub const k_ra8_rsip_tamper_src_volt = soc.rsip.fields.k_ra8_rsip_tamper_src_volt;
pub const k_ra8_rsip_dotf_on = soc.rsip.fields.k_ra8_rsip_dotf_on;
pub const k_ra8_rsip_sha256_digest_bytes = soc.rsip.fields.k_ra8_rsip_sha256_digest_bytes;

// ---- RSIP HAL (`ra8_rsip_core.h`, `ra8_rsip_keys.h`, `ra8_rsip_mgmt.h`) ----
pub const Ra8RsipConfig = extern struct {
    run_bist: bool = false,
};

pub const Ra8RsipEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const Ra8RsipBackend = u8;
pub const k_ra8_rsip_backend_unsupported: Ra8RsipBackend = 0;
pub const k_ra8_rsip_backend_software: Ra8RsipBackend = 1;
pub const k_ra8_rsip_backend_hardware: Ra8RsipBackend = 2;

pub const Ra8RsipOp = u8;
pub const k_ra8_rsip_op_trng: Ra8RsipOp = 0;
pub const k_ra8_rsip_op_sha256: Ra8RsipOp = 1;
pub const k_ra8_rsip_op_aes: Ra8RsipOp = 2;
pub const k_ra8_rsip_op_ecdsa: Ra8RsipOp = 3;

pub const k_ra8_rsip_sha256_state_words: u16 = 8;
pub const k_ra8_rsip_sha256_block: u16 = 64;
pub const k_ra8_rsip_hmac_inner_pad: u16 = 0x36;
pub const k_ra8_rsip_hmac_outer_pad: u16 = 0x5C;

pub const Ra8RsipSha256Ctx = extern struct {
    state: [k_ra8_rsip_sha256_state_words]u32 = @splat(0),
    block: [k_ra8_rsip_sha256_block]u8 = @splat(0),
    total_bytes: u64 = 0,
    used: u32 = 0,
    initialized: u8 = 0,
};

pub const Ra8RsipHmacSha256Ctx = extern struct {
    inner: Ra8RsipSha256Ctx = .{},
    key_block: [k_ra8_rsip_sha256_block]u8 = @splat(0),
    initialized: u8 = 0,
};

pub const Ra8RsipKeyHandle = extern struct {
    alg: u32 = 0,
    body_words: u32 = 0,
    body: [k_ra8_rsip_handle_words_rsa4096_priv]u32 = @splat(0),
};

pub extern fn ra8_rsip_get_backend(op: Ra8RsipOp) callconv(.c) Ra8RsipBackend;
pub extern fn ra8_rsip_backend_name(backend: Ra8RsipBackend) callconv(.c) [*:0]const u8;
pub extern fn ra8_rsip_init(cfg: ?*const Ra8RsipConfig) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_rsip_get_status(out: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_clear_status(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_attach_handler(fn_cb: Ra8RsipEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_dispatch() callconv(.c) void;
pub extern fn ra8_rsip_trng_read(buf: ?[*]u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_sha256(msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_sha256_init(ctx: ?*Ra8RsipSha256Ctx) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_sha256_update(ctx: ?*Ra8RsipSha256Ctx, data: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_sha256_final(ctx: ?*Ra8RsipSha256Ctx, digest_out: ?[*]u8) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_hmac_sha256_init(ctx: ?*Ra8RsipHmacSha256Ctx, key: ?[*]const u8, key_len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_hmac_sha256_update(ctx: ?*Ra8RsipHmacSha256Ctx, data: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_hmac_sha256_final(ctx: ?*Ra8RsipHmacSha256Ctx, mac_out: ?[*]u8) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_rsip_exit_stop() callconv(.c) Ra8Err;

pub extern fn ra8_rsip_aes128_install_plain(key: ?[*]const u8, out: ?*Ra8RsipKeyHandle) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_aes192_install_plain(key: ?[*]const u8, out: ?*Ra8RsipKeyHandle) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_aes256_install_plain(key: ?[*]const u8, out: ?*Ra8RsipKeyHandle) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_chacha20_install_plain(key: ?[*]const u8, out: ?*Ra8RsipKeyHandle) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_hmac_install_plain(
    alg: Ra8RsipOemCmd,
    key: ?[*]const u8,
    key_len: u32,
    out: ?*Ra8RsipKeyHandle,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_oem_install(
    cmd: Ra8RsipOemCmd,
    iv: ?[*]const u8,
    oem_blob: ?[*]const u8,
    blob_len: u32,
    out: ?*Ra8RsipKeyHandle,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_aes_cipher(
    key: ?*const Ra8RsipKeyHandle,
    mode: Ra8RsipAesMode,
    dir: Ra8RsipAesDir,
    iv: ?[*]const u8,
    in: ?[*]const u8,
    out: ?[*]u8,
    len: u32,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_aes_gcm(
    key: ?*const Ra8RsipKeyHandle,
    dir: Ra8RsipAesDir,
    iv: ?[*]const u8,
    aad: ?[*]const u8,
    aad_len: u32,
    in: ?[*]const u8,
    out: ?[*]u8,
    in_len: u32,
    tag: ?[*]u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_aes_ccm(
    key: ?*const Ra8RsipKeyHandle,
    dir: Ra8RsipAesDir,
    iv: ?[*]const u8,
    aad: ?[*]const u8,
    aad_len: u32,
    in: ?[*]const u8,
    out: ?[*]u8,
    in_len: u32,
    tag: ?[*]u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_chacha20(
    key: ?*const Ra8RsipKeyHandle,
    dir: Ra8RsipAesDir,
    nonce: ?[*]const u8,
    counter: u32,
    in: ?[*]const u8,
    out: ?[*]u8,
    len: u32,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_chacha20_poly1305(
    key: ?*const Ra8RsipKeyHandle,
    dir: Ra8RsipAesDir,
    nonce: ?[*]const u8,
    aad: ?[*]const u8,
    aad_len: u32,
    in: ?[*]const u8,
    out: ?[*]u8,
    in_len: u32,
    tag: ?[*]u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_poly1305(one_time_key: ?[*]const u8, msg: ?[*]const u8, msg_len: u32, tag: ?[*]u8) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_hash(
    alg: Ra8RsipHashAlg,
    msg: ?[*]const u8,
    msg_len: u32,
    digest: ?[*]u8,
    digest_len: u32,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_hmac(
    key: ?*const Ra8RsipKeyHandle,
    msg: ?[*]const u8,
    msg_len: u32,
    mac: ?[*]u8,
    mac_len: u32,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_rsa_sign(
    key: ?*const Ra8RsipKeyHandle,
    size: Ra8RsipRsaSize,
    digest: ?[*]const u8,
    digest_len: u32,
    signature: ?[*]u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_rsa_verify(
    key: ?*const Ra8RsipKeyHandle,
    size: Ra8RsipRsaSize,
    digest: ?[*]const u8,
    digest_len: u32,
    signature: ?[*]const u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_rsa_encrypt(
    key: ?*const Ra8RsipKeyHandle,
    size: Ra8RsipRsaSize,
    pad: Ra8RsipRsaPad,
    plaintext: ?[*]const u8,
    plaintext_len: u32,
    ciphertext: ?[*]u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_rsa_decrypt(
    key: ?*const Ra8RsipKeyHandle,
    size: Ra8RsipRsaSize,
    pad: Ra8RsipRsaPad,
    ciphertext: ?[*]const u8,
    plaintext: ?[*]u8,
    plaintext_cap: u32,
    recovered_len: ?*u32,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_ecdsa_sign(
    key: ?*const Ra8RsipKeyHandle,
    curve: Ra8RsipCurve,
    digest: ?[*]const u8,
    digest_len: u32,
    signature: ?[*]u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_ecdsa_verify(
    key: ?*const Ra8RsipKeyHandle,
    curve: Ra8RsipCurve,
    digest: ?[*]const u8,
    digest_len: u32,
    signature: ?[*]const u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_eddsa_sign(
    key: ?*const Ra8RsipKeyHandle,
    msg: ?[*]const u8,
    msg_len: u32,
    signature: ?[*]u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_eddsa_verify(
    key: ?*const Ra8RsipKeyHandle,
    msg: ?[*]const u8,
    msg_len: u32,
    signature: ?[*]const u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_ecdh_compute(
    key: ?*const Ra8RsipKeyHandle,
    curve: Ra8RsipCurve,
    peer_x: ?[*]const u8,
    peer_y: ?[*]const u8,
    out: ?*Ra8RsipKeyHandle,
) callconv(.c) Ra8Err;

pub extern fn ra8_rsip_oem_bl_version_get(out: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_oem_bl_version_increment() callconv(.c) Ra8Err;
pub extern fn ra8_rsip_oem_bl_version_lock() callconv(.c) Ra8Err;
pub extern fn ra8_rsip_kv_read(slot: u8, out: ?[*]u8) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_kv_write(slot: u8, in: ?[*]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_kv_erase(slot: u8) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_kv_count(out: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_key_wrap(
    kek: ?*const Ra8RsipKeyHandle,
    iv: ?[*]const u8,
    src: ?*const Ra8RsipKeyHandle,
    blob: ?[*]u8,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_key_unwrap(
    kek: ?*const Ra8RsipKeyHandle,
    iv: ?[*]const u8,
    blob: ?[*]const u8,
    dest: ?*Ra8RsipKeyHandle,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_kdf(
    op: Ra8RsipKdfOp,
    ikm: ?*const Ra8RsipKeyHandle,
    label: ?[*]const u8,
    label_len: u32,
    salt: ?[*]const u8,
    salt_len: u32,
    out_len: u32,
    out: ?*Ra8RsipKeyHandle,
) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_life_get(out: ?*Ra8RsipLifeState) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_life_advance(state: Ra8RsipLifeState) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_debug_level_get(out: ?*Ra8RsipDebugLevel) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_debug_level_set(level: Ra8RsipDebugLevel) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_tamper_enable(sources: u32) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_tamper_status(out: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_tamper_ack(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_dpa_arm(enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_rsip_dotf_route(which: u8, slot: u8, on: bool) callconv(.c) Ra8Err;

comptime {
    if (@sizeOf(FwUiRect) != 16) @compileError("fw_ui_rect_t ABI size");
    if (@sizeOf(Ra8KbdKey) != 20) @compileError("ra8_kbd_key_t ABI size");
    if (@sizeOf(Ra8KbdLayout) != 820) @compileError("ra8_kbd_layout_t ABI size");
    if (@offsetOf(Ra8KbdLayout, "frame") != 804) @compileError("ra8_kbd_layout_t.frame ABI offset");
    if (@sizeOf(Ra8KbdText) != 66) @compileError("ra8_kbd_text_t ABI size");
    if (@sizeOf(FwPsaKeyAttr) != 8) @compileError("fw_psa_key_attr_t ABI size");
    if (@offsetOf(FwPsaKeyAttr, "usage") != 4) @compileError("fw_psa_key_attr_t.usage ABI offset");
    if (@sizeOf(Ra8RotTrailer) != 116) @compileError("ra8_rot_trailer_t ABI size");
    if (@sizeOf(Ra8DfuEncKeyRecord) != 64) @compileError("ra8_dfu_enc_key_record_t ABI size");
    if (@offsetOf(Ra8DfuEncKeyRecord, "crc32") != 60) @compileError("ra8_dfu_enc_key_record_t.crc32 ABI offset");
    if (@sizeOf(Ra8DfuEncKeySlot) != 56) @compileError("ra8_dfu_enc_key_slot_t ABI size");
    if (@offsetOf(Ra8DfuEncKeySlot, "pub_fingerprint") != 44) @compileError("ra8_dfu_enc_key_slot_t.pub_fingerprint ABI offset");
    if (@sizeOf(Ra8DfuEncEnvelope) != 148) @compileError("ra8_dfu_enc_envelope_t ABI size");
    if (@offsetOf(Ra8DfuEncEnvelope, "mac_tag") != 116) @compileError("ra8_dfu_enc_envelope_t.mac_tag ABI offset");
    if (@sizeOf(Ra8RsipKeyHandle) != 1048) @compileError("ra8_rsip_key_handle_t ABI size");
    if (@sizeOf(Ra8RsipSha256Ctx) != 112) @compileError("ra8_rsip_sha256_ctx_t ABI size");
    if (@offsetOf(Ra8RsipSha256Ctx, "total_bytes") != 96) @compileError("ra8_rsip_sha256_ctx_t.total_bytes ABI offset");
    if (@sizeOf(Ra8RsipHmacSha256Ctx) != 184) @compileError("ra8_rsip_hmac_sha256_ctx_t ABI size");
}

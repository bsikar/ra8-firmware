/* SPDX-License-Identifier: MIT */
/* Copyright (c) 2026 Brighton Sikarskie */
/**
 * @file ra8_zig_npu.h
 * @brief Freestanding C ABI for the Zig `.tflite` & Ethos-U55 Vela NPU runner.
 *
 * Drop-in C migration surface for `npu_infer` and `translate_eval*` targets
 * replacing TFLite-Micro, FlatBuffers, gemmlowp, ruy, and `ra8_ethosu_kernel`.
 * Zero dynamic allocation: the caller owns `ra8_zig_npu_ctx_t` and the static
 * tensor arena.
 */

#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
  RA8_ZIG_NPU_OK = 0,
  RA8_ZIG_NPU_ERR_INVALID_ARG = -1,
  RA8_ZIG_NPU_ERR_PARSE = -2,
  RA8_ZIG_NPU_ERR_ARENA_TOO_SMALL = -3,
  RA8_ZIG_NPU_ERR_UNREGISTERED_OP = -4,
  RA8_ZIG_NPU_ERR_UNSUPPORTED_OP = -5,
  RA8_ZIG_NPU_ERR_NOT_CONFIGURED = -6,
  RA8_ZIG_NPU_ERR_HW_FAULT = -7,
  RA8_ZIG_NPU_ERR_INVALID_STREAM = -8,
} ra8_zig_npu_status_t;

typedef struct {
  const uint8_t* cmd_stream;
  uint32_t       cmd_stream_bytes;
  uint8_t        region_count;
  uint8_t        _pad[3];
  uint64_t       region_base[8];
} ra8_zig_npu_job_t;

typedef int32_t (*ra8_zig_npu_dispatch_fn)(void* user_ctx, const ra8_zig_npu_job_t* job);

typedef struct {
  uint8_t initialized;
  uint8_t _pad[7];
  _Alignas(16) uint8_t storage[3072];
} ra8_zig_npu_ctx_t;

uint32_t ra8_zig_npu_version_major(void);
uint32_t ra8_zig_npu_version_minor(void);
int32_t  ra8_zig_npu_ethosu_available(bool has_hardware_npu);

int32_t ra8_zig_npu_init(ra8_zig_npu_ctx_t* ctx,
                         const uint8_t*     model_bytes,
                         size_t             model_len,
                         uint8_t*           arena,
                         size_t             arena_len,
                         bool               allow_npu);

int32_t ra8_zig_npu_invoke(ra8_zig_npu_ctx_t*      ctx,
                           ra8_zig_npu_dispatch_fn dispatch_cb,
                           void*                   user_ctx);

size_t         ra8_zig_npu_arena_used(const ra8_zig_npu_ctx_t* ctx);
uint8_t*       ra8_zig_npu_input_bytes(ra8_zig_npu_ctx_t* ctx, size_t input_idx, size_t* out_len);
const uint8_t* ra8_zig_npu_output_bytes(const ra8_zig_npu_ctx_t* ctx,
                                        size_t                   output_idx,
                                        size_t*                  out_len);

int32_t ra8_zig_npu_validate_vela_cop1(const uint8_t* payload,
                                       size_t         payload_len,
                                       uint32_t*      out_cmd_ops);

#ifdef __cplusplus
}
#endif

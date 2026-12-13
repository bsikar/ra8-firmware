/**
 * @file tflm_test_shim.h
 * @brief Pure C ABI shim wrapping vendored TFLite-micro C++ APIs for Zig tests.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct tflm_resolver_s    tflm_resolver_t;
typedef struct tflm_model_buf_s   tflm_model_buf_t;
typedef struct tflm_interpreter_s tflm_interpreter_t;

enum {
  k_tflm_shim_ok                    = 0,
  k_tflm_shim_err                   = 1,
  k_tflm_shim_type_int8             = 9,
  k_tflm_shim_schema_version        = 3,
  k_tflm_shim_resolver_slots        = 16,
  k_tflm_shim_vendored_builtin_cnt  = 9,
  k_tflm_shim_op_add                = 0,
  k_tflm_shim_op_average_pool_2d    = 1,
  k_tflm_shim_op_concatenation      = 2,
  k_tflm_shim_op_conv_2d            = 3,
  k_tflm_shim_op_depthwise_conv_2d  = 4,
  k_tflm_shim_op_fully_connected    = 9,
  k_tflm_shim_op_logistic           = 14,
  k_tflm_shim_op_max_pool_2d        = 17,
  k_tflm_shim_op_mul                = 18,
  k_tflm_shim_op_reshape            = 22,
  k_tflm_shim_op_softmax            = 25,
  k_tflm_shim_op_custom             = 32,
  k_tflm_shim_op_quantize           = 114,
};

typedef struct {
  bool        found;
  bool        has_invoke;
  int32_t     builtin_code;
  const char* custom_name;
  const void* invoke_ptr;
  bool        is_fake_ethosu_invoke;
} tflm_op_info_t;

typedef struct {
  bool        present;
  int32_t     type;
  int32_t     dims_size;
  int32_t     dims[4];
  size_t      bytes;
  float       scale;
  int32_t     zero_point;
  int8_t*     data_int8;
} tflm_tensor_info_t;

const void* tflm_shim_register_ethosu_ptr(void);
const char* tflm_shim_ethosu_custom_name(void);

int32_t tflm_shim_fake_ethosu_invoke_calls(void);
void    tflm_shim_reset_fake_ethosu_invoke_calls(void);

void tflm_shim_get_pooling_invoke_ptrs(const void** out_max_pool_invoke,
                                       const void** out_avg_pool_invoke);

tflm_resolver_t* tflm_shim_resolver_create(void);
void             tflm_shim_resolver_destroy(tflm_resolver_t* resolver);
uint32_t         tflm_shim_resolver_add_vendored_builtins(tflm_resolver_t* resolver);
int32_t          tflm_shim_resolver_add_conv2d(tflm_resolver_t* resolver);
int32_t          tflm_shim_resolver_add_reshape(tflm_resolver_t* resolver);
int32_t          tflm_shim_resolver_add_custom_fake_ethosu(tflm_resolver_t* resolver,
                                                           const char*      name,
                                                           bool             null_invoke);
tflm_op_info_t   tflm_shim_resolver_find_builtin(const tflm_resolver_t* resolver,
                                                 int32_t                builtin_op);
tflm_op_info_t   tflm_shim_resolver_find_custom(const tflm_resolver_t* resolver, const char* name);

tflm_model_buf_t* tflm_shim_build_conv_model(bool with_reshape);
tflm_model_buf_t* tflm_shim_build_ethosu_model(void);
void              tflm_shim_model_destroy(tflm_model_buf_t* model);
uint32_t          tflm_shim_model_version(const tflm_model_buf_t* model);

tflm_interpreter_t* tflm_shim_interpreter_create(const tflm_model_buf_t* model,
                                                 const tflm_resolver_t*  resolver,
                                                 uint8_t*                arena,
                                                 size_t                  arena_bytes);
void    tflm_shim_interpreter_destroy(tflm_interpreter_t* interp);
int32_t tflm_shim_interpreter_allocate_tensors(tflm_interpreter_t* interp);
int32_t tflm_shim_interpreter_invoke(tflm_interpreter_t* interp);
size_t  tflm_shim_interpreter_inputs_size(const tflm_interpreter_t* interp);
size_t  tflm_shim_interpreter_outputs_size(const tflm_interpreter_t* interp);
size_t  tflm_shim_interpreter_arena_used_bytes(const tflm_interpreter_t* interp);
tflm_tensor_info_t tflm_shim_interpreter_input_info(tflm_interpreter_t* interp, size_t index);
tflm_tensor_info_t tflm_shim_interpreter_output_info(tflm_interpreter_t* interp, size_t index);

#ifdef __cplusplus
}
#endif

/**
 * @file tflm_test_shim.cpp
 * @brief C++ implementation of the C ABI shim for TFLM Zig unit tests.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#include "tflm_test_shim.h"

#include "tensorflow/lite/c/common.h"
#include "tensorflow/lite/micro/kernels/micro_ops.h"
#include "tensorflow/lite/micro/micro_common.h"
#include "tensorflow/lite/micro/micro_interpreter.h"
#include "tensorflow/lite/micro/micro_mutable_op_resolver.h"
#include "tensorflow/lite/schema/schema_generated.h"

#include <new>

namespace tflite {
TFLMRegistration* Register_ETHOSU();
const char*       ethosu_custom_name();
} // namespace tflite

static_assert(kTfLiteOk == k_tflm_shim_ok, "kTfLiteOk mismatch");
static_assert(kTfLiteError == k_tflm_shim_err, "kTfLiteError mismatch");
static_assert(kTfLiteInt8 == k_tflm_shim_type_int8, "kTfLiteInt8 mismatch");
static_assert(TFLITE_SCHEMA_VERSION == k_tflm_shim_schema_version, "schema version mismatch");
static_assert(tflite::BuiltinOperator_ADD == k_tflm_shim_op_add, "ADD mismatch");
static_assert(tflite::BuiltinOperator_AVERAGE_POOL_2D == k_tflm_shim_op_average_pool_2d,
              "AVERAGE_POOL_2D mismatch");
static_assert(tflite::BuiltinOperator_CONCATENATION == k_tflm_shim_op_concatenation,
              "CONCATENATION mismatch");
static_assert(tflite::BuiltinOperator_CONV_2D == k_tflm_shim_op_conv_2d, "CONV_2D mismatch");
static_assert(tflite::BuiltinOperator_DEPTHWISE_CONV_2D == k_tflm_shim_op_depthwise_conv_2d,
              "DEPTHWISE_CONV_2D mismatch");
static_assert(tflite::BuiltinOperator_FULLY_CONNECTED == k_tflm_shim_op_fully_connected,
              "FULLY_CONNECTED mismatch");
static_assert(tflite::BuiltinOperator_LOGISTIC == k_tflm_shim_op_logistic, "LOGISTIC mismatch");
static_assert(tflite::BuiltinOperator_MAX_POOL_2D == k_tflm_shim_op_max_pool_2d,
              "MAX_POOL_2D mismatch");
static_assert(tflite::BuiltinOperator_MUL == k_tflm_shim_op_mul, "MUL mismatch");
static_assert(tflite::BuiltinOperator_RESHAPE == k_tflm_shim_op_reshape, "RESHAPE mismatch");
static_assert(tflite::BuiltinOperator_SOFTMAX == k_tflm_shim_op_softmax, "SOFTMAX mismatch");
static_assert(tflite::BuiltinOperator_CUSTOM == k_tflm_shim_op_custom, "CUSTOM mismatch");
static_assert(tflite::BuiltinOperator_QUANTIZE == k_tflm_shim_op_quantize, "QUANTIZE mismatch");

struct tflm_resolver_s {
  tflite::MicroMutableOpResolver<k_tflm_shim_resolver_slots> resolver;
};

struct tflm_model_buf_s {
  flatbuffers::FlatBufferBuilder fbb;
  const tflite::Model*           model;
  explicit tflm_model_buf_s() : fbb(4096U), model(nullptr) {}
};

struct tflm_interpreter_s {
  tflite::MicroInterpreter interp;
  tflm_interpreter_s(const tflite::Model*       m,
                     const tflite::MicroOpResolver& r,
                     uint8_t*                   arena,
                     size_t                     arena_bytes)
    : interp(m, r, arena, arena_bytes)
  {
  }
};

namespace {

constexpr int   k_in_h      = 2;
constexpr int   k_in_w      = 2;
constexpr int   k_in_ch     = 2;
constexpr int   k_out_ch    = 2;
constexpr int   k_conv_vals = 8;
constexpr float k_in_scale  = 0.5F;
constexpr float k_w_scale   = 0.5F;
constexpr float k_out_scale = 0.25F;

constexpr int8_t  k_weights[k_out_ch * k_in_ch] = {1, 2, 3, -1};
constexpr int32_t k_bias[k_out_ch]              = {4, -5};

int32_t g_fake_invoke_calls = 0;

TfLiteStatus fake_ethosu_invoke(TfLiteContext* context, TfLiteNode* node)
{
  (void)context;
  (void)node;
  ++g_fake_invoke_calls;
  return kTfLiteOk;
}

TFLMRegistration g_fake_ethosu = {
  /*init=*/nullptr,
  /*free=*/nullptr,
  /*prepare=*/nullptr,
  /*invoke=*/fake_ethosu_invoke,
  /*reset=*/nullptr,
  /*builtin_code=*/0,
  /*custom_name=*/nullptr,
};

TFLMRegistration g_fake_ethosu_null = {
  /*init=*/nullptr,
  /*free=*/nullptr,
  /*prepare=*/nullptr,
  /*invoke=*/nullptr,
  /*reset=*/nullptr,
  /*builtin_code=*/0,
  /*custom_name=*/nullptr,
};

tflm_op_info_t fill_op_info(const TFLMRegistration* reg)
{
  tflm_op_info_t info = {};
  if (reg == nullptr) {
    return info;
  }
  info.found                 = true;
  info.has_invoke            = (reg->invoke != nullptr);
  info.builtin_code          = static_cast<int32_t>(reg->builtin_code);
  info.custom_name           = reg->custom_name;
  info.invoke_ptr            = reinterpret_cast<const void*>(reg->invoke);
  info.is_fake_ethosu_invoke = (reg->invoke == fake_ethosu_invoke);
  return info;
}

tflm_tensor_info_t fill_tensor_info(TfLiteTensor* tensor)
{
  tflm_tensor_info_t info = {};
  if (tensor == nullptr) {
    return info;
  }
  info.present    = true;
  info.type       = static_cast<int32_t>(tensor->type);
  info.dims_size  = (tensor->dims != nullptr) ? tensor->dims->size : 0;
  for (int i = 0; i < 4 && i < info.dims_size; ++i) {
    info.dims[i] = tensor->dims->data[i];
  }
  info.bytes      = tensor->bytes;
  info.scale      = tensor->params.scale;
  info.zero_point = tensor->params.zero_point;
  info.data_int8  = tensor->data.int8;
  return info;
}

flatbuffers::Offset<tflite::QuantizationParameters> quant_one(flatbuffers::FlatBufferBuilder& fbb,
                                                              float                           scale)
{
  const float   scales[1]      = {scale};
  const int64_t zero_points[1] = {0};
  return tflite::CreateQuantizationParameters(
      fbb, 0, 0, fbb.CreateVector(scales, 1U), fbb.CreateVector(zero_points, 1U));
}

flatbuffers::Offset<tflite::QuantizationParameters> quant_per_channel(
    flatbuffers::FlatBufferBuilder& fbb, float scale)
{
  const float   scales[k_out_ch]      = {scale, scale};
  const int64_t zero_points[k_out_ch] = {0, 0};
  return tflite::CreateQuantizationParameters(fbb,
                                              0,
                                              0,
                                              fbb.CreateVector(scales, static_cast<size_t>(k_out_ch)),
                                              fbb.CreateVector(zero_points, static_cast<size_t>(k_out_ch)),
                                              tflite::QuantizationDetails_NONE,
                                              0,
                                              0);
}

} // namespace

extern "C" {

const void* tflm_shim_register_ethosu_ptr(void)
{
  return reinterpret_cast<const void*>(tflite::Register_ETHOSU());
}

const char* tflm_shim_ethosu_custom_name(void)
{
  return tflite::ethosu_custom_name();
}

int32_t tflm_shim_fake_ethosu_invoke_calls(void)
{
  return g_fake_invoke_calls;
}

void tflm_shim_reset_fake_ethosu_invoke_calls(void)
{
  g_fake_invoke_calls = 0;
}

void tflm_shim_get_pooling_invoke_ptrs(const void** out_max_pool_invoke,
                                       const void** out_avg_pool_invoke)
{
  if (out_max_pool_invoke != nullptr) {
    *out_max_pool_invoke = reinterpret_cast<const void*>(tflite::Register_MAX_POOL_2D().invoke);
  }
  if (out_avg_pool_invoke != nullptr) {
    *out_avg_pool_invoke =
        reinterpret_cast<const void*>(tflite::Register_AVERAGE_POOL_2D().invoke);
  }
}

tflm_resolver_t* tflm_shim_resolver_create(void)
{
  return new (std::nothrow) tflm_resolver_t();
}

void tflm_shim_resolver_destroy(tflm_resolver_t* resolver)
{
  delete resolver;
}

uint32_t tflm_shim_resolver_add_vendored_builtins(tflm_resolver_t* resolver)
{
  if (resolver == nullptr) {
    return 0U;
  }
  auto&    r  = resolver->resolver;
  uint32_t ok = 0U;
  ok += (r.AddConv2D() == kTfLiteOk) ? 1U : 0U;
  ok += (r.AddDepthwiseConv2D() == kTfLiteOk) ? 1U : 0U;
  ok += (r.AddFullyConnected() == kTfLiteOk) ? 1U : 0U;
  ok += (r.AddAdd() == kTfLiteOk) ? 1U : 0U;
  ok += (r.AddMul() == kTfLiteOk) ? 1U : 0U;
  ok += (r.AddReshape() == kTfLiteOk) ? 1U : 0U;
  ok += (r.AddSoftmax() == kTfLiteOk) ? 1U : 0U;
  ok += (r.AddAveragePool2D() == kTfLiteOk) ? 1U : 0U;
  ok += (r.AddMaxPool2D() == kTfLiteOk) ? 1U : 0U;
  return ok;
}

int32_t tflm_shim_resolver_add_conv2d(tflm_resolver_t* resolver)
{
  if (resolver == nullptr) {
    return kTfLiteError;
  }
  return static_cast<int32_t>(resolver->resolver.AddConv2D());
}

int32_t tflm_shim_resolver_add_reshape(tflm_resolver_t* resolver)
{
  if (resolver == nullptr) {
    return kTfLiteError;
  }
  return static_cast<int32_t>(resolver->resolver.AddReshape());
}

int32_t tflm_shim_resolver_add_custom_fake_ethosu(tflm_resolver_t* resolver,
                                                  const char*      name,
                                                  bool             null_invoke)
{
  if (resolver == nullptr) {
    return kTfLiteError;
  }
  TFLMRegistration* reg = null_invoke ? &g_fake_ethosu_null : &g_fake_ethosu;
  return static_cast<int32_t>(resolver->resolver.AddCustom(name, reg));
}

tflm_op_info_t tflm_shim_resolver_find_builtin(const tflm_resolver_t* resolver, int32_t builtin_op)
{
  if (resolver == nullptr) {
    return tflm_op_info_t{};
  }
  auto& mut = const_cast<tflm_resolver_t*>(resolver)->resolver;
  return fill_op_info(mut.FindOp(static_cast<tflite::BuiltinOperator>(builtin_op)));
}

tflm_op_info_t tflm_shim_resolver_find_custom(const tflm_resolver_t* resolver, const char* name)
{
  if (resolver == nullptr) {
    return tflm_op_info_t{};
  }
  auto& mut = const_cast<tflm_resolver_t*>(resolver)->resolver;
  return fill_op_info(mut.FindOp(name));
}

tflm_model_buf_t* tflm_shim_build_conv_model(bool with_reshape)
{
  tflm_model_buf_t* m = new (std::nothrow) tflm_model_buf_s();
  if (m == nullptr) {
    return nullptr;
  }
  auto& fbb = m->fbb;

  flatbuffers::Offset<tflite::Buffer> buffers[4];
  buffers[0] = tflite::CreateBuffer(fbb);
  buffers[1] = tflite::CreateBuffer(
      fbb, fbb.CreateVector(reinterpret_cast<const uint8_t*>(k_weights), sizeof(k_weights)));
  buffers[2] = tflite::CreateBuffer(
      fbb, fbb.CreateVector(reinterpret_cast<const uint8_t*>(k_bias), sizeof(k_bias)));
  const int32_t shape_param[2] = {1, k_conv_vals};
  buffers[3]                   = tflite::CreateBuffer(
      fbb, fbb.CreateVector(reinterpret_cast<const uint8_t*>(shape_param), sizeof(shape_param)));

  const int32_t in_shape[4]    = {1, k_in_h, k_in_w, k_in_ch};
  const int32_t w_shape[4]     = {k_out_ch, 1, 1, k_in_ch};
  const int32_t b_shape[1]     = {k_out_ch};
  const int32_t out_shape[4]   = {1, k_in_h, k_in_w, k_out_ch};
  const int32_t flat_shape[2]  = {1, k_conv_vals};
  const int32_t param_shape[1] = {2};

  flatbuffers::Offset<tflite::Tensor> tensors[6];
  tensors[0] = tflite::CreateTensor(fbb,
                                    fbb.CreateVector(in_shape, 4U),
                                    tflite::TensorType_INT8,
                                    0,
                                    fbb.CreateString("input"),
                                    quant_one(fbb, k_in_scale));
  tensors[1] = tflite::CreateTensor(fbb,
                                    fbb.CreateVector(w_shape, 4U),
                                    tflite::TensorType_INT8,
                                    1,
                                    fbb.CreateString("weights"),
                                    quant_per_channel(fbb, k_w_scale));
  tensors[2] = tflite::CreateTensor(fbb,
                                    fbb.CreateVector(b_shape, 1U),
                                    tflite::TensorType_INT32,
                                    2,
                                    fbb.CreateString("bias"),
                                    quant_per_channel(fbb, k_out_scale));
  tensors[3] = tflite::CreateTensor(fbb,
                                    fbb.CreateVector(out_shape, 4U),
                                    tflite::TensorType_INT8,
                                    0,
                                    fbb.CreateString("conv_out"),
                                    quant_one(fbb, k_out_scale));
  tensors[4] = tflite::CreateTensor(fbb,
                                    fbb.CreateVector(param_shape, 1U),
                                    tflite::TensorType_INT32,
                                    3,
                                    fbb.CreateString("new_shape"),
                                    0);
  tensors[5] = tflite::CreateTensor(fbb,
                                    fbb.CreateVector(flat_shape, 2U),
                                    tflite::TensorType_INT8,
                                    0,
                                    fbb.CreateString("flat_out"),
                                    quant_one(fbb, k_out_scale));

  flatbuffers::Offset<tflite::OperatorCode> codes[2];
  codes[0] = tflite::CreateOperatorCode(fbb, 0, 0, 1, tflite::BuiltinOperator_CONV_2D);
  codes[1] = tflite::CreateOperatorCode(fbb, 0, 0, 1, tflite::BuiltinOperator_RESHAPE);

  const int32_t                         conv_in[3]  = {0, 1, 2};
  const int32_t                         conv_out[1] = {3};
  flatbuffers::Offset<tflite::Operator> ops[2];
  ops[0] = tflite::CreateOperator(
      fbb,
      0,
      fbb.CreateVector(conv_in, 3U),
      fbb.CreateVector(conv_out, 1U),
      tflite::BuiltinOptions_Conv2DOptions,
      tflite::CreateConv2DOptions(
          fbb, tflite::Padding_VALID, 1, 1, tflite::ActivationFunctionType_NONE, 1, 1)
          .Union());

  const int32_t reshape_in[2]  = {3, 4};
  const int32_t reshape_out[1] = {5};
  ops[1]                       = tflite::CreateOperator(
      fbb,
      1,
      fbb.CreateVector(reshape_in, 2U),
      fbb.CreateVector(reshape_out, 1U),
      tflite::BuiltinOptions_ReshapeOptions,
      tflite::CreateReshapeOptions(fbb, fbb.CreateVector(flat_shape, 2U)).Union());

  const int32_t  graph_in[1]  = {0};
  const int32_t  conv_only[1] = {3};
  const int32_t  reshaped[1]  = {5};
  const size_t   tensor_count = with_reshape ? 6U : 4U;
  const size_t   op_count     = with_reshape ? 2U : 1U;
  const int32_t* graph_out    = with_reshape ? reshaped : conv_only;

  const flatbuffers::Offset<tflite::SubGraph> subgraph = tflite::CreateSubGraph(
      fbb,
      fbb.CreateVector(tensors, tensor_count),
      fbb.CreateVector(graph_in, 1U),
      fbb.CreateVector(graph_out, 1U),
      fbb.CreateVector(ops, op_count),
      fbb.CreateString("conv_int8"));

  const flatbuffers::Offset<tflite::Model> model = tflite::CreateModel(
      fbb,
      TFLITE_SCHEMA_VERSION,
      fbb.CreateVector(codes, op_count),
      fbb.CreateVector(&subgraph, 1U),
      fbb.CreateString("ra8 interpreter fixture"),
      fbb.CreateVector(buffers, 4U));
  fbb.Finish(model, tflite::ModelIdentifier());
  m->model = tflite::GetModel(fbb.GetBufferPointer());
  return m;
}

tflm_model_buf_t* tflm_shim_build_ethosu_model(void)
{
  tflm_model_buf_t* m = new (std::nothrow) tflm_model_buf_s();
  if (m == nullptr) {
    return nullptr;
  }
  auto& fbb = m->fbb;

  flatbuffers::Offset<tflite::Buffer> buffers[1];
  buffers[0] = tflite::CreateBuffer(fbb);

  const int32_t                       shape[2] = {1, k_conv_vals};
  flatbuffers::Offset<tflite::Tensor> tensors[2];
  tensors[0] = tflite::CreateTensor(fbb,
                                    fbb.CreateVector(shape, 2U),
                                    tflite::TensorType_INT8,
                                    0,
                                    fbb.CreateString("input"),
                                    quant_one(fbb, k_in_scale));
  tensors[1] = tflite::CreateTensor(fbb,
                                    fbb.CreateVector(shape, 2U),
                                    tflite::TensorType_INT8,
                                    0,
                                    fbb.CreateString("output"),
                                    quant_one(fbb, k_out_scale));

  flatbuffers::Offset<tflite::OperatorCode> codes[1];
  codes[0] = tflite::CreateOperatorCode(
      fbb, 0, fbb.CreateString(tflite::ethosu_custom_name()), 1, tflite::BuiltinOperator_CUSTOM);

  const int32_t                         op_in[1]  = {0};
  const int32_t                         op_out[1] = {1};
  flatbuffers::Offset<tflite::Operator> ops[1];
  ops[0] =
      tflite::CreateOperator(fbb, 0, fbb.CreateVector(op_in, 1U), fbb.CreateVector(op_out, 1U));

  const flatbuffers::Offset<tflite::SubGraph> subgraph = tflite::CreateSubGraph(
      fbb,
      fbb.CreateVector(tensors, 2U),
      fbb.CreateVector(op_in, 1U),
      fbb.CreateVector(op_out, 1U),
      fbb.CreateVector(ops, 1U),
      fbb.CreateString("ethosu_only"));

  const flatbuffers::Offset<tflite::Model> model = tflite::CreateModel(
      fbb,
      TFLITE_SCHEMA_VERSION,
      fbb.CreateVector(codes, 1U),
      fbb.CreateVector(&subgraph, 1U),
      fbb.CreateString("ra8 ethos-u refusal fixture"),
      fbb.CreateVector(buffers, 1U));
  fbb.Finish(model, tflite::ModelIdentifier());
  m->model = tflite::GetModel(fbb.GetBufferPointer());
  return m;
}

void tflm_shim_model_destroy(tflm_model_buf_t* model)
{
  delete model;
}

uint32_t tflm_shim_model_version(const tflm_model_buf_t* model)
{
  if (model == nullptr || model->model == nullptr) {
    return 0U;
  }
  return model->model->version();
}

tflm_interpreter_t* tflm_shim_interpreter_create(const tflm_model_buf_t* model,
                                                 const tflm_resolver_t*  resolver,
                                                 uint8_t*                arena,
                                                 size_t                  arena_bytes)
{
  if (model == nullptr || model->model == nullptr || resolver == nullptr || arena == nullptr) {
    return nullptr;
  }
  return new (std::nothrow) tflm_interpreter_s(model->model, resolver->resolver, arena, arena_bytes);
}

void tflm_shim_interpreter_destroy(tflm_interpreter_t* interp)
{
  delete interp;
}

int32_t tflm_shim_interpreter_allocate_tensors(tflm_interpreter_t* interp)
{
  if (interp == nullptr) {
    return kTfLiteError;
  }
  return static_cast<int32_t>(interp->interp.AllocateTensors());
}

int32_t tflm_shim_interpreter_invoke(tflm_interpreter_t* interp)
{
  if (interp == nullptr) {
    return kTfLiteError;
  }
  return static_cast<int32_t>(interp->interp.Invoke());
}

size_t tflm_shim_interpreter_inputs_size(const tflm_interpreter_t* interp)
{
  if (interp == nullptr) {
    return 0U;
  }
  return interp->interp.inputs_size();
}

size_t tflm_shim_interpreter_outputs_size(const tflm_interpreter_t* interp)
{
  if (interp == nullptr) {
    return 0U;
  }
  return interp->interp.outputs_size();
}

size_t tflm_shim_interpreter_arena_used_bytes(const tflm_interpreter_t* interp)
{
  if (interp == nullptr) {
    return 0U;
  }
  return interp->interp.arena_used_bytes();
}

tflm_tensor_info_t tflm_shim_interpreter_input_info(tflm_interpreter_t* interp, size_t index)
{
  if (interp == nullptr) {
    return tflm_tensor_info_t{};
  }
  return fill_tensor_info(interp->interp.input(index));
}

tflm_tensor_info_t tflm_shim_interpreter_output_info(tflm_interpreter_t* interp, size_t index)
{
  if (interp == nullptr) {
    return tflm_tensor_info_t{};
  }
  return fill_tensor_info(interp->interp.output(index));
}

} // extern "C"

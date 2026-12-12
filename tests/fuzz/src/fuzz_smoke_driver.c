/**
 * @file tests/fuzz/src/fuzz_smoke_driver.c
 * @brief Deterministic smoke and corpus driver for libFuzzer harnesses under zig build.
 *
 * @details
 * Exercises every `LLVMFuzzerTestOneInput` harness over empty, boundary,
 * deterministic pattern, and any CLI-supplied corpus/regression files so all
 * fuzz targets compile, link, and execute under `zig build fuzz` and
 * `zig build test -Dsuite=fuzz` without requiring Clang's libFuzzer runtime.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

#include "fuzz_entry.h"

enum {
  k_smoke_pattern_len  = 64U,
  k_smoke_corpus_limit = 4U * 1024U * 1024U,
};

static uint8_t s_corpus_buf[k_smoke_corpus_limit];

static int run_corpus_file(const char* path)
{
  FILE* fp = fopen(path, "rb");
  if (fp == nullptr) {
    fprintf(stderr, "fuzz_smoke_driver: failed to open corpus file: %s\n", path);
    return 1;
  }
  const size_t nread = fread(s_corpus_buf, 1U, sizeof(s_corpus_buf), fp);
  const int    ferr  = ferror(fp);
  (void)fclose(fp);
  if (ferr != 0) {
    fprintf(stderr, "fuzz_smoke_driver: read error on corpus file: %s\n", path);
    return 1;
  }
  (void)LLVMFuzzerTestOneInput(s_corpus_buf, nread);
  return 0;
}

int main(int argc, char** argv)
{
  static const uint8_t s_empty[1]  = {0U};
  static const uint8_t s_zero[1]   = {0x00U};
  static const uint8_t s_ones[1]   = {0xFFU};
  uint8_t              ramp[k_smoke_pattern_len];
  uint8_t              ff[k_smoke_pattern_len];

  for (size_t i = 0U; i < k_smoke_pattern_len; ++i) {
    ramp[i] = (uint8_t)i;
    ff[i]   = 0xFFU;
  }

  (void)LLVMFuzzerTestOneInput(s_empty, 0U);
  (void)LLVMFuzzerTestOneInput(s_zero, sizeof(s_zero));
  (void)LLVMFuzzerTestOneInput(s_ones, sizeof(s_ones));
  (void)LLVMFuzzerTestOneInput(ramp, sizeof(ramp));
  (void)LLVMFuzzerTestOneInput(ff, sizeof(ff));

  for (int i = 1; i < argc; ++i) {
    if (run_corpus_file(argv[i]) != 0) {
      return 1;
    }
  }
  return 0;
}

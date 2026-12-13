/**
 * @file ra8_zig_levelx.h
 * @brief Freestanding C ABI for `ra8_zig_levelx` NOR/NAND wear-leveling store.
 *
 * Zero dynamic allocation: callers supply the handle object and a bounded
 * working arena sized via `ra8_lx_nor_required_arena_bytes()` or
 * `ra8_lx_nand_required_arena_bytes()`.
 *
 * SPDX-License-Identifier: MIT
 * Copyright (c) 2026 Brighton Sikarskie
 */

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

#include <stddef.h>
#include <stdint.h>

typedef enum {
  k_ra8_lx_ok = 0,
  k_ra8_lx_err_invalid_arg = -1,
  k_ra8_lx_err_invalid_geometry = -2,
  k_ra8_lx_err_not_formatted = -3,
  k_ra8_lx_err_not_open = -4,
  k_ra8_lx_err_out_of_range = -5,
  k_ra8_lx_err_sector_not_found = -6,
  k_ra8_lx_err_no_free_space = -7,
  k_ra8_lx_err_bad_block = -8,
  k_ra8_lx_err_ecc_uncorrectable = -9,
  k_ra8_lx_err_erase_verify_failed = -10,
  k_ra8_lx_err_driver_error = -11,
  k_ra8_lx_err_corrupt_metadata = -12,
  k_ra8_lx_err_buffer_too_small = -13,
  k_ra8_lx_err_power_loss = -14,
} ra8_lx_status_t;

typedef struct {
  void* ctx;
  int32_t (*read_fn)(void* ctx, uint64_t byte_offset, uint8_t* dst, uint32_t len);
  int32_t (*program_fn)(void* ctx, uint64_t byte_offset, const uint8_t* src, uint32_t len);
  int32_t (*erase_block_fn)(void* ctx, uint32_t block);
} ra8_lx_nor_driver_t;

typedef struct {
  uint32_t total_blocks;
  uint32_t block_size;
  uint16_t sector_size;
  uint8_t  enable_software_ecc;
  uint8_t  verify_erased;
  uint32_t spare_blocks;
  uint32_t logical_sectors;
  uint32_t max_wear_delta;
  uint32_t cache_entries;
} ra8_lx_nor_config_t;

typedef struct {
  void* ctx;
  int32_t (*read_page_fn)(void* ctx, uint32_t block, uint32_t page,
                          uint8_t* data_dst, uint32_t data_len,
                          uint8_t* spare_dst, uint32_t spare_len);
  int32_t (*program_page_fn)(void* ctx, uint32_t block, uint32_t page,
                             const uint8_t* data_src, uint32_t data_len,
                             const uint8_t* spare_src, uint32_t spare_len);
  int32_t (*erase_block_fn)(void* ctx, uint32_t block);
  int32_t (*mark_bad_block_fn)(void* ctx, uint32_t block);
} ra8_lx_nand_driver_t;

typedef struct {
  uint32_t total_blocks;
  uint32_t pages_per_block;
  uint16_t page_size;
  uint16_t spare_size;
  uint32_t bbt_blocks;
  uint32_t spare_blocks;
  uint32_t logical_blocks;
  uint32_t max_wear_delta;
  uint32_t scrub_threshold;
  uint8_t  enable_software_ecc;
  uint8_t  reserved[3];
} ra8_lx_nand_config_t;

typedef struct {
  uint32_t total_blocks;
  uint32_t good_blocks;
  uint32_t bad_blocks;
  uint32_t free_blocks;
  uint64_t usable_sectors;
  uint64_t mapped_sectors;
  uint32_t min_erase_count;
  uint32_t max_erase_count;
  uint32_t avg_erase_count;
  uint32_t _pad;
  uint64_t total_erases;
  uint64_t total_writes;
  uint64_t total_reads;
  uint64_t reclaim_count;
  uint64_t static_wear_moves;
  uint64_t ecc_corrections;
  uint64_t ecc_failures;
  uint64_t scrub_count;
} ra8_lx_wear_stats_t;

typedef struct {
  _Alignas(8) uint8_t _opaque[512];
} ra8_lx_nor_t;

typedef struct {
  _Alignas(8) uint8_t _opaque[512];
} ra8_lx_nand_t;

size_t  ra8_lx_nor_required_arena_bytes(const ra8_lx_nor_config_t* cfg);
int32_t ra8_lx_nor_init(ra8_lx_nor_t* handle, const ra8_lx_nor_driver_t* driver,
                        const ra8_lx_nor_config_t* cfg, uint8_t* arena, size_t arena_bytes);
int32_t ra8_lx_nor_format(ra8_lx_nor_t* handle);
int32_t ra8_lx_nor_open(ra8_lx_nor_t* handle);
void    ra8_lx_nor_close(ra8_lx_nor_t* handle);
int32_t ra8_lx_nor_read_sector(ra8_lx_nor_t* handle, uint32_t lba, uint8_t* dst, uint32_t dst_len);
int32_t ra8_lx_nor_write_sector(ra8_lx_nor_t* handle, uint32_t lba, const uint8_t* src, uint32_t src_len);
int32_t ra8_lx_nor_release_sector(ra8_lx_nor_t* handle, uint32_t lba);
int32_t ra8_lx_nor_stats(const ra8_lx_nor_t* handle, ra8_lx_wear_stats_t* out);

size_t  ra8_lx_nand_required_arena_bytes(const ra8_lx_nand_config_t* cfg);
int32_t ra8_lx_nand_init(ra8_lx_nand_t* handle, const ra8_lx_nand_driver_t* driver,
                         const ra8_lx_nand_config_t* cfg, uint8_t* arena, size_t arena_bytes);
int32_t ra8_lx_nand_format(ra8_lx_nand_t* handle);
int32_t ra8_lx_nand_open(ra8_lx_nand_t* handle);
void    ra8_lx_nand_close(ra8_lx_nand_t* handle);
int32_t ra8_lx_nand_read_sector(ra8_lx_nand_t* handle, uint64_t lba, uint8_t* dst, uint32_t dst_len);
int32_t ra8_lx_nand_write_sector(ra8_lx_nand_t* handle, uint64_t lba, const uint8_t* src, uint32_t src_len);
int32_t ra8_lx_nand_release_sector(ra8_lx_nand_t* handle, uint64_t lba);
int32_t ra8_lx_nand_release_block(ra8_lx_nand_t* handle, uint32_t logical_block);
int32_t ra8_lx_nand_stats(const ra8_lx_nand_t* handle, ra8_lx_wear_stats_t* out);

#ifdef __cplusplus
}
#endif

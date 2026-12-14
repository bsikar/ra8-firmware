/* SPDX-License-Identifier: MIT
 * Copyright (c) 2026 Brighton Sikarskie
 *
 * Clean-room first-party C ABI header backed by apps/shared_libs/zig_deflate.
 * Provides the subset of zlib/DEFLATE/ZIP declarations used across the
 * ra8-firmware libraries, host tests, and offline tools (RA8FW-1605).
 */
#ifndef RA8_ZIG_DEFLATE_MINIZ_H
#define RA8_ZIG_DEFLATE_MINIZ_H

#include <stdalign.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef uint8_t       mz_uint8;
typedef int8_t        mz_int8;
typedef uint16_t      mz_uint16;
typedef int16_t       mz_int16;
typedef uint32_t      mz_uint32;
typedef int32_t       mz_int32;
typedef uint64_t      mz_uint64;
typedef int64_t       mz_int64;
typedef unsigned int  mz_uint;
typedef int           mz_bool;
typedef unsigned long mz_ulong;

#ifndef MZ_FALSE
#define MZ_FALSE 0
#endif
#ifndef MZ_TRUE
#define MZ_TRUE 1
#endif

#define MZ_VERSION "zig_deflate-1.0"

enum {
  MZ_OK = 0,
  MZ_STREAM_END = 1,
  MZ_NEED_DICT = 2,
  MZ_ERRNO = -1,
  MZ_STREAM_ERROR = -2,
  MZ_DATA_ERROR = -3,
  MZ_MEM_ERROR = -4,
  MZ_BUF_ERROR = -5,
  MZ_VERSION_ERROR = -6,
  MZ_PARAM_ERROR = -10000
};

enum {
  MZ_NO_COMPRESSION = 0,
  MZ_BEST_SPEED = 1,
  MZ_BEST_COMPRESSION = 9,
  MZ_UBER_COMPRESSION = 10,
  MZ_DEFAULT_LEVEL = 6,
  MZ_DEFAULT_COMPRESSION = -1
};

#define MZ_DEFAULT_WINDOW_BITS 15
#define MZ_DEFAULT_STRATEGY    0
#define MZ_CRC32_INIT          0

#define MZ_FILE   void
#define MZ_TIME_T long

void     mz_free(void* p);
mz_ulong mz_adler32(mz_ulong adler, const unsigned char* ptr, size_t buf_len);
mz_ulong mz_crc32(mz_ulong crc, const unsigned char* ptr, size_t buf_len);

int mz_compress(unsigned char* pDest, mz_ulong* pDest_len, const unsigned char* pSource, mz_ulong source_len);
int mz_compress2(unsigned char*       pDest,
                 mz_ulong*            pDest_len,
                 const unsigned char* pSource,
                 mz_ulong             source_len,
                 int                  level);

/* ---- tinfl (DEFLATE inflate) ------------------------------------------- */

enum {
  TINFL_FLAG_PARSE_ZLIB_HEADER = 1,
  TINFL_FLAG_HAS_MORE_INPUT = 2,
  TINFL_FLAG_USING_NON_WRAPPING_OUTPUT_BUF = 4,
  TINFL_FLAG_COMPUTE_ADLER32 = 8
};

#define TINFL_DECOMPRESS_MEM_TO_MEM_FAILED ((size_t)(-1))

#if defined(_M_X64) || defined(_WIN64) || defined(__MINGW64__) || defined(_LP64) || defined(__LP64__) || defined(__x86_64__)
#define TINFL_BITBUF_SIZE 64
typedef mz_uint64 tinfl_bit_buf_t;
#else
#define TINFL_BITBUF_SIZE 32
typedef mz_uint32 tinfl_bit_buf_t;
#endif

typedef mz_int32 tinfl_status;
#define TINFL_STATUS_FAILED_CANNOT_MAKE_PROGRESS (-4)
#define TINFL_STATUS_ADLER32_MISMATCH (-3)
#define TINFL_STATUS_CRC32_MISMATCH (-2)
#define TINFL_STATUS_FAILED (-1)
#define TINFL_STATUS_DONE 0
#define TINFL_STATUS_NEEDS_MORE_INPUT 1
#define TINFL_STATUS_HAS_MORE_OUTPUT 2

enum {
  TINFL_MAX_HUFF_TABLES = 3,
  TINFL_MAX_HUFF_SYMBOLS_0 = 288,
  TINFL_MAX_HUFF_SYMBOLS_1 = 32,
  TINFL_MAX_HUFF_SYMBOLS_2 = 19,
  TINFL_FAST_LOOKUP_BITS = 10,
  TINFL_FAST_LOOKUP_SIZE = 1 << TINFL_FAST_LOOKUP_BITS
};

typedef struct tinfl_decompressor_tag {
  mz_uint32 m_state;
  mz_uint32 m_reserved;
  mz_uint64 m_opaque[5119];
} tinfl_decompressor;

#define tinfl_init(r) \
  do {                \
    (r)->m_state = 0; \
  } while (0)

tinfl_status tinfl_decompress(tinfl_decompressor* r,
                              const mz_uint8*     pIn_buf_next,
                              size_t*             pIn_buf_size,
                              mz_uint8*           pOut_buf_start,
                              mz_uint8*           pOut_buf_next,
                              size_t*             pOut_buf_size,
                              const mz_uint32     decomp_flags);

size_t tinfl_decompress_mem_to_mem(void*       pOut_buf,
                                   size_t      out_buf_len,
                                   const void* pSrc_buf,
                                   size_t      src_buf_len,
                                   int         flags);

/* ---- tdefl (DEFLATE compress) ------------------------------------------ */

typedef mz_bool (*tdefl_put_buf_func_ptr)(const void* pBuf, int len, void* pUser);

enum {
  TDEFL_WRITE_ZLIB_HEADER = 0x01000,
  TDEFL_COMPUTE_ADLER32 = 0x02000,
  TDEFL_GREEDY_PARSING_FLAG = 0x04000,
  TDEFL_NONDETERMINISTIC_PARSING_FLAG = 0x08000,
  TDEFL_RLE_MATCHES = 0x10000,
  TDEFL_FILTER_MATCHES = 0x20000,
  TDEFL_FORCE_ALL_STATIC_BLOCKS = 0x40000,
  TDEFL_FORCE_ALL_RAW_BLOCKS = 0x80000,
  TDEFL_DEFAULT_MAX_PROBES = 128
};

enum {
  TDEFL_MAX_HUFF_TABLES = 3,
  TDEFL_MAX_HUFF_SYMBOLS = 288,
  TDEFL_LZ_DICT_SIZE = 32768,
  TDEFL_MAX_MATCH_LEN = 258,
  TDEFL_LZ_CODE_BUF_SIZE = 64 * 1024,
  TDEFL_OUT_BUF_SIZE = (TDEFL_LZ_CODE_BUF_SIZE * 13) / 10,
  TDEFL_LZ_HASH_BITS = 15,
  TDEFL_LZ_HASH_SIZE = 1 << TDEFL_LZ_HASH_BITS
};

typedef enum {
  TDEFL_STATUS_BAD_PARAM = -2,
  TDEFL_STATUS_PUT_BUF_FAILED = -1,
  TDEFL_STATUS_OKAY = 0,
  TDEFL_STATUS_DONE = 1
} tdefl_status;

typedef enum {
  TDEFL_NO_FLUSH = 0,
  TDEFL_SYNC_FLUSH = 2,
  TDEFL_FULL_FLUSH = 3,
  TDEFL_FINISH = 4
} tdefl_flush;

typedef struct tdefl_compressor {
  mz_uint64 m_opaque[28672];
} tdefl_compressor;

tdefl_status tdefl_init(tdefl_compressor*      d,
                        tdefl_put_buf_func_ptr pPut_buf_func,
                        void*                  pPut_buf_user,
                        int                    flags);

tdefl_status tdefl_compress(tdefl_compressor* d,
                            const void*       pIn_buf,
                            size_t*           pIn_buf_size,
                            void*             pOut_buf,
                            size_t*           pOut_buf_size,
                            tdefl_flush       flush);

tdefl_status tdefl_compress_buffer(tdefl_compressor* d,
                                   const void*       pIn_buf,
                                   size_t            in_buf_size,
                                   tdefl_flush       flush);

size_t tdefl_compress_mem_to_mem(void*       pOut_buf,
                                 size_t      out_buf_len,
                                 const void* pSrc_buf,
                                 size_t      src_buf_len,
                                 int         flags);

mz_uint tdefl_create_comp_flags_from_zip_params(int level, int window_bits, int strategy);

/* ---- ZIP archive reader / writer --------------------------------------- */

enum {
  MZ_ZIP_MAX_IO_BUF_SIZE = 64 * 1024,
  MZ_ZIP_MAX_ARCHIVE_FILENAME_SIZE = 512,
  MZ_ZIP_MAX_ARCHIVE_FILE_COMMENT_SIZE = 512
};

typedef enum {
  MZ_ZIP_MODE_INVALID = 0,
  MZ_ZIP_MODE_READING = 1,
  MZ_ZIP_MODE_WRITING = 2,
  MZ_ZIP_MODE_WRITING_HAS_BEEN_FINALIZED = 3
} mz_zip_mode;

typedef enum {
  MZ_ZIP_TYPE_INVALID = 0,
  MZ_ZIP_TYPE_USER = 1,
  MZ_ZIP_TYPE_MEMORY = 2,
  MZ_ZIP_TYPE_HEAP = 3,
  MZ_ZIP_TYPE_FILE = 4,
  MZ_ZIP_TYPE_CFILE = 5
} mz_zip_type;

typedef enum {
  MZ_ZIP_NO_ERROR = 0,
  MZ_ZIP_UNDEFINED_ERROR = 1,
  MZ_ZIP_TOO_MANY_FILES = 2,
  MZ_ZIP_FILE_TOO_LARGE = 3,
  MZ_ZIP_UNSUPPORTED_METHOD = 4,
  MZ_ZIP_UNSUPPORTED_ENCRYPTION = 5,
  MZ_ZIP_UNSUPPORTED_FEATURE = 6,
  MZ_ZIP_FAILED_FINDING_CENTRAL_DIR = 7,
  MZ_ZIP_NOT_AN_ARCHIVE = 8,
  MZ_ZIP_INVALID_HEADER_OR_CORRUPTED = 9,
  MZ_ZIP_UNSUPPORTED_MULTIDISK = 10,
  MZ_ZIP_DECOMPRESSION_FAILED = 11,
  MZ_ZIP_COMPRESSION_FAILED = 12,
  MZ_ZIP_UNEXPECTED_DECOMPRESSED_SIZE = 13,
  MZ_ZIP_CRC_CHECK_FAILED = 14,
  MZ_ZIP_UNSUPPORTED_CDIR_SIZE = 15,
  MZ_ZIP_ALLOC_FAILED = 16,
  MZ_ZIP_FILE_OPEN_FAILED = 17,
  MZ_ZIP_FILE_CREATE_FAILED = 18,
  MZ_ZIP_FILE_WRITE_FAILED = 19,
  MZ_ZIP_FILE_READ_FAILED = 20,
  MZ_ZIP_FILE_CLOSE_FAILED = 21,
  MZ_ZIP_FILE_SEEK_FAILED = 22,
  MZ_ZIP_FILE_STAT_FAILED = 23,
  MZ_ZIP_INVALID_PARAMETER = 24,
  MZ_ZIP_INVALID_FILENAME = 25,
  MZ_ZIP_BUF_TOO_SMALL = 26,
  MZ_ZIP_INTERNAL_ERROR = 27,
  MZ_ZIP_FILE_NOT_FOUND = 28,
  MZ_ZIP_ARCHIVE_TOO_LARGE = 29,
  MZ_ZIP_VALIDATION_FAILED = 30,
  MZ_ZIP_WRITE_CALLBACK_FAILED = 31
} mz_zip_error;

typedef void* (*mz_alloc_func)(void* opaque, size_t items, size_t size);
typedef void  (*mz_free_func)(void* opaque, void* address);
typedef void* (*mz_realloc_func)(void* opaque, void* address, size_t items, size_t size);
typedef size_t (*mz_file_read_func)(void* pOpaque, mz_uint64 file_ofs, void* pBuf, size_t n);
typedef size_t (*mz_file_write_func)(void* pOpaque, mz_uint64 file_ofs, const void* pBuf, size_t n);
typedef mz_bool (*mz_file_needs_keepalive)(void* pOpaque);

typedef struct mz_zip_archive_tag {
  mz_uint64              m_archive_size;
  mz_uint64              m_central_directory_file_ofs;
  mz_uint32              m_total_files;
  mz_zip_mode            m_zip_mode;
  mz_zip_type            m_zip_type;
  mz_zip_error           m_last_error;
  mz_uint64              m_file_offset_alignment;
  mz_alloc_func          m_pAlloc;
  mz_free_func           m_pFree;
  mz_realloc_func        m_pRealloc;
  void*                  m_pAlloc_opaque;
  mz_file_read_func      m_pRead;
  mz_file_write_func     m_pWrite;
  mz_file_needs_keepalive m_pNeeds_keepalive;
  void*                  m_pIO_opaque;
  void*                  m_pState;
} mz_zip_archive;

typedef struct {
  mz_uint32 m_file_index;
  mz_uint64 m_central_dir_ofs;
  mz_uint16 m_version_made_by;
  mz_uint16 m_version_needed;
  mz_uint16 m_bit_flag;
  mz_uint16 m_method;
  mz_uint32 m_crc32;
  mz_uint64 m_comp_size;
  mz_uint64 m_uncomp_size;
  mz_uint16 m_internal_attr;
  mz_uint32 m_external_attr;
  mz_uint64 m_local_header_ofs;
  mz_uint32 m_comment_size;
  mz_bool   m_is_directory;
  mz_bool   m_is_encrypted;
  mz_bool   m_is_supported;
  char      m_filename[MZ_ZIP_MAX_ARCHIVE_FILENAME_SIZE];
  char      m_comment[MZ_ZIP_MAX_ARCHIVE_FILE_COMMENT_SIZE];
  MZ_TIME_T m_time;
} mz_zip_archive_file_stat;

typedef struct mz_zip_reader_extract_iter_state_tag mz_zip_reader_extract_iter_state;

mz_bool   mz_zip_reader_init(mz_zip_archive* pZip, mz_uint64 size, mz_uint32 flags);
mz_bool   mz_zip_reader_init_mem(mz_zip_archive* pZip, const void* pMem, size_t size, mz_uint flags);
mz_bool   mz_zip_reader_end(mz_zip_archive* pZip);
mz_uint   mz_zip_reader_get_num_files(mz_zip_archive* pZip);
mz_bool   mz_zip_reader_is_file_a_directory(mz_zip_archive* pZip, mz_uint file_index);
mz_uint   mz_zip_reader_get_filename(mz_zip_archive* pZip, mz_uint file_index, char* pFilename, mz_uint filename_buf_size);
int       mz_zip_reader_locate_file(mz_zip_archive* pZip, const char* pName, const char* pComment, mz_uint flags);
mz_bool   mz_zip_reader_file_stat(mz_zip_archive* pZip, mz_uint file_index, mz_zip_archive_file_stat* pStat);
mz_bool   mz_zip_reader_extract_to_mem(mz_zip_archive* pZip, mz_uint file_index, void* pBuf, size_t buf_size, mz_uint flags);
mz_zip_reader_extract_iter_state* mz_zip_reader_extract_iter_new(mz_zip_archive* pZip, mz_uint file_index, mz_uint flags);
size_t    mz_zip_reader_extract_iter_read(mz_zip_reader_extract_iter_state* pState, void* pvBuf, size_t buf_size);
mz_bool   mz_zip_reader_extract_iter_free(mz_zip_reader_extract_iter_state* pState);

mz_bool mz_zip_writer_init_heap(mz_zip_archive* pZip, size_t size_to_reserve_at_beginning, size_t initial_allocation_size);
mz_bool mz_zip_writer_add_mem(mz_zip_archive* pZip, const char* pArchive_name, const void* pBuf, size_t buf_size, mz_uint level_and_flags);
mz_bool mz_zip_writer_add_mem_ex_v2(mz_zip_archive* pZip,
                                    const char*     pArchive_name,
                                    const void*     pBuf,
                                    size_t          buf_size,
                                    const void*     pComment,
                                    mz_uint16       comment_size,
                                    mz_uint         level_and_flags,
                                    mz_uint64       uncomp_size,
                                    mz_uint32       uncomp_crc32,
                                    void*           pLast_modified,
                                    const char*     user_extra_data_local,
                                    mz_uint         user_extra_data_local_len,
                                    const char*     user_extra_data_central,
                                    mz_uint         user_extra_data_central_len);
mz_bool mz_zip_writer_finalize_heap_archive(mz_zip_archive* pZip, void** ppBuf, size_t* pSize);
mz_bool mz_zip_writer_end(mz_zip_archive* pZip);

#ifdef __cplusplus
}
#endif

#endif /* RA8_ZIG_DEFLATE_MINIZ_H */

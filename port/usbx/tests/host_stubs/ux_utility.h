#pragma once
#include "ux_api.h"

UINT _ux_system_initialize(VOID* regular_memory_pool_start,
                           ULONG regular_memory_size,
                           VOID* cache_safe_memory_pool_start,
                           ULONG cache_safe_memory_size);
UINT _ux_utility_descriptor_parse(UCHAR* raw_descriptor,
                                  UCHAR* descriptor_structure,
                                  UINT descriptor_entries,
                                  UCHAR* descriptor);
VOID _ux_utility_error_callback_register(VOID (*error_callback)(UINT, UINT, UINT));
VOID _ux_utility_memory_copy(VOID* destination, VOID* source, ULONG length);
VOID _ux_utility_memory_set(VOID* destination, UCHAR value, ULONG length);
VOID _ux_utility_short_put_big_endian(UCHAR* address, USHORT value);
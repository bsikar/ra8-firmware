#pragma once
#include <stdint.h>

typedef unsigned int UINT;
typedef unsigned long ULONG;
typedef void VOID;
typedef uint8_t UCHAR;
typedef uint16_t USHORT;

typedef struct TX_SEMAPHORE_STRUCT {
    uint32_t count;
} TX_SEMAPHORE;

#define TX_SUCCESS 0U
#define TX_WAIT_FOREVER 0xFFFFFFFFUL

UINT tx_semaphore_get(TX_SEMAPHORE* semaphore_ptr, ULONG wait_option);
UINT tx_semaphore_put(TX_SEMAPHORE* semaphore_ptr);
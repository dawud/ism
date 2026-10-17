#ifndef ISM_PULSE_WORKER_H
#define ISM_PULSE_WORKER_H

#include <stddef.h>
#include <stdint.h>

#define ISM_PULSE_WORKER_ABI_VERSION 1U

uint32_t ism_pulse_worker_abi_version(void);

/* The caller owns separate, live byte arrays for this synchronous call.
 * The declared sizes must describe the storage.
 * The request length and writable capacity must fit those sizes.
 * The function preserves the request and the destination tail.
 * A zero result leaves the destination unchanged.
 * The adapter accepts null pointers only for empty storage.
 * It rejects overlapping or wrapped ranges.
 * These checks do not establish allocation provenance, truthful sizes, or exclusive access.
 */
uint32_t ism_pulse_worker_prepare(
  uint8_t *request, size_t request_capacity, uint32_t request_len,
  uint8_t *destination, size_t destination_capacity, uint32_t capacity);

#endif

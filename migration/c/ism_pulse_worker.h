#ifndef ISM_PULSE_WORKER_H
#define ISM_PULSE_WORKER_H

#include <stddef.h>
#include <stdint.h>

#include "ism_pulse_table.h"

#define ISM_PULSE_WORKER_ABI_VERSION 3U
#define ISM_PULSE_WORKER_VALIDATED 0U
#define ISM_PULSE_WORKER_FORMERR 1U
#define ISM_PULSE_WORKER_EMPTY_NOERROR 2U
#define ISM_PULSE_WORKER_PARSED 3U

#define ISM_PULSE_PARSE_UNAVAILABLE 0U
#define ISM_PULSE_PARSE_ACCEPT 1U
#define ISM_PULSE_PARSE_REJECT 2U

uint32_t ism_pulse_worker_abi_version(void);

/* The parser callback can read the first length bytes. It must preserve all storage and retain no pointer. */
typedef uint8_t (*ism_pulse_worker_parser)(uint8_t *request, uint32_t length);

/* The caller owns the table and four separate message buffers. Each buffer holds at least 65,535 bytes.
 * The destination must be separate from the table and all four buffers.
 * A null parser disables parsing. A zero result leaves the destination unchanged.
 */
uint32_t ism_pulse_worker_dispatch(
  const ism_pulse_table *table, uint64_t id, uint8_t mode, ism_pulse_worker_parser parse,
  uint8_t *destination, size_t destination_capacity, uint32_t capacity);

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

/* The header builders use the same storage contract as the question selector.
 * They echo the request ID and write a 12-byte header without calling the validator.
 * They do not enforce the zero-ID policy of the question selector.
 */
uint32_t ism_pulse_worker_prepare_error(
  uint8_t *request, size_t request_capacity, uint32_t request_len,
  uint8_t *destination, size_t destination_capacity, uint32_t capacity);
uint32_t ism_pulse_worker_prepare_empty_noerror(
  uint8_t *request, size_t request_capacity, uint32_t request_len,
  uint8_t *destination, size_t destination_capacity, uint32_t capacity);

#endif

#ifndef ISM_PULSE_RESPONSE_H
#define ISM_PULSE_RESPONSE_H

#include <stddef.h>
#include <stdint.h>

#define ISM_PULSE_RESPONSE_ABI_VERSION 2U

uint32_t ism_pulse_response_abi_version(void);

typedef struct ism_pulse_response_descriptor_s {
  uint64_t stream_id;
  uint8_t *data;
  uint32_t length;
  uint8_t fin;
} ism_pulse_response_descriptor;

_Static_assert(sizeof(void *) == 8 && sizeof(ism_pulse_response_descriptor) == 24 &&
               offsetof(ism_pulse_response_descriptor, data) == 8 &&
               offsetof(ism_pulse_response_descriptor, fin) == 20,
               "unexpected response descriptor ABI");

/* The descriptor preserves the pointer and normalizes every nonzero FIN code to true.
 * This operation does not reserve a send or retain storage.
 * The response must be nonnull even when its capacity is zero.
 *
 * The output must be separate from the response storage.
 * Invalid bounds, alignment, or overlap return zero without writes.
 * Success returns one, including for a zero-length descriptor.
 * The caller must supply live storage and truthful sizes. */
uint32_t ism_pulse_response_prepare(
  uint8_t *response, size_t response_capacity, uint32_t length,
  uint64_t stream_id, uint8_t fin_code, ism_pulse_response_descriptor *out);

/* Synchronous byte framing only; no descriptor, FIN, send or retained pointer.
 * Caller owns live, separate source/destination storage of the declared sizes
 * exclusively for this call. Source length and writable capacity must fit those
 * sizes. Source is unchanged, as is destination beyond the returned length.
 * Null source is accepted only for zero source capacity/length (local empty
 * borrow); destination must be non-null even on a zero-capacity rejection.
 * Invalid descriptors, overlapping/wrapped ranges, length > 65535 or capacity
 * < length + 2 return zero without writes. Empty success returns two.
 * Range checks do not prove allocation provenance, truthful sizes or ownership.
 */
uint32_t ism_pulse_response_frame(
  uint8_t *response, size_t response_capacity, uint32_t length,
  uint8_t *destination, size_t destination_capacity, uint32_t capacity);

#endif

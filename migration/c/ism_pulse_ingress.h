#ifndef ISM_PULSE_INGRESS_H
#define ISM_PULSE_INGRESS_H

#include "ism_pulse_stream.h"

/* This native C interface uses neutral phase and result records from stream ABI version 1. */
#define ISM_PULSE_INGRESS_ABI_VERSION 2U

uint32_t ism_pulse_ingress_abi_version(void);

/* Both functions read the phase without changing it.
   If decoding fails, the code is 3 and the guard rejects empty FIN. */
uint8_t ism_pulse_ingress_phase_code(ism_pulse_phase phase);
uint8_t ism_pulse_ingress_reject_empty_fin(ism_pulse_phase phase);

/* The caller owns live, separate message and input storage for this synchronous call.
   Capacities must describe the complete accessible arrays. The adapter retains no pointer.
   A zero-length fragment ignores the input descriptor and uses a local empty array.
   The message capacity must be at least 65535 bytes, including for an empty FIN.

   Stream IDs must match. FIN must be zero or one.
   Invalid descriptors return Done/code 3 without changing either array.
   Protocol rejection can still copy a bounded prefix before Done.
   These checks do not establish authentication, allocation provenance, or exclusive access. */
ism_pulse_result ism_pulse_ingress_fragment(
  ism_pulse_phase phase, uint64_t context_id, uint64_t fragment_id,
  uint8_t *message, size_t message_capacity,
  uint8_t *input, size_t input_capacity, uint32_t len, uint8_t fin);

#endif

#ifndef ISM_PULSE_STREAM_ADAPTER_H
#define ISM_PULSE_STREAM_ADAPTER_H

#include "ism_shell.h"
#include "ism_pulse_stream.h"

/* Stable-side named conversions, shared by the stream and table marshalers. */
ism_pulse_phase ism_pulse_phase_to_wire(ism_stream_phase in);
ism_stream_phase ism_pulse_phase_from_wire(ism_pulse_phase in);

/* Same caller-owned shell context and storage as the Low* ingress boundary;
   calls are serialized, and the message buffer has the fixed shell capacity. */
uint8_t ism_pulse_ingress_data(ism_stream_context *stream,
                             uint64_t stream_id, uint8_t *data, uint32_t len);
uint8_t ism_pulse_ingress_fin(ism_stream_context *stream);

#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
/* The caller supplies separate live storage and serializes each call. */
uint8_t ism_pulse_ingress_combined(ism_stream_context *stream, uint64_t stream_id,
  uint8_t *data, uint32_t capacity, uint32_t len, bool fin);
#endif

#endif

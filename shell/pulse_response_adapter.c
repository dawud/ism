#include "pulse_response_adapter.h"
#include "ism_pulse_response.h"
#include "pulse_response_ranges.h"

#if defined(ISM_USE_PULSE_WORKER) && ISM_USE_PULSE_WORKER
uint32_t ism_pulse_prepare_response(
  DNS_QUIC_StreamMapping_stream_context *stream,
  uint8_t *response, uint32_t length, uint8_t fin_code)
{
  if (ism_pulse_response_abi_version() != ISM_PULSE_RESPONSE_ABI_VERSION ||
      !ism_response_range_ok(stream, sizeof *stream) ||
      (uintptr_t)stream % _Alignof(DNS_QUIC_StreamMapping_stream_context) != 0 ||
      stream->sc_buf == NULL) return 0U;
  ism_pulse_response_descriptor d;
  if (!ism_pulse_response_prepare(response, length, length, stream->sc_id, fin_code, &d)) return 0U;
  return d.length;
}
#endif

uint32_t ism_pulse_prepare_doq_response(
  DNS_QUIC_StreamMapping_stream_context *stream,
  uint8_t *response, uint32_t length,
  uint8_t *destination, uint32_t capacity, uint8_t fin_code)
{
  if (ism_pulse_response_abi_version() != ISM_PULSE_RESPONSE_ABI_VERSION ||
      !ism_response_disjoint(stream, sizeof(*stream), destination, capacity) ||
      (uintptr_t)stream % _Alignof(DNS_QUIC_StreamMapping_stream_context) != 0 ||
      stream->sc_buf == NULL) return 0U;
  /* The public shell API exposes only the source length and destination
   * capacity. Borrow those prefixes; no candidate generated types cross here. */
  uint32_t framed = ism_pulse_response_frame(response, length, length,
                                            destination, capacity, capacity);
  if (framed == 0U) return 0U;
  /* The worker lane uses the Pulse descriptor without starting a send.
   * Earlier lanes retain the stable descriptor helper. */
#if defined(ISM_USE_PULSE_WORKER) && ISM_USE_PULSE_WORKER
  return ism_pulse_prepare_response(stream, destination, framed, fin_code);
#else
  return DNS_ShellResponseBoundary_prepare_response_send_for_stream(
    stream, destination, framed, fin_code);
#endif
}

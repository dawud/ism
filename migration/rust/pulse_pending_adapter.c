#include <stdlib.h>
#include "ism_pulse_ingress.h"
#include "DNS_Migration_PulseSend.h"
#include "pulse_phase_decode.h"
#include "pulse_phase_encode.h"

typedef struct {
  ism_pulse_phase phase;
  uint8_t applied;
} pending_result;

_Static_assert(sizeof(pending_result) == 16 && _Alignof(pending_result) == 4 &&
               offsetof(pending_result, applied) == 12, "Unexpected pending result layout");

extern pending_result ism_rust_pending_fragment(
  uint64_t reserved, uint64_t id, ism_pulse_phase phase,
  uint8_t *message, const uint8_t *input, uint32_t len, uint8_t fin);

extern __typeof__(DNS_Migration_PulseSend_ingress_while_pending) ism_rust_ingress_while_pending;
unsigned ism_rust_pending_calls;

// Only the experimental build of ism_pulse_send.c calls this function.
// The session checks all ranges and selects the first matching active context.
FStar_Pervasives_Native_option__DNS_QUIC_StreamModel_stream_phase
ism_rust_ingress_while_pending(
  DNS_Migration_PulseSend_send_state *slot,
  DNS_Migration_PulseMultiplexer_connection_context *connection,
  DNS_Migration_PulseStream_stream_context *target,
  uint8_t *message,
  DNS_Migration_PulseIngress_authenticated_stream_fragment fragment)
{
  FStar_Pervasives_Native_option__DNS_QUIC_StreamModel_stream_phase result =
    {.tag = FStar_Pervasives_Native_None};
  if (target->sc_id != fragment.msif_stream_id || target->sc_buf != message) return result;
  DNS_Migration_PulseSend_descriptor send = DNS_Migration_PulseSend_inspect_pending(slot, connection);
  ++ism_rust_pending_calls;
  pending_result next = ism_rust_pending_fragment(send.stream_id, target->sc_id,
    ism_pulse_encode_phase(target->sc_phase), message, fragment.msif_data,
    fragment.msif_len, fragment.msif_fin);
  if (!next.applied) return result;
  if (!ism_pulse_decode_phase(next.phase, &result.v)) abort();
  result.tag = FStar_Pervasives_Native_Some;
  target->sc_phase = result.v;
  return result;
}

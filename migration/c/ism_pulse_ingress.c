#include "ism_pulse_ingress.h"
#include "DNS_Migration_PulseIngress.h"
#include "pulse_phase_decode.h"

_Static_assert(sizeof(size_t) >= sizeof(uint32_t), "Ingress requires 32-bit size_t.");
_Static_assert(sizeof(uintptr_t) == sizeof(size_t), "Unexpected address width.");
_Static_assert(ISM_PULSE_STREAM_ABI_VERSION == 1U, "Unexpected phase ABI version.");
_Static_assert(sizeof(ism_pulse_phase) == 12 && offsetof(ism_pulse_phase, tag) == 8,
               "Unexpected phase ABI layout.");
_Static_assert(sizeof(ism_pulse_result) == 16 && offsetof(ism_pulse_result, code) == 12,
               "Unexpected result ABI layout.");

uint32_t ism_pulse_ingress_abi_version(void)
{
  return ISM_PULSE_INGRESS_ABI_VERSION;
}

static ism_pulse_result rejected(void)
{
  return (ism_pulse_result){ .phase = { .tag = ISM_PULSE_DONE }, .code = ISM_PULSE_CODE_DONE };
}

static ism_pulse_result encode(DNS_QUIC_StreamModel_stream_phase in)
{
  ism_pulse_result out = rejected();
  switch (in.tag) {
    case DNS_QUIC_StreamModel_ReadingLength:
      out.phase.tag = ISM_PULSE_LENGTH;
      out.code = 0U;
      break;
    case DNS_QUIC_StreamModel_ReadingLengthHigh:
      out.phase.tag = ISM_PULSE_LENGTH_HIGH;
      out.phase.high = in.case_ReadingLengthHigh;
      out.code = 0U;
      break;
    case DNS_QUIC_StreamModel_ReadingMessage:
      out.phase.tag = ISM_PULSE_BODY;
      out.phase.expected = in.case_ReadingMessage.expected;
      out.phase.current = in.case_ReadingMessage.current;
      out.code = 1U;
      break;
    case DNS_QUIC_StreamModel_AwaitingFin:
      out.phase.tag = ISM_PULSE_AWAITING_FIN;
      out.phase.expected = in.case_AwaitingFin;
      out.code = 4U;
      break;
    case DNS_QUIC_StreamModel_Processing:
      out.phase.tag = ISM_PULSE_PROCESSING;
      out.phase.expected = in.case_Processing;
      out.code = 2U;
      break;
    default:
      break;
  }
  return out;
}

static bool range_ok(const void *p, size_t n)
{
  return p != NULL && n <= UINTPTR_MAX - (uintptr_t)p;
}

static bool disjoint(const void *a, size_t an, const void *b, size_t bn)
{
  uintptr_t ap = (uintptr_t)a, bp = (uintptr_t)b;
  return range_ok(a, an) && range_ok(b, bn) && (ap + an <= bp || bp + bn <= ap);
}

ism_pulse_result ism_pulse_ingress_fragment(
  ism_pulse_phase phase, uint64_t context_id, uint64_t fragment_id,
  uint8_t *message, size_t message_capacity,
  uint8_t *input, size_t input_capacity, uint32_t len, uint8_t fin)
{
  DNS_QUIC_StreamModel_stream_phase decoded;
  if (context_id != fragment_id || fin > 1U || !ism_pulse_decode_phase(phase, &decoded) ||
      message_capacity < ISM_PULSE_MESSAGE_CAPACITY || !range_ok(message, message_capacity) ||
      len > input_capacity) return rejected();
  uint8_t empty = 0U;
  if (len == 0U) {
    input = &empty;
  } else if (!disjoint(message, message_capacity, input, input_capacity)) {
    return rejected();
  }
  /* The local context is separate from both caller arrays. */
  DNS_Migration_PulseStream_stream_context context = {
    .sc_id = context_id, .sc_phase = decoded, .sc_buf = message
  };
  DNS_Migration_PulseIngress_authenticated_stream_fragment fragment = {
    .msif_stream_id = fragment_id, .msif_data = input, .msif_len = len, .msif_fin = fin != 0U
  };
  return encode(DNS_Migration_PulseIngress_handle_authenticated_stream_fragment(&context, fragment));
}

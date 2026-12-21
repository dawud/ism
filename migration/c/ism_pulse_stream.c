#include "ism_pulse_stream.h"
#include "DNS_Migration_PulseStream.h"
#include "pulse_phase_decode.h"
#include "pulse_phase_encode.h"

#include <stdbool.h>

/* Reviewed Linux flat-address ABI. Each translation unit uses only its own
   compiler bundle's generated headers. The manifest also checks the C target. */
_Static_assert(sizeof(size_t) >= sizeof(uint32_t), "M3 requires at least 32-bit size_t");
_Static_assert(sizeof(ism_pulse_phase) == 12 && offsetof(ism_pulse_phase, tag) == 8,
               "unexpected neutral phase ABI");
_Static_assert(sizeof(ism_pulse_result) == 16 && offsetof(ism_pulse_result, code) == 12,
               "unexpected neutral result ABI");

uint32_t ism_pulse_stream_abi_version(void)
{
  return ISM_PULSE_STREAM_ABI_VERSION;
}

static ism_pulse_result rejected(void)
{
  return (ism_pulse_result){ .phase = { .tag = ISM_PULSE_DONE }, .code = ISM_PULSE_CODE_DONE };
}

static bool range_ok(const void *p, size_t n)
{
  return p != NULL && n <= UINTPTR_MAX - (uintptr_t)p;
}

static bool disjoint(const void *a, size_t an, const void *b, size_t bn)
{
  uintptr_t ap = (uintptr_t)a, bp = (uintptr_t)b;
  return range_ok(a, an) && range_ok(b, bn) &&
    (ap + an <= bp || bp + bn <= ap);
}

ism_pulse_result ism_pulse_stream_data(
  ism_pulse_phase phase, uint64_t stream_id,
  uint8_t *message, size_t message_capacity,
  uint8_t *input, size_t input_capacity, uint32_t len)
{
  DNS_QUIC_StreamModel_stream_phase decoded;
  if (!ism_pulse_decode_phase(phase, &decoded) || message_capacity < ISM_PULSE_MESSAGE_CAPACITY ||
      !range_ok(message, message_capacity) || len > input_capacity) return rejected();
  uint8_t empty = 0U;
  if (len == 0U) {
    input = &empty;
  } else if (!disjoint(message, message_capacity, input, input_capacity)) {
    return rejected();
  }
  /* This local reference is separate from both caller-owned byte arrays.
     The caller must still establish real liveness, truthful capacities and
     exclusive access: raw C cannot manufacture a proved Pulse ownership token. */
  DNS_Migration_PulseStream_stream_context context = {
    .sc_id = stream_id, .sc_phase = decoded, .sc_buf = message
  };
  uint8_t code = DNS_Migration_PulseStream_dispatch_authenticated_stream_data(&context, stream_id, input, len);
  return (ism_pulse_result){ .phase = ism_pulse_encode_phase(context.sc_phase), .code = code };
}

ism_pulse_result ism_pulse_stream_fin(
  ism_pulse_phase phase, uint64_t stream_id,
  uint8_t *message, size_t message_capacity)
{
  DNS_QUIC_StreamModel_stream_phase decoded;
  if (!ism_pulse_decode_phase(phase, &decoded) || message_capacity < 2U ||
      !range_ok(message, message_capacity)) return rejected();
  DNS_Migration_PulseStream_stream_context context = {
    .sc_id = stream_id, .sc_phase = decoded, .sc_buf = message
  };
  uint8_t code = DNS_Migration_PulseStream_dispatch_authenticated_stream_fin(&context);
  return (ism_pulse_result){ .phase = ism_pulse_encode_phase(context.sc_phase), .code = code };
}

#include "pulse_stream_adapter.h"
#include "ism_pulse_stream.h"
#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
#include "ism_pulse_ingress.h"
#include "pulse_response_ranges.h"
#endif

_Static_assert(ISM_SHELL_STREAM_BUFFER_SIZE == ISM_PULSE_MESSAGE_CAPACITY,
               "stream buffer capacity mismatch");
_Static_assert(sizeof(ism_pulse_phase) == 12 && offsetof(ism_pulse_phase, tag) == 8,
               "unexpected neutral phase ABI");
_Static_assert(sizeof(ism_pulse_result) == 16 && offsetof(ism_pulse_result, code) == 12,
               "unexpected neutral result ABI");

ism_pulse_phase ism_pulse_phase_to_wire(ism_stream_phase in)
{
  ism_pulse_phase out = { .tag = UINT8_MAX };
  switch (in.tag) {
    case ISM_STREAM_LENGTH:
      out.tag = ISM_PULSE_LENGTH;
      break;
    case ISM_STREAM_LENGTH_HIGH:
      out.tag = ISM_PULSE_LENGTH_HIGH;
      out.high = in.case_ReadingLengthHigh;
      break;
    case ISM_STREAM_BODY:
      out.tag = ISM_PULSE_BODY;
      out.expected = in.case_ReadingMessage.fst;
      out.current = in.case_ReadingMessage.snd;
      break;
    case ISM_STREAM_AWAITING_FIN:
      out.tag = ISM_PULSE_AWAITING_FIN;
      out.expected = in.case_AwaitingFin;
      break;
    case ISM_STREAM_PROCESSING:
      out.tag = ISM_PULSE_PROCESSING;
      out.expected = in.case_Processing;
      break;
    case ISM_STREAM_DONE:
      out.tag = ISM_PULSE_DONE;
      break;
    default:
      break;
  }
  return out;
}

ism_stream_phase ism_pulse_phase_from_wire(ism_pulse_phase in)
{
  ism_stream_phase out = { .tag = ISM_STREAM_DONE };
  switch (in.tag) {
    case ISM_PULSE_LENGTH:
      out.tag = ISM_STREAM_LENGTH;
      break;
    case ISM_PULSE_LENGTH_HIGH:
      out.tag = ISM_STREAM_LENGTH_HIGH;
      out.case_ReadingLengthHigh = in.high;
      break;
    case ISM_PULSE_BODY:
      out.tag = ISM_STREAM_BODY;
      out.case_ReadingMessage.fst = in.expected;
      out.case_ReadingMessage.snd = in.current;
      break;
    case ISM_PULSE_AWAITING_FIN:
      out.tag = ISM_STREAM_AWAITING_FIN;
      out.case_AwaitingFin = in.expected;
      break;
    case ISM_PULSE_PROCESSING:
      out.tag = ISM_STREAM_PROCESSING;
      out.case_Processing = in.expected;
      break;
    default:
      break;
  }
  return out;
}

static uint8_t reject(ism_stream_context *stream)
{
  if (stream != NULL)
    stream->sc_phase = (ism_stream_phase){ .tag = ISM_STREAM_DONE };
  return 3U;
}

uint8_t ism_pulse_ingress_data(ism_stream_context *stream,
                             uint64_t stream_id, uint8_t *data, uint32_t len)
{
#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
  return ism_pulse_ingress_combined(stream, stream_id, data, len, len, false);
#else
  if (stream == NULL || stream->sc_id != stream_id ||
      ism_pulse_stream_abi_version() != ISM_PULSE_STREAM_ABI_VERSION) return reject(stream);
  ism_pulse_result result = ism_pulse_stream_data(ism_pulse_phase_to_wire(stream->sc_phase), stream_id,
    stream->sc_buf, ISM_SHELL_STREAM_BUFFER_SIZE, data, len, len);
  stream->sc_phase = ism_pulse_phase_from_wire(result.phase);
  return result.code;
#endif
}

uint8_t ism_pulse_ingress_fin(ism_stream_context *stream)
{
#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
  return stream == NULL ? 3U : ism_pulse_ingress_combined(stream, stream->sc_id, NULL, 0, 0, true);
#else
  if (stream == NULL || ism_pulse_stream_abi_version() != ISM_PULSE_STREAM_ABI_VERSION)
    return reject(stream);
  ism_pulse_result result = ism_pulse_stream_fin(ism_pulse_phase_to_wire(stream->sc_phase), stream->sc_id,
    stream->sc_buf, ISM_SHELL_STREAM_BUFFER_SIZE);
  stream->sc_phase = ism_pulse_phase_from_wire(result.phase);
  return result.code;
#endif
}

#if defined(ISM_USE_PULSE_INGRESS) && ISM_USE_PULSE_INGRESS
uint8_t ism_pulse_ingress_combined(ism_stream_context *stream, uint64_t stream_id,
  uint8_t *data, uint32_t capacity, uint32_t len, bool fin)
{
  if (stream == NULL || (len != 0 && !ism_response_disjoint(stream, sizeof *stream, data, capacity)))
    return 3U;
  if (ism_pulse_ingress_abi_version() != ISM_PULSE_INGRESS_ABI_VERSION) return reject(stream);
  /* Keep the earlier FIN rejection for an inconsistent body state. */
  if (fin && len == 0 && stream->sc_phase.tag == ISM_STREAM_BODY &&
      stream->sc_phase.case_ReadingMessage.fst == stream->sc_phase.case_ReadingMessage.snd)
    return reject(stream);
  ism_pulse_result result = ism_pulse_ingress_fragment(ism_pulse_phase_to_wire(stream->sc_phase),
    stream->sc_id, stream_id, stream->sc_buf, ISM_SHELL_STREAM_BUFFER_SIZE, data, capacity, len, fin);
  stream->sc_phase = ism_pulse_phase_from_wire(result.phase);
  return result.code;
}
#endif

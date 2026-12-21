#ifndef ISM_PULSE_PHASE_ENCODE_H
#define ISM_PULSE_PHASE_ENCODE_H

/* Use the named constructors from this compiler bundle. */
#include "ism_pulse_stream.h"

static inline ism_pulse_phase ism_pulse_encode_phase(DNS_QUIC_StreamModel_stream_phase phase)
{
  ism_pulse_phase out = {.tag = ISM_PULSE_DONE};
  switch (phase.tag) {
    case DNS_QUIC_StreamModel_ReadingLength:
      out.tag = ISM_PULSE_LENGTH;
      break;
    case DNS_QUIC_StreamModel_ReadingLengthHigh:
      out.tag = ISM_PULSE_LENGTH_HIGH;
      out.high = phase.case_ReadingLengthHigh;
      break;
    case DNS_QUIC_StreamModel_ReadingMessage:
      out.tag = ISM_PULSE_BODY;
      out.expected = phase.case_ReadingMessage.expected;
      out.current = phase.case_ReadingMessage.current;
      break;
    case DNS_QUIC_StreamModel_AwaitingFin:
      out.tag = ISM_PULSE_AWAITING_FIN;
      out.expected = phase.case_AwaitingFin;
      break;
    case DNS_QUIC_StreamModel_Processing:
      out.tag = ISM_PULSE_PROCESSING;
      out.expected = phase.case_Processing;
      break;
    default:
      break;
  }
  return out;
}

#endif

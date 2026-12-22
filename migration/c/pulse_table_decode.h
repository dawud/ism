#ifndef ISM_PULSE_TABLE_DECODE_H
#define ISM_PULSE_TABLE_DECODE_H

#include "ism_pulse_table.h"
#include "pulse_phase_decode.h"
#include "pulse_response_ranges.h"

static inline bool ism_pulse_decode_table(const ism_pulse_table *wire,
  DNS_Migration_PulseStream_stream_context *contexts,
  DNS_Migration_PulseStream_stream_context **order)
{
  if (!ism_response_range_ok(wire, sizeof *wire) ||
      (uintptr_t)wire % _Alignof(ism_pulse_table) != 0) return false;
  if (wire->count > wire->capacity || wire->capacity > ISM_PULSE_TABLE_SLOTS)
    return false;

  for (uint32_t i = 0; i < ISM_PULSE_TABLE_SLOTS; ++i) {
    const ism_pulse_table_slot *slot = &wire->slots[i];
    if (wire->order[i] >= ISM_PULSE_TABLE_SLOTS ||
        slot->message_capacity < ISM_PULSE_MESSAGE_CAPACITY ||
        !ism_response_disjoint(wire, sizeof *wire, slot->message, slot->message_capacity) ||
        !ism_pulse_decode_phase(slot->phase, &contexts[i].sc_phase))
      return false;
    for (uint32_t j = 0; j < i; ++j) {
      if (wire->order[i] == wire->order[j] ||
          !ism_response_disjoint(slot->message, slot->message_capacity,
                                 wire->slots[j].message, wire->slots[j].message_capacity))
        return false;
    }
    contexts[i].sc_id = slot->id;
    contexts[i].sc_buf = slot->message;
    order[i] = &contexts[wire->order[i]];
  }
  return true;
}

#endif

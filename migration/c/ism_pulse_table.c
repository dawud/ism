#include "ism_pulse_table.h"
#include "DNS_Migration_PulseMultiplexer.h"
#include "pulse_table_decode.h"

uint32_t ism_pulse_table_abi_version(void) { return ISM_PULSE_TABLE_ABI_VERSION; }

uint32_t ism_pulse_table_apply(ism_pulse_table *wire, uint32_t operation, uint64_t id)
{
  DNS_Migration_PulseStream_stream_context contexts[ISM_PULSE_TABLE_SLOTS];
  DNS_Migration_PulseStream_stream_context *order[ISM_PULSE_TABLE_SLOTS];
  if (operation > ISM_PULSE_TABLE_DISPATCH_CLOSE || !ism_pulse_decode_table(wire, contexts, order))
    return ISM_PULSE_TABLE_INVALID;
  /* Genuine separate local references and pointer array, not casts of stable
   * contexts. Message pointers are framed and never dereferenced by this port. */
  DNS_Migration_PulseMultiplexer_connection_context conn = {
    .cc_active = order, .cc_num = wire->count, .cc_capacity = wire->capacity
  };
  if (operation == ISM_PULSE_TABLE_FIND)
    return DNS_Migration_PulseMultiplexer_find_stream(&conn, id);
  if (operation == ISM_PULSE_TABLE_ALLOCATE) {
    uint32_t result = DNS_Migration_PulseMultiplexer_allocate_stream(&conn, id);
    if (result < wire->capacity) {
      uint32_t physical = wire->order[result];
      wire->slots[physical].id = contexts[physical].sc_id;
      wire->slots[physical].phase = (ism_pulse_phase){.tag = ISM_PULSE_LENGTH};
      wire->count = conn.cc_num;
    }
    return result;
  }
  uint32_t result = operation == ISM_PULSE_TABLE_DISPATCH_CLOSE
    ? DNS_Migration_PulseMultiplexer_dispatch_close(&conn, id)
    : DNS_Migration_PulseMultiplexer_close_stream(&conn, id);
  if (conn.cc_num != wire->count) {
    for (uint32_t i = 0; i < ISM_PULSE_TABLE_SLOTS; ++i)
      wire->order[i] = (uint32_t)(order[i] - contexts);
    wire->count = conn.cc_num;
  }
  return result;
}

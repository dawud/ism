#ifndef ISM_PULSE_WORKER_TABLE_H
#define ISM_PULSE_WORKER_TABLE_H

#include "ism_pulse_worker.h"

static ism_pulse_table worker_table(uint8_t buffers[][ISM_PULSE_MESSAGE_CAPACITY], uint32_t length)
{
  ism_pulse_table table = {.count = 1, .capacity = ISM_PULSE_TABLE_SLOTS};
  for (uint32_t i = 0; i < ISM_PULSE_TABLE_SLOTS; ++i) {
    table.order[i] = i;
    table.slots[i] = (ism_pulse_table_slot){
      .id = 4, .phase = {.tag = ISM_PULSE_PROCESSING, .expected = length},
      .message = buffers[i], .message_capacity = ISM_PULSE_MESSAGE_CAPACITY
    };
  }
  return table;
}

#endif

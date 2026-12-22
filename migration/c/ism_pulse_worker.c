#include "ism_pulse_worker.h"
#include "ism_pulse_worker_validator.h"
#include "pulse_response_ranges.h"
#include "DNS_Migration_PulseWorkerReady.h"
#include "pulse_table_decode.h"
#include "DNS_Migration_PulseWorkerMinimal.h"

uint32_t ism_pulse_worker_abi_version(void)
{
  return ISM_PULSE_WORKER_ABI_VERSION;
}

static uint8_t unavailable(uint8_t *request, uint32_t length)
{
  (void)request;
  (void)length;
  return ISM_PULSE_PARSE_UNAVAILABLE;
}

uint32_t ism_pulse_worker_dispatch(
  const ism_pulse_table *table, uint64_t id, uint8_t mode, ism_pulse_worker_parser parse,
  uint8_t *destination, size_t destination_capacity, uint32_t capacity)
{
  DNS_Migration_PulseStream_stream_context contexts[ISM_PULSE_TABLE_SLOTS];
  DNS_Migration_PulseStream_stream_context *order[ISM_PULSE_TABLE_SLOTS];
  if (capacity > destination_capacity ||
      !ism_response_disjoint(table, sizeof *table, destination, destination_capacity) ||
      !ism_pulse_decode_table(table, contexts, order)) return 0;
  for (uint32_t i = 0; i < ISM_PULSE_TABLE_SLOTS; ++i) {
    const ism_pulse_table_slot *slot = &table->slots[i];
    if (!ism_response_disjoint(slot->message, slot->message_capacity,
                               destination, destination_capacity)) return 0;
  }
  DNS_Migration_PulseMultiplexer_connection_context conn = {
    .cc_active = order, .cc_num = table->count, .cc_capacity = table->capacity
  };
  return DNS_Migration_PulseWorkerReady_dispatch(ism_pulse_worker_validate_question,
    parse ? parse : unavailable, mode, &conn, id, destination, capacity);
}

typedef uint32_t (*worker_builder)(uint8_t *, uint8_t *, uint32_t, uint32_t);

static uint32_t prepare(
  worker_builder build,
  uint8_t *request, size_t request_capacity, uint32_t request_len,
  uint8_t *destination, size_t destination_capacity, uint32_t capacity)
{
  if (request_len > request_capacity || capacity > destination_capacity) return 0U;
  uint8_t empty_request = 0U, empty_destination = 0U;
  if (request_capacity == 0) request = &empty_request;
  if (destination_capacity == 0) destination = &empty_destination;
  if (!ism_response_disjoint(request, request_capacity, destination, destination_capacity))
    return 0U;
  return build(request, destination, request_len, capacity);
}

static uint32_t prepare_question(uint8_t *request, uint8_t *destination,
                                 uint32_t request_len, uint32_t capacity)
{
  return DNS_Migration_PulseWorkerQuestion_prepare_validated_response(
    ism_pulse_worker_validate_question, request, destination, request_len, capacity);
}

uint32_t ism_pulse_worker_prepare(
  uint8_t *request, size_t request_capacity, uint32_t request_len,
  uint8_t *destination, size_t destination_capacity, uint32_t capacity)
{
  return prepare(prepare_question, request, request_capacity, request_len,
                 destination, destination_capacity, capacity);
}

uint32_t ism_pulse_worker_prepare_error(
  uint8_t *request, size_t request_capacity, uint32_t request_len,
  uint8_t *destination, size_t destination_capacity, uint32_t capacity)
{
  return prepare(DNS_Migration_PulseWorkerMinimal_prepare_error_response,
    request, request_capacity, request_len, destination, destination_capacity, capacity);
}

uint32_t ism_pulse_worker_prepare_empty_noerror(
  uint8_t *request, size_t request_capacity, uint32_t request_len,
  uint8_t *destination, size_t destination_capacity, uint32_t capacity)
{
  return prepare(DNS_Migration_PulseWorkerMinimal_prepare_empty_noerror_response,
    request, request_capacity, request_len, destination, destination_capacity, capacity);
}

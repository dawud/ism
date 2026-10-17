#include "ism_pulse_worker.h"
#include "ism_pulse_worker_validator.h"
#include "pulse_response_ranges.h"
#include "DNS_Migration_PulseWorkerQuestion.h"

uint32_t ism_pulse_worker_abi_version(void)
{
  return ISM_PULSE_WORKER_ABI_VERSION;
}

uint32_t ism_pulse_worker_prepare(
  uint8_t *request, size_t request_capacity, uint32_t request_len,
  uint8_t *destination, size_t destination_capacity, uint32_t capacity)
{
  if (request_len > request_capacity || capacity > destination_capacity) return 0U;
  uint8_t empty_request = 0U, empty_destination = 0U;
  if (request_capacity == 0) request = &empty_request;
  if (destination_capacity == 0) destination = &empty_destination;
  if (!ism_response_disjoint(request, request_capacity, destination, destination_capacity))
    return 0U;
  return DNS_Migration_PulseWorkerQuestion_prepare_validated_response(
    ism_pulse_worker_validate_question, request, destination, request_len, capacity);
}

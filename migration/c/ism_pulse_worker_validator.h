#ifndef ISM_PULSE_WORKER_VALIDATOR_H
#define ISM_PULSE_WORKER_VALIDATOR_H

#include <stdint.h>

/* The callback receives a bounded question window in the request.
 * It must preserve request bytes and all unrelated storage.
 * The name length is between 1 and 255. The offset is 12.
 * The window length is the name length plus four.
 * A nonzero callback result means acceptance.
 * The callback contract does not establish DNS validity.
 * The stable build supplies the actual EverParse bridge.
 * Candidate smoke tests supply a test callback.
 */
uint8_t ism_pulse_worker_validate_question(
  uint8_t *request, uint32_t qname_length, uint32_t offset, uint32_t length);

#endif

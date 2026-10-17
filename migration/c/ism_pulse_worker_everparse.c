#include "ism_pulse_worker_validator.h"
#include "DNSProtocolWrapper.h"

uint8_t ism_pulse_worker_validate_question(
  uint8_t *request, uint32_t qname_length, uint32_t offset, uint32_t length)
{
  return DnsprotocolCheckDnsUncompressedQuestion(qname_length, request + offset, length)
    ? UINT8_C(1) : UINT8_C(0);
}

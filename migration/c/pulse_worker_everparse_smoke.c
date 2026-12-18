#include "ism_pulse_worker.h"
#include "ism_pulse_worker_validator.h"
#include "pulse_worker_cases.h"
#include "DNS_ShellBoundary.h"
#include "DNSProtocolWrapper.h"

static uint8_t *expected_request;
static uint32_t expected_name, calls;
static unsigned comparisons, errors;

BOOLEAN __real_DnsprotocolCheckDnsUncompressedQuestion(uint32_t, uint8_t *, uint32_t);

BOOLEAN __wrap_DnsprotocolCheckDnsUncompressedQuestion(
  uint32_t name_length, uint8_t *question_bytes, uint32_t length)
{
  CHECK(question_bytes == expected_request + 12);
  CHECK(name_length == expected_name && length == name_length + 4);
  ++calls;
  return __real_DnsprotocolCheckDnsUncompressedQuestion(name_length, question_bytes, length);
}

void __real_DNSProtocolEverParseError(const char *, const char *, const char *);

void __wrap_DNSProtocolEverParseError(const char *structure, const char *field, const char *reason)
{
  ++errors;
  __real_DNSProtocolEverParseError(structure, field, reason);
}

static void compare(uint8_t *request, uint32_t length, uint32_t capacity)
{
  uint8_t output[WORKER_STORAGE + 2], baseline[WORKER_STORAGE + 2];
  uint8_t expected[WORKER_STORAGE + 2], saved[WORKER_STORAGE];
  memcpy(saved, request, sizeof saved);
  memset(output, 0xa5, sizeof output);
  memcpy(baseline, output, sizeof output);
  memcpy(expected, output, sizeof output);
  DNS_QUIC_StreamMapping_stream_context context = {
    .sc_id = 0, .sc_phase = {.tag = DNS_QUIC_StreamMapping_Processing, .case_Processing = length},
    .sc_buf = request
  };
  DNS_QUIC_StreamMapping_stream_context *slots[] = {&context};
  DNS_QUIC_Multiplexer_connection_context connection = {.cc_active = slots, .cc_num = 1, .cc_capacity = 1};
  uint8_t saved_context[sizeof context], saved_connection[sizeof connection];
  memcpy(saved_context, &context, sizeof context);
  memcpy(saved_connection, &connection, sizeof connection);
  expected_request = request;
  expected_name = eligible_name(request, length);
  calls = 0;
  uint32_t want = expected_response(request, length, capacity, expected_name != 0, expected + 1);
  uint32_t old = DNS_ShellBoundary_process_ready_stream_for_validated_minimal_response(
    &connection, baseline + 1, capacity, 0);
  CHECK(memcmp(request, saved, sizeof saved) == 0);
  CHECK(calls == (expected_name != 0));
  uint32_t now = ism_pulse_worker_prepare(request, sizeof saved, length,
    output + 1, WORKER_STORAGE, capacity);
  CHECK(calls == 2U * (expected_name != 0));
  CHECK(old == want && now == want);
  CHECK(memcmp(request, saved, sizeof saved) == 0);
  CHECK(memcmp(output, expected, sizeof output) == 0);
  CHECK(memcmp(baseline, expected, sizeof baseline) == 0);
  CHECK(memcmp(&context, saved_context, sizeof context) == 0);
  CHECK(memcmp(&connection, saved_connection, sizeof connection) == 0 && slots[0] == &context);
  ++comparisons;
}

static void bridge_rejection(void)
{
  uint8_t request[WORKER_STORAGE], saved[WORKER_STORAGE];
  question(request, 3);
  expected_request = request;
  expected_name = 3;
  calls = 0;
  CHECK(ism_pulse_worker_validate_question(request, 3, 12, 7) == 1);
  request[14] = 1;
  memcpy(saved, request, sizeof saved);
  unsigned before = errors;
  CHECK(ism_pulse_worker_validate_question(request, 3, 12, 7) == 0);
  CHECK(errors > before && calls == 2);
  CHECK(memcmp(request, saved, sizeof saved) == 0);
  request[14] = 0;
  request[12] = 0xc0;
  memcpy(saved, request, sizeof saved);
  CHECK(ism_pulse_worker_validate_question(request, 3, 12, 7) == 0);
  CHECK(memcmp(request, saved, sizeof saved) == 0);
}

int main(void)
{
  CHECK(ism_pulse_worker_abi_version() == ISM_PULSE_WORKER_ABI_VERSION);
  corpus(compare);
  bridge_rejection();
  printf("Pulse and stable worker results match. %u comparisons.\n", comparisons);
  puts("The real EverParse bridge preserves the request.");
  return 0;
}

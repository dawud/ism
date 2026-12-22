#include "ism_pulse_worker.h"
#include "ism_pulse_worker_validator.h"
#include "pulse_worker_cases.h"
#include "pulse_worker_table.h"
#ifdef ISM_WORKER_DIRECT_TEST
#include "DNS_Migration_PulseWorkerQuestion.h"
#include "DNS_Migration_PulseWorkerMinimal.h"
#endif

static uint8_t result_code;
static uint8_t *expected_request;
static uint32_t expected_name, calls;
static unsigned comparisons;

uint8_t ism_pulse_worker_validate_question(
  uint8_t *request, uint32_t name_length, uint32_t offset, uint32_t length)
{
  CHECK(request == expected_request);
  CHECK(name_length == expected_name && name_length > 0 && name_length <= 255);
  CHECK(offset == 12 && length == name_length + 4);
  ++calls;
  return result_code;
}

static void compare(uint8_t *request, uint32_t length, uint32_t capacity)
{
  uint8_t output[WORKER_STORAGE + 2], expected[WORKER_STORAGE + 2], saved[WORKER_STORAGE];
  memcpy(saved, request, sizeof saved);
  for (unsigned mode = 0; mode < 3; ++mode) {
    memset(output, 0xa5, sizeof output);
    memcpy(expected, output, sizeof output);
    expected_request = request;
    expected_name = eligible_name(request, length);
    calls = 0;
    uint32_t want = mode == 0 ? expected_response(request, length, capacity,
      expected_name != 0 && result_code != 0, expected + 1) :
      expected_header(request, length, capacity, mode == 1, expected + 1);
#ifdef ISM_WORKER_DIRECT_TEST
    uint32_t got = mode == 0 ? DNS_Migration_PulseWorkerQuestion_prepare_validated_response(
      ism_pulse_worker_validate_question, request, output + 1, length, capacity) :
      mode == 1 ? DNS_Migration_PulseWorkerMinimal_prepare_error_response(request, output + 1, length, capacity) :
      DNS_Migration_PulseWorkerMinimal_prepare_empty_noerror_response(request, output + 1, length, capacity);
#else
    uint32_t (*build[])(uint8_t *, size_t, uint32_t, uint8_t *, size_t, uint32_t) = {
      ism_pulse_worker_prepare, ism_pulse_worker_prepare_error, ism_pulse_worker_prepare_empty_noerror};
    uint32_t got = build[mode](request, WORKER_STORAGE, length, output + 1, WORKER_STORAGE, capacity);
#endif
    CHECK(got == want && calls == (unsigned)(mode == 0 && expected_name != 0));
    CHECK(memcmp(output, expected, sizeof output) == 0);
    CHECK(memcmp(request, saved, sizeof saved) == 0);
    ++comparisons;
  }
}

static void descriptors(void)
{
  uint8_t storage[WORKER_STORAGE * 2], saved[sizeof storage];
  question(storage, 1);
  memset(storage + WORKER_STORAGE, 0xa5, WORKER_STORAGE);
  memcpy(saved, storage, sizeof saved);
  calls = 0;
  uint32_t (*build[])(uint8_t *, size_t, uint32_t, uint8_t *, size_t, uint32_t) = {
    ism_pulse_worker_prepare, ism_pulse_worker_prepare_error, ism_pulse_worker_prepare_empty_noerror};
  for (unsigned mode = 0; mode < 3; ++mode) {
#define REJECT(p, pn, n, q, qn, c) do { \
    CHECK(build[mode](p, pn, n, q, qn, c) == 0); \
    CHECK(calls == 0 && memcmp(storage, saved, sizeof saved) == 0); } while (0)
    REJECT(NULL, 17, 17, storage, WORKER_STORAGE, 17);
    REJECT(storage, 17, 18, storage + WORKER_STORAGE, WORKER_STORAGE, 17);
    REJECT(storage, 17, UINT32_MAX, storage + WORKER_STORAGE, WORKER_STORAGE, 17);
    REJECT(storage, 17, 17, NULL, 17, 17);
    REJECT(storage, 17, 17, storage + WORKER_STORAGE, 16, 17);
    REJECT(storage, 17, 17, storage + WORKER_STORAGE, WORKER_STORAGE, UINT32_MAX);
    REJECT(storage, 17, 17, storage, 17, 17);
    REJECT(storage, 17, 17, storage + 1, 17, 17);
    REJECT(storage + 1, 17, 17, storage, 17, 17);
    REJECT(storage, WORKER_STORAGE + 1, 17, storage + WORKER_STORAGE, 17, 17);
    REJECT((uint8_t *)(UINTPTR_MAX - 3), 17, 17, storage, 17, 17);
    REJECT(storage, 17, 17, (uint8_t *)(UINTPTR_MAX - 3), 17, 17);
    REJECT(NULL, 0, 0, NULL, 0, 0);
    REJECT(NULL, 0, 0, storage, WORKER_STORAGE, WORKER_STORAGE);
#undef REJECT
  }
  expected_request = storage;
  expected_name = 1;
  CHECK(ism_pulse_worker_prepare(storage, 17, 17, NULL, 0, 0) == 0);
  CHECK(calls == 1 && memcmp(storage, saved, sizeof saved) == 0);
  result_code = 1;
  CHECK(ism_pulse_worker_prepare(storage, 17, 17, storage + 17, 17, 17) == 17);
}

static unsigned parses;
static uint8_t parser_code;

static uint8_t parse(uint8_t *request, uint32_t length)
{
  CHECK(request == expected_request && length == 17);
  ++parses;
  return parser_code;
}

static void dispatch_cases(void)
{
  static uint8_t buffers[ISM_PULSE_TABLE_SLOTS][ISM_PULSE_MESSAGE_CAPACITY];
  static uint8_t original[sizeof buffers];
  uint8_t out[32], expected[32];
  ism_pulse_table table = worker_table(buffers, 17);
  table.order[0] = 2;
  table.order[2] = 0;
  expected_request = buffers[2];
  expected_name = 1;
  question(expected_request, 1);
  result_code = 1;
  memcpy(original, buffers, sizeof buffers);
  for (unsigned mode = 0; mode <= UINT8_MAX; ++mode) {
    for (unsigned tag = 0; tag <= ISM_PULSE_DONE; ++tag) {
      table.slots[2].phase.tag = (uint8_t)tag;
      ism_pulse_table saved;
      memcpy(&saved, &table, sizeof saved);
      memset(out, 0xa5, sizeof out);
      memcpy(expected, out, sizeof expected);
      int ready = tag == ISM_PULSE_PROCESSING;
      uint32_t want = 0;
      if (ready && mode <= 3)
        want = mode == 0 || mode == 3 ? expected_response(expected_request, 17, 17, 1, expected) :
          expected_header(expected_request, 17, 17, mode == 1, expected);
      calls = parses = 0;
      parser_code = ISM_PULSE_PARSE_ACCEPT;
      CHECK(ism_pulse_worker_dispatch(&table, 4, mode, parse, out, sizeof out, 17) == want);
      CHECK(calls == (unsigned)(ready && (mode == 0 || mode == 3)));
      CHECK(parses == (unsigned)(ready && mode == 3));
      CHECK(!memcmp(out, expected, sizeof out) && !memcmp(&table, &saved, sizeof table));
    }
  }
  table.slots[2].phase.tag = ISM_PULSE_PROCESSING;
  for (unsigned code = 0; code <= UINT8_MAX; ++code) {
    parser_code = (uint8_t)code;
    calls = parses = 0;
    memset(out, 0xa5, sizeof out);
    memcpy(expected, out, sizeof expected);
    uint32_t want = code == 1 ? expected_response(expected_request, 17, 17, 1, expected) :
      code == 2 ? expected_header(expected_request, 17, 17, 1, expected) : 0;
    CHECK(ism_pulse_worker_dispatch(&table, 4, ISM_PULSE_WORKER_PARSED, parse, out, sizeof out, 17) == want);
    CHECK(parses == 1 && calls == (unsigned)(code == 1) && !memcmp(out, expected, sizeof out));
  }
  calls = parses = 0;
  memset(out, 0xa5, sizeof out);
  memcpy(expected, out, sizeof expected);
  CHECK(!ism_pulse_worker_dispatch(&table, 4, ISM_PULSE_WORKER_PARSED, NULL, out, sizeof out, 17));
#define REJECT(t, d, size, cap) do { \
    CHECK(!ism_pulse_worker_dispatch(t, 4, ISM_PULSE_WORKER_PARSED, parse, d, size, cap)); \
    CHECK(!calls && !parses && !memcmp(out, expected, sizeof out)); } while (0)
  REJECT(NULL, out, sizeof out, 17);
  REJECT((const ism_pulse_table *)((uint8_t *)&table + 1), out, sizeof out, 17);
  REJECT(&table, NULL, 0, 0);
  REJECT(&table, out, sizeof out, sizeof out + 1);
  REJECT(&table, (uint8_t *)(UINTPTR_MAX - 1), 17, 17);
  REJECT(&table, (uint8_t *)&table, 17, 17);
  for (unsigned i = 0; i < ISM_PULSE_TABLE_SLOTS; ++i)
    REJECT(&table, buffers[i], 17, 17);
  table.slots[1].message_capacity--;
  REJECT(&table, out, sizeof out, 17);
  table.slots[1].message_capacity++;
  table.slots[1].message = expected_request;
  REJECT(&table, out, sizeof out, 17);
  table.slots[1].message = buffers[1];
  table.order[1] = 2;
  REJECT(&table, out, sizeof out, 17);
  table.order[1] = 1;
  table.slots[2].phase.expected = 65536;
  REJECT(&table, out, sizeof out, 17);
  table.slots[2].phase.expected = 17;
  table.slots[2].phase.tag = UINT8_MAX;
  REJECT(&table, out, sizeof out, 17);
  table.slots[2].phase.tag = ISM_PULSE_DONE;
  table.count = 2;
  REJECT(&table, out, sizeof out, 17);
  table.count = 0;
  REJECT(&table, out, sizeof out, 17);
#undef REJECT
  CHECK(!memcmp(buffers, original, sizeof buffers));
}

int main(void)
{
  CHECK(ism_pulse_worker_abi_version() == ISM_PULSE_WORKER_ABI_VERSION);
  const uint8_t codes[] = {0, 1, 0xff};
  for (unsigned i = 0; i < sizeof codes; ++i) {
    result_code = codes[i];
    corpus(compare);
  }
  descriptors();
  dispatch_cases();
  printf("Pulse worker tests passed. %u comparisons.\n", comparisons);
  return 0;
}

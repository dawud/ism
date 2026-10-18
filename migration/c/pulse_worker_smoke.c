#include "ism_pulse_worker.h"
#include "ism_pulse_worker_validator.h"
#include "pulse_worker_cases.h"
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

int main(void)
{
  CHECK(ism_pulse_worker_abi_version() == ISM_PULSE_WORKER_ABI_VERSION);
  const uint8_t codes[] = {0, 1, 0xff};
  for (unsigned i = 0; i < sizeof codes; ++i) {
    result_code = codes[i];
    corpus(compare);
  }
  descriptors();
  printf("Pulse worker tests passed. %u comparisons.\n", comparisons);
  return 0;
}

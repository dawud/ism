#include "ism_shell.h"
#include "pulse_worker_adapter.h"
#include "ism_pulse_worker.h"
#include "pulse_worker_cases.h"

void legacy_ism_shell_connection_init(ism_shell_connection *);
ism_stream_context *legacy_ism_shell_open_stream(ism_shell_connection *, uint64_t);
uint8_t legacy_ism_shell_dispatch_stream_reset(ism_shell_connection *, uint64_t);
uint32_t legacy_ism_shell_process_ready_stream(ism_shell_connection *, uint64_t, uint8_t *, uint32_t);
uint32_t legacy_ism_shell_dispatch_ready_stream(ism_shell_connection *, uint64_t, uint8_t *, uint32_t);
uint32_t legacy_ism_shell_process_ready_stream_empty_response(ism_shell_connection *, uint64_t, uint8_t *, uint32_t);
uint32_t legacy_ism_shell_dispatch_ready_stream_empty_response(ism_shell_connection *, uint64_t, uint8_t *, uint32_t);
uint32_t legacy_ism_shell_process_ready_stream_validated_minimal_response(
  ism_shell_connection *, uint64_t, uint8_t *, uint32_t);
uint32_t legacy_ism_shell_dispatch_ready_stream_validated_minimal_response(
  ism_shell_connection *, uint64_t, uint8_t *, uint32_t);
uint32_t __real_ism_pulse_worker_prepare(uint8_t *, size_t, uint32_t, uint8_t *, size_t, uint32_t);
uint32_t __real_ism_pulse_worker_prepare_error(uint8_t *, size_t, uint32_t, uint8_t *, size_t, uint32_t);
uint32_t __real_ism_pulse_worker_prepare_empty_noerror(uint8_t *, size_t, uint32_t, uint8_t *, size_t, uint32_t);
uint8_t __real_ism_pulse_worker_validate_question(uint8_t *, uint32_t, uint32_t, uint32_t);
uint32_t __real_ism_pulse_worker_abi_version(void);

typedef uint32_t (*operation)(ism_shell_connection *, uint64_t, uint8_t *, uint32_t);
static operation old_ops[] = {legacy_ism_shell_process_ready_stream_validated_minimal_response,
  legacy_ism_shell_dispatch_ready_stream_validated_minimal_response,
  legacy_ism_shell_process_ready_stream, legacy_ism_shell_dispatch_ready_stream,
  legacy_ism_shell_process_ready_stream_empty_response, legacy_ism_shell_dispatch_ready_stream_empty_response};
static operation new_ops[] = {ism_shell_process_ready_stream_validated_minimal_response,
  ism_shell_dispatch_ready_stream_validated_minimal_response,
  ism_shell_process_ready_stream, ism_shell_dispatch_ready_stream,
  ism_shell_process_ready_stream_empty_response, ism_shell_dispatch_ready_stream_empty_response};

static ism_shell_connection baseline, candidate, saved_baseline, saved_candidate;
static uint8_t output[WORKER_STORAGE + 2], old_output[WORKER_STORAGE + 2];
static uint8_t expected[WORKER_STORAGE + 2];
static uint8_t *wanted_request;
static uint32_t wanted_length, wanted_capacity, calls;
static unsigned wanted_mode, validator_calls;
static unsigned comparisons;
static bool wrong_version;

uint32_t __wrap_ism_pulse_worker_abi_version(void)
{
  return __real_ism_pulse_worker_abi_version() + (wrong_version ? 1 : 0);
}

static void observe(unsigned mode, uint8_t *request, size_t request_capacity,
  uint32_t length, uint8_t *destination, size_t destination_capacity, uint32_t capacity)
{
  CHECK(mode == wanted_mode);
  CHECK(request == wanted_request && request_capacity == ISM_SHELL_STREAM_BUFFER_SIZE);
  CHECK(length == wanted_length && capacity == wanted_capacity && destination_capacity == capacity);
  CHECK(destination == output + 1);
  ++calls;
}

uint32_t __wrap_ism_pulse_worker_prepare(uint8_t *request, size_t request_capacity,
  uint32_t length, uint8_t *destination, size_t destination_capacity, uint32_t capacity)
{
  observe(0, request, request_capacity, length, destination, destination_capacity, capacity);
  return __real_ism_pulse_worker_prepare(request, request_capacity, length,
                                        destination, destination_capacity, capacity);
}

uint32_t __wrap_ism_pulse_worker_prepare_error(uint8_t *request, size_t request_capacity,
  uint32_t length, uint8_t *destination, size_t destination_capacity, uint32_t capacity)
{
  observe(1, request, request_capacity, length, destination, destination_capacity, capacity);
  return __real_ism_pulse_worker_prepare_error(request, request_capacity, length,
                                               destination, destination_capacity, capacity);
}

uint32_t __wrap_ism_pulse_worker_prepare_empty_noerror(uint8_t *request, size_t request_capacity,
  uint32_t length, uint8_t *destination, size_t destination_capacity, uint32_t capacity)
{
  observe(2, request, request_capacity, length, destination, destination_capacity, capacity);
  return __real_ism_pulse_worker_prepare_empty_noerror(request, request_capacity, length,
                                                       destination, destination_capacity, capacity);
}

uint8_t __wrap_ism_pulse_worker_validate_question(uint8_t *request, uint32_t name_length,
                                                uint32_t offset, uint32_t length)
{
  CHECK(wanted_mode == 0);
  ++validator_calls;
  return __real_ism_pulse_worker_validate_question(request, name_length, offset, length);
}

static void compare_ready(uint64_t id, uint32_t capacity)
{
  ism_stream_context *selected = NULL;
  for (uint32_t i = 0; i < candidate.ctx.cc_num; ++i)
    if (candidate.active[i]->sc_id == id) { selected = candidate.active[i]; break; }
  bool ready = selected != NULL && selected->sc_phase.tag == ISM_STREAM_PROCESSING;
  wanted_request = ready ? selected->sc_buf : NULL;
  wanted_length = ready ? selected->sc_phase.case_Processing : 0;
  wanted_capacity = capacity;
  memcpy(&saved_baseline, &baseline, sizeof baseline);
  memcpy(&saved_candidate, &candidate, sizeof candidate);
  for (unsigned op = 0; op < sizeof new_ops / sizeof new_ops[0]; ++op) {
    wanted_mode = op / 2;
    memset(output, 0xa5, sizeof output);
    memcpy(old_output, output, sizeof output);
    memcpy(expected, output, sizeof output);
    uint32_t want = !ready ? 0 : wanted_mode == 0 ? expected_response(wanted_request, wanted_length, capacity,
      eligible_name(wanted_request, wanted_length) != 0, expected + 1) :
      expected_header(wanted_request, wanted_length, capacity, wanted_mode == 1, expected + 1);
    calls = validator_calls = 0;
    uint32_t old = old_ops[op](&baseline, id, old_output + 1, capacity);
    CHECK(calls == 0 && validator_calls == 0);
    uint32_t now = new_ops[op](&candidate, id, output + 1, capacity);
    CHECK(old == want && now == want && calls == (uint32_t)ready);
    CHECK(validator_calls == (unsigned)(ready && wanted_mode == 0 &&
      eligible_name(wanted_request, wanted_length) != 0));
    CHECK(memcmp(output, expected, sizeof output) == 0);
    CHECK(memcmp(old_output, expected, sizeof output) == 0);
    CHECK(memcmp(&baseline, &saved_baseline, sizeof baseline) == 0);
    CHECK(memcmp(&candidate, &saved_candidate, sizeof candidate) == 0);
    ++comparisons;
  }
}

static void compare(uint8_t *request, uint32_t length, uint32_t capacity)
{
  memcpy(baseline.streams[1].message_buffer, request, WORKER_STORAGE);
  memcpy(candidate.streams[1].message_buffer, request, WORKER_STORAGE);
  baseline.streams[1].ctx.sc_phase = (ism_stream_phase){
    .tag = ISM_STREAM_PROCESSING, .case_Processing = length};
  candidate.streams[1].ctx.sc_phase = baseline.streams[1].ctx.sc_phase;
  compare_ready(4, capacity);
}

static void states(void)
{
  question(baseline.streams[1].message_buffer, 1);
  question(candidate.streams[1].message_buffer, 1);
  ism_stream_phase phases[] = {
    {.tag = ISM_STREAM_LENGTH},
    {.tag = ISM_STREAM_LENGTH_HIGH, .case_ReadingLengthHigh = 0},
    {.tag = ISM_STREAM_BODY, .case_ReadingMessage = {.fst = 17, .snd = 12}},
    {.tag = ISM_STREAM_AWAITING_FIN, .case_AwaitingFin = 17},
    {.tag = ISM_STREAM_DONE},
    {.tag = ISM_STREAM_PROCESSING, .case_Processing = 0},
    {.tag = ISM_STREAM_PROCESSING, .case_Processing = 65535},
    {.tag = ISM_STREAM_PROCESSING, .case_Processing = 17}
  };
  for (unsigned p = 0; p < sizeof phases / sizeof phases[0]; ++p) {
    baseline.streams[1].ctx.sc_phase = candidate.streams[1].ctx.sc_phase = phases[p];
    compare_ready(4, WORKER_STORAGE);
    compare_ready(99, WORKER_STORAGE);
  }
  baseline.streams[1].ctx.sc_id = candidate.streams[1].ctx.sc_id = UINT64_MAX;
  compare_ready(UINT64_MAX, WORKER_STORAGE);
  baseline.streams[1].ctx.sc_id = candidate.streams[1].ctx.sc_id = 4;
  baseline.streams[2].ctx.sc_id = candidate.streams[2].ctx.sc_id = 4;
  compare_ready(4, WORKER_STORAGE);
  question(baseline.streams[2].message_buffer, 1);
  question(candidate.streams[2].message_buffer, 1);
  baseline.streams[2].ctx.sc_phase = candidate.streams[2].ctx.sc_phase =
    (ism_stream_phase){.tag = ISM_STREAM_PROCESSING, .case_Processing = 17};
  baseline.streams[1].ctx.sc_phase = candidate.streams[1].ctx.sc_phase =
    (ism_stream_phase){.tag = ISM_STREAM_DONE};
  compare_ready(4, WORKER_STORAGE);
  baseline.streams[1].ctx.sc_phase = candidate.streams[1].ctx.sc_phase =
    (ism_stream_phase){.tag = ISM_STREAM_PROCESSING, .case_Processing = 11};
  compare_ready(4, WORKER_STORAGE);
  CHECK(legacy_ism_shell_dispatch_stream_reset(&baseline, 0) == 1);
  CHECK(ism_shell_dispatch_stream_reset(&candidate, 0) == 1);
  CHECK(candidate.active[0] == &candidate.streams[2].ctx);
  compare_ready(4, 11);
  compare_ready(4, 12);
  compare_ready(4, 16);
  compare_ready(4, 17);
  compare_ready(4, WORKER_STORAGE);
}

static void reject(ism_shell_connection *connection, uint8_t *destination, uint32_t capacity)
{
  memcpy(&saved_candidate, &candidate, sizeof candidate);
  memset(output, 0xa5, sizeof output);
  memcpy(expected, output, sizeof output);
  calls = validator_calls = 0;
  operation adapters[] = {ism_pulse_shell_worker_prepare, ism_pulse_shell_worker_prepare_error,
                          ism_pulse_shell_worker_prepare_empty_noerror};
  for (unsigned i = 0; i < sizeof adapters / sizeof adapters[0]; ++i)
    CHECK(adapters[i](connection, 4, destination, capacity) == 0);
  CHECK(validator_calls == 0);
  CHECK(calls == 0 && memcmp(output, expected, sizeof output) == 0);
  CHECK(memcmp(&candidate, &saved_candidate, sizeof candidate) == 0);
}

static void rejection(void)
{
  ism_shell_connection_init(&candidate);
  ism_stream_context *s = ism_shell_open_stream(&candidate, 4);
  CHECK(s != NULL);
  question(s->sc_buf, 1);
  s->sc_phase = (ism_stream_phase){.tag = ISM_STREAM_PROCESSING,
                                                    .case_Processing = 17};
  reject(NULL, output + 1, WORKER_STORAGE);
  reject((ism_shell_connection *)((uint8_t *)&candidate + 1), output + 1, WORKER_STORAGE);
  reject((ism_shell_connection *)(UINTPTR_MAX - 3), output + 1, WORKER_STORAGE);
  reject(&candidate, NULL, 0);
  reject(&candidate, NULL, 17);
  reject(&candidate, (uint8_t *)(UINTPTR_MAX - 3), 17);
  reject(&candidate, (uint8_t *)&candidate, 17);
  reject(&candidate, (uint8_t *)&candidate + sizeof candidate - 1, 17);
  for (unsigned i = 0; i < ISM_SHELL_MAX_STREAMS; ++i) {
    reject(&candidate, candidate.streams[i].message_buffer, 17);
    reject(&candidate, (uint8_t *)&candidate.streams[i].ctx, 17);
  }
  wrong_version = true;
  reject(&candidate, output + 1, WORKER_STORAGE);
  wrong_version = false;
  candidate.send_pending = true;
  for (unsigned i = 0; i < 2; ++i) {
    candidate.send_descriptor.notification.stream_id = i == 0 ? 4 : 8;
    reject(&candidate, output + 1, WORKER_STORAGE);
    for (unsigned op = 0; op < sizeof new_ops / sizeof new_ops[0]; ++op)
      CHECK(new_ops[op](&candidate, 4, output + 1, WORKER_STORAGE) == 0);
    CHECK(calls == 0 && memcmp(&candidate, &saved_candidate, sizeof candidate) == 0);
    CHECK(memcmp(output, expected, sizeof output) == 0);
  }
  candidate.send_pending = false;
  candidate.send_retired = true;
  reject(&candidate, output + 1, WORKER_STORAGE);
  candidate.send_retired = false;
  s->sc_phase.case_Processing = UINT32_MAX;
  reject(&candidate, output + 1, WORKER_STORAGE);
  s->sc_phase.case_Processing = 17;
  s->sc_phase.tag = UINT8_MAX;
  reject(&candidate, output + 1, WORKER_STORAGE);
  s->sc_phase.tag = ISM_STREAM_PROCESSING;
  s->sc_buf = output;
  reject(&candidate, output + 1, WORKER_STORAGE);
  s->sc_buf = candidate.streams[0].message_buffer;
  candidate.ctx.cc_num = ISM_SHELL_MAX_STREAMS + 1;
  reject(&candidate, output + 1, WORKER_STORAGE);
  candidate.ctx.cc_num = 1;
  candidate.active[0] = (ism_stream_context *)(uintptr_t)1;
  reject(&candidate, output + 1, WORKER_STORAGE);
  candidate.active[0] = s;
  candidate.streams[0].active = false;
  reject(&candidate, output + 1, WORKER_STORAGE);
}

int main(void)
{
  legacy_ism_shell_connection_init(&baseline);
  ism_shell_connection_init(&candidate);
  compare_ready(0, WORKER_STORAGE);
  for (uint64_t id = 0; id <= 8; id += 4) {
    CHECK(legacy_ism_shell_open_stream(&baseline, id) != NULL);
    CHECK(ism_shell_open_stream(&candidate, id) != NULL);
  }
  corpus(compare);
  states();
  rejection();
  printf("Pulse worker shell comparisons passed. %u comparisons.\n", comparisons);
  return 0;
}

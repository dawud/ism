#define _GNU_SOURCE
#include "parser_worker.h"
#include "parser_workspace.h"
#include "ism_pulse_worker.h"
#include "msquic_adapter.h"
#include "pulse_worker_cases.h"
#include "pulse_worker_table.h"
#include <pthread.h>

static enum { NORMAL, NO_MEMORY, NO_STACK_INFO, EXHAUST, BUSY } mode;
static unsigned allocations, parses, accepted, comparisons, sends;

void ism_parser_worker_observe(uint32_t length, size_t available)
{
  CHECK(length <= ISM_SHELL_STREAM_BUFFER_SIZE && available >= ISM_PARSER_STACK_REQUIRED);
  ++accepted;
}

void *__real_malloc(size_t);
void *__wrap_malloc(size_t size)
{
  if (size == ISM_PARSER_WORKSPACE_LIMIT) {
    ++allocations;
    if (mode == NO_MEMORY) return NULL;
  }
  return __real_malloc(size);
}

int __real_pthread_getattr_np(pthread_t, pthread_attr_t *);
int __wrap_pthread_getattr_np(pthread_t thread, pthread_attr_t *attr)
{
  if (mode == NO_STACK_INFO) return -1;
  return __real_pthread_getattr_np(thread, attr);
}

static uint32_t prepare(uint8_t *request, uint32_t length, uint8_t *output, size_t size, uint32_t capacity)
{
  CHECK(length <= ISM_PULSE_MESSAGE_CAPACITY);
  uint8_t (*buffers)[ISM_PULSE_MESSAGE_CAPACITY] = calloc(ISM_PULSE_TABLE_SLOTS, sizeof *buffers);
  CHECK(buffers);
  ism_pulse_table table = worker_table(buffers, length);
  memcpy(buffers[0], request, length);
  uint32_t result = ism_pulse_worker_dispatch(&table, 4, ISM_PULSE_WORKER_PARSED,
    ism_parser_worker_parse, output, size, capacity);
  CHECK(!memcmp(buffers[0], request, length));
  free(buffers);
  return result;
}

static void *no_response(void *unused)
{
  (void)unused;
  uint8_t input[WORKER_STORAGE], output[WORKER_STORAGE], before[WORKER_STORAGE];
  uint32_t length = question(input, 3);
  memset(output, 0xa5, sizeof output);
  memcpy(before, output, sizeof before);
  CHECK(!prepare(input, length, output, sizeof output, sizeof output));
  CHECK(!memcmp(output, before, sizeof before));
  return NULL;
}

static void run_thread(size_t stack, void *(*run)(void *))
{
  pthread_attr_t attr;
  pthread_t thread;
  CHECK(pthread_attr_init(&attr) == 0);
  CHECK(pthread_attr_setstacksize(&attr, stack) == 0);
  CHECK(pthread_create(&thread, &attr, run, NULL) == 0);
  CHECK(pthread_attr_destroy(&attr) == 0);
  CHECK(pthread_join(thread, NULL) == 0);
}

enum ism_parser_result __real_ism_parser_parse(
  struct ism_parser_workspace *, uint8_t *, size_t, size_t);

enum ism_parser_result __wrap_ism_parser_parse(
  struct ism_parser_workspace *workspace, uint8_t *input, size_t capacity, size_t length)
{
  ++parses;
  CHECK(workspace->capacity == ISM_PARSER_WORKSPACE_LIMIT && workspace->storage);
  if (mode == BUSY) {
    /* The current parse owns the only workspace. A second thread must stop before allocation. */
    unsigned before = allocations;
    run_thread(256 * 1024, no_response);
    CHECK(allocations == before);
  }
  /* Reduce the workspace to force recovery during the parse. */
  if (mode == EXHAUST) workspace->capacity = 16;
  enum ism_parser_result result = __real_ism_parser_parse(workspace, input, capacity, length);
  if (mode == EXHAUST) CHECK(result == ISM_PARSER_EXHAUSTED);
  return result;
}

static void compare(uint8_t *request, uint32_t length, uint32_t capacity)
{
  uint8_t saved[WORKER_STORAGE], output[WORKER_STORAGE], expected[WORKER_STORAGE];
  memcpy(saved, request, sizeof saved);
  memset(output, 0xa5, sizeof output);
  memcpy(expected, output, sizeof output);
  uint32_t want = expected_response(request, length, capacity, eligible_name(request, length) != 0, expected);
  unsigned before = parses;
  CHECK(prepare(request, length, output, sizeof output, capacity) == want);
  CHECK(parses == before + 1 && !memcmp(request, saved, sizeof saved));
  CHECK(!memcmp(output, expected, sizeof output));
  ++comparisons;
}

static void *check_inputs(void *unused)
{
  (void)unused;
  corpus(compare);
  static uint8_t opt[ISM_SHELL_STREAM_BUFFER_SIZE] = {
    [2] = 1, [11] = 1, [14] = 41, 4, 208, [21] = 0xff, 0xe8, 0xfd, 0xe8, 0xff, 0xe4
  };
  uint8_t output[12];
  unsigned before = accepted;
  CHECK(prepare(opt, sizeof opt, output, sizeof output, sizeof output) == 12);
  CHECK(accepted == before + 1 && output[3] == 1);
  before = allocations;
  CHECK(!ism_parser_worker_parse(opt, sizeof opt + 1));
  CHECK(!ism_parser_worker_parse(NULL, 17));
  CHECK(!prepare(opt, 17, output, sizeof output, sizeof output + 1));
  CHECK(allocations == before);
  return NULL;
}

static bool submit(void *ctx, uint64_t id, uint8_t *data, uint32_t length, bool fin)
{
  CHECK(!ctx && id == 4 && length == 19 && data[1] == 17 && data[5] == 0 && fin);
  ++sends;
  return true;
}

static void check_retry(void)
{
  static ism_msquic_adapter adapter;
  uint8_t frame[19] = {[1] = 17, [4] = 1, [7] = 1, [16] = 1, [18] = 1};
  uint8_t response[32], send[32], before[32];
  memset(before, 0xa5, sizeof before);
  memcpy(response, before, sizeof before);
  memcpy(send, before, sizeof before);
  ism_msquic_adapter_init(&adapter, response, sizeof response, send, sizeof send, submit, NULL);
  CHECK(ism_shell_on_authenticated_stream_fragment(
    &adapter.connection, 4, frame, sizeof frame, sizeof frame, true) == 2);
  unsigned start = parses;
  for (mode = NO_MEMORY; mode <= EXHAUST; ++mode) {
    CHECK(!ism_msquic_adapter_prepare_ready_response(&adapter, 4));
    CHECK(!sends && !adapter.send_in_flight && !adapter.connection.send_pending);
    CHECK(!memcmp(response, before, sizeof before) && !memcmp(send, before, sizeof before));
    CHECK(parses == start + (mode == EXHAUST));
  }
  mode = BUSY;
  CHECK(ism_msquic_adapter_prepare_ready_response(&adapter, 4) == 19);
  CHECK(sends == 1 && parses == start + 2);
  CHECK(ism_msquic_adapter_on_send_notification(&adapter, adapter.send_receipt, false));
  CHECK(ism_msquic_adapter_dispose(&adapter));
  mode = NORMAL;
}

int main(void)
{
  run_thread(ISM_PARSER_STACK_REQUIRED, no_response);
  CHECK(!parses && allocations == 1);
  check_retry();
  run_thread(256 * 1024, check_inputs);
  printf("Parser worker checks passed for %u comparisons.\n", comparisons);
  return 0;
}

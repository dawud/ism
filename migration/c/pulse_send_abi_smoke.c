/* Uses only the neutral header. No generated type is visible to this client. */
#include "ism_pulse_send.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(x) do { if (!(x)) { \
  fprintf(stderr, "send ABI check failed at %s:%d: %s\n", __FILE__, __LINE__, #x); exit(1); \
} } while (0)

static uint8_t messages[4][ISM_PULSE_MESSAGE_CAPACITY];
static _Alignas(ism_pulse_table) uint8_t response[256];
static ism_pulse_table initial;
static unsigned sequences;

#ifdef ISM_SEND_ALLOC_FAILURE_TEST
/* Link-only test instrumentation; absent from the production archive. */
static size_t allocations, releases, fail_at = SIZE_MAX;
void *__real_malloc(size_t size);
void *__real_calloc(size_t count, size_t size);
void __real_free(void *p);
void *__wrap_malloc(size_t size)
{
  if (allocations++ == fail_at) return NULL;
  return __real_malloc(size);
}
void *__wrap_calloc(size_t count, size_t size)
{
  if (allocations++ == fail_at) return NULL;
  return __real_calloc(count, size);
}
void __wrap_free(void *p)
{
  if (p != NULL) ++releases;
  __real_free(p);
}
#endif

static void initialize(unsigned count)
{
  memset(&initial, 0, sizeof initial);
  memset(response, 0xa5, sizeof response);
  memset(messages, 0x79, sizeof messages);
  initial.count = count;
  initial.capacity = 4;
  for (unsigned i = 0; i < 4; ++i) {
    initial.slots[i] = (ism_pulse_table_slot){.id = i * 4,
      .phase = {.tag = ISM_PULSE_PROCESSING, .expected = 12 + i},
      .message = messages[i], .message_capacity = sizeof messages[i]};
    initial.order[i] = i;
  }
}

static ism_pulse_table snapshot(ism_pulse_send_session *s)
{
  ism_pulse_table out;
  CHECK(ism_pulse_send_snapshot(s, &out) == ISM_PULSE_SEND_ACCEPTED);
  return out;
}

static void same_table(const ism_pulse_table *a, const ism_pulse_table *b)
{
  CHECK(a->count == b->count && a->capacity == b->capacity);
  for (unsigned i = 0; i < 4; ++i) {
    CHECK(a->order[i] == b->order[i] && a->slots[i].id == b->slots[i].id);
    CHECK(memcmp(&a->slots[i].phase, &b->slots[i].phase, sizeof a->slots[i].phase) == 0);
    CHECK(a->slots[i].message == b->slots[i].message &&
          a->slots[i].message_capacity == b->slots[i].message_capacity);
  }
}

static void preserved_bytes(void)
{
  for (unsigned i = 0; i < sizeof response; ++i) CHECK(response[i] == 0xa5);
  for (unsigned i = 0; i < 4; ++i)
    for (unsigned j = 0; j < sizeof messages[i]; ++j) CHECK(messages[i][j] == 0x79);
}

static void interleaving(unsigned first_outcome, unsigned second_outcome, uint64_t floor)
{
  initialize(3);
  /* [other, reserved, duplicate-ID]: closing other moves duplicate ahead. */
  initial.slots[0].id = 99;
  initial.slots[1].id = initial.slots[2].id = 0;
  ism_pulse_send_session *s = ism_pulse_send_create(&initial, floor);
  CHECK(s != NULL);
  ism_pulse_send_descriptor d, view;
  memset(&d, 0x57, sizeof d);
  ism_pulse_send_descriptor unchanged = d;
  CHECK(ism_pulse_send_inspect(s, &view) == ISM_PULSE_SEND_REJECTED);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_CLOSE, 99) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_DISPATCH_CLOSE, 99) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_begin(s, response, sizeof response, 14, 77, 1, &d) == ISM_PULSE_SEND_REJECTED);
  CHECK(memcmp(&d, &unchanged, sizeof d) == 0);
  CHECK(ism_pulse_send_begin(s, response, sizeof response, 14, 0, 1, &d) == ISM_PULSE_SEND_ACCEPTED);
  CHECK(d.notification.stream_id == 0 && d.notification.generation == floor + 1);
  CHECK(d.physical_slot == 1 && d.data == response && d.length == 14 && d.fin == 1);
  CHECK(ism_pulse_send_destroy(s) == ISM_PULSE_SEND_REJECTED);
  CHECK(ism_pulse_send_load_table(s, &initial) == ISM_PULSE_SEND_REJECTED);
  CHECK(ism_pulse_send_begin(s, response, sizeof response, 0, 0, 0, &view) == ISM_PULSE_SEND_REJECTED);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_DISPATCH_CLOSE, 99) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_CLOSE, 0) == 0);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_CLOSE, 99) == 1);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_FIND, 0) == 0);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_ALLOCATE, 33) == 2);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_ALLOCATE, 0) == 4);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_CLOSE, 33) == 1);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_ALLOCATE, 44) == 2);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_ALLOCATE, 55) == 3);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_ALLOCATE, 66) == 4);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_CLOSE, 55) == 1);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_CLOSE, 77) == 0);
  ism_pulse_table before = snapshot(s);
  CHECK(ism_pulse_send_finish(s, (ism_pulse_send_notification){0, floor}, first_outcome) == ISM_PULSE_SEND_REJECTED);
  CHECK(ism_pulse_send_finish(s, (ism_pulse_send_notification){99, floor + 1}, first_outcome) == ISM_PULSE_SEND_REJECTED);
  CHECK(ism_pulse_send_finish(s, d.notification, 255) == ISM_PULSE_SEND_INVALID);
  ism_pulse_table after = snapshot(s);
  same_table(&before, &after);
  CHECK(ism_pulse_send_inspect(s, &view) == ISM_PULSE_SEND_ACCEPTED);
  CHECK(view.physical_slot == d.physical_slot && view.notification.generation == d.notification.generation);
  CHECK(ism_pulse_send_finish(s, d.notification, first_outcome) == ISM_PULSE_SEND_ACCEPTED);
  after = snapshot(s);
  CHECK(after.count == 2 && after.order[0] == 2 && after.order[1] == 0 && after.order[2] == 1);
  CHECK(after.slots[0].id == 44 && after.slots[0].phase.tag == ISM_PULSE_LENGTH);
  CHECK(after.slots[1].phase.tag == ISM_PULSE_PROCESSING && after.slots[1].phase.expected == 13);
  CHECK(ism_pulse_send_finish(s, d.notification, second_outcome) == ISM_PULSE_SEND_REJECTED);
  /* Idle reload recycles exactly the same context and buffer, not the counter. */
  CHECK(ism_pulse_send_load_table(s, &initial) == ISM_PULSE_SEND_ACCEPTED);
  if (floor == UINT64_MAX - 1) {
    CHECK(ism_pulse_send_begin(s, response, sizeof response, 0, 0, 0, &view) == ISM_PULSE_SEND_REJECTED);
    CHECK(ism_pulse_send_begin(s, response, sizeof response, 14, 0, 1, &view) == ISM_PULSE_SEND_REJECTED);
    after = snapshot(s);
    same_table(&initial, &after);
  } else {
    CHECK(ism_pulse_send_begin(s, response, sizeof response, 0, 0, 0, &view) == ISM_PULSE_SEND_ACCEPTED);
    CHECK(view.notification.generation == floor + 2 && view.physical_slot == d.physical_slot && !view.fin);
    CHECK(ism_pulse_send_finish(s, d.notification, first_outcome) == ISM_PULSE_SEND_REJECTED);
    CHECK(ism_pulse_send_finish(s, d.notification, second_outcome) == ISM_PULSE_SEND_REJECTED);
    CHECK(ism_pulse_send_finish(s, (ism_pulse_send_notification){0, floor + 3}, second_outcome) == ISM_PULSE_SEND_REJECTED);
    CHECK(ism_pulse_send_finish(s, view.notification, second_outcome) == ISM_PULSE_SEND_ACCEPTED);
  }
  preserved_bytes();
  response[0] = 0; /* Borrow has been returned. */
  CHECK(ism_pulse_send_destroy(s) == ISM_PULSE_SEND_ACCEPTED);
  ++sequences;
}

static void moved_last(unsigned outcome)
{
  initialize(2);
  ism_pulse_send_session *s = ism_pulse_send_create(&initial, 0);
  CHECK(s != NULL);
  ism_pulse_send_descriptor d;
  CHECK(ism_pulse_send_begin(s, response, sizeof response, 14, 4, 1, &d) == 1);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_CLOSE, 0) == 1);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_FIND, 4) == 0);
  CHECK(ism_pulse_send_table_apply(s, ISM_PULSE_TABLE_ALLOCATE, 33) == 1);
  CHECK(ism_pulse_send_finish(s, d.notification, outcome) == 1);
  ism_pulse_table after = snapshot(s);
  CHECK(after.count == 1 && after.order[0] == 0 && after.slots[0].id == 33 && after.order[1] == 1);
  preserved_bytes();
  CHECK(ism_pulse_send_destroy(s) == 1);
  ++sequences;
}

static void invalid_inputs(void)
{
  initialize(1);
  CHECK(ism_pulse_send_create(NULL, 0) == NULL);
  ism_pulse_table bad = initial;
  bad.count = 5;
  CHECK(ism_pulse_send_create(&bad, 0) == NULL);
  bad = initial; bad.order[1] = bad.order[0];
  CHECK(ism_pulse_send_create(&bad, 0) == NULL);
  bad = initial; bad.slots[0].phase.tag = 255;
  CHECK(ism_pulse_send_create(&bad, 0) == NULL);
  bad = initial; bad.slots[1].message = messages[0];
  CHECK(ism_pulse_send_create(&bad, 0) == NULL);
  bad = initial; bad.slots[0].message_capacity = 0;
  CHECK(ism_pulse_send_create(&bad, 0) == NULL);
  ism_pulse_send_session *s = ism_pulse_send_create(&initial, 0);
  CHECK(s != NULL);
  ism_pulse_send_descriptor out, original_out;
  memset(&out, 0x57, sizeof out); original_out = out;
  CHECK(ism_pulse_send_load_table(s, &bad) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_begin(s, NULL, 0, 0, 0, 0, &out) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_begin(s, response, SIZE_MAX, 1, 0, 0, &out) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_begin(s, response, sizeof response, sizeof response + 1, 0, 0, &out) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_begin(s, response, sizeof response, 14, 0, 2, &out) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_begin(s, messages[0], sizeof messages[0], 14, 0, 1, &out) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_begin(s, response, sizeof response, 14, 0, 1, (ism_pulse_send_descriptor *)response) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_begin(s, response, sizeof response, 14, 0, 1, (ism_pulse_send_descriptor *)s) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_begin(s, response, sizeof response, 14, 0, 1, (ism_pulse_send_descriptor *)(response + 1)) == ISM_PULSE_SEND_INVALID);
  CHECK(memcmp(&out, &original_out, sizeof out) == 0);
  ism_pulse_table after = snapshot(s); same_table(&initial, &after);
  CHECK(ism_pulse_send_begin(s, response, sizeof response, 14, 0, 1, &out) == 1);
  CHECK(out.notification.generation == 1); /* Invalid input did not consume it. */
  CHECK(ism_pulse_send_snapshot(s, (ism_pulse_table *)response) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_inspect(s, (ism_pulse_send_descriptor *)response) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_snapshot(s, (ism_pulse_table *)s) == ISM_PULSE_SEND_INVALID);
  CHECK(ism_pulse_send_finish(s, out.notification, ISM_PULSE_SEND_DROPPED) == 1);
  CHECK(ism_pulse_send_begin(s, response, 0, 0, 0, 0, &out) == 0); /* Stream was removed. */
  CHECK(ism_pulse_send_load_table(s, &initial) == 1);
  CHECK(ism_pulse_send_begin(s, response, 0, 0, 0, 0, &out) == 1);
  CHECK(out.notification.generation == 2 && out.length == 0);
  CHECK(ism_pulse_send_finish(s, out.notification, ISM_PULSE_SEND_COMPLETED) == 1);
  preserved_bytes();
  CHECK(ism_pulse_send_destroy(s) == 1);
}

int main(void)
{
  CHECK(ism_pulse_send_abi_version() == ISM_PULSE_SEND_ABI_VERSION);
  for (unsigned first = 0; first <= 1; ++first)
    for (unsigned second = 0; second <= 1; ++second) {
      interleaving(first, second, 0);
      interleaving(first, second, UINT64_MAX - 1);
    }
  moved_last(ISM_PULSE_SEND_COMPLETED);
  moved_last(ISM_PULSE_SEND_DROPPED);
  invalid_inputs();
#ifdef ISM_SEND_ALLOC_FAILURE_TEST
  initialize(1);
  allocations = releases = 0; fail_at = 0;
  CHECK(ism_pulse_send_create(&initial, 0) == NULL && allocations == 1 && releases == 0);
  allocations = releases = 0; fail_at = 1;
  CHECK(ism_pulse_send_create(&initial, 0) == NULL && allocations == 2 && releases == 1);
  allocations = releases = 0; fail_at = SIZE_MAX;
  ism_pulse_send_session *s = ism_pulse_send_create(&initial, 0);
  CHECK(s != NULL && allocations == 2 && releases == 0);
  ism_pulse_send_descriptor d;
  CHECK(ism_pulse_send_begin(s, response, sizeof response, 14, 0, 1, &d) == 1);
  CHECK(ism_pulse_send_destroy(s) == 0 && releases == 0);
  CHECK(ism_pulse_send_finish(s, d.notification, ISM_PULSE_SEND_DROPPED) == 1);
  CHECK(ism_pulse_send_destroy(s) == 1 && releases == 2);
  puts("Pulse send allocation failures and balanced cleanup passed");
#endif
  printf("Pulse send neutral ABI: %u lifecycle sequences and invalid/alias checks passed\n", sequences);
  return 0;
}

/* Direct generated C: fixtures satisfy the Pulse ownership preconditions.
 * Integer physical identities form an independent close/permutation oracle. */
#include "DNS_Migration_PulseSend.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(x) do { if (!(x)) { \
  fprintf(stderr, "send check failed at %s:%d: %s\n", __FILE__, __LINE__, #x); exit(1); \
} } while (0)

typedef DNS_Migration_PulseStream_stream_context Context;
typedef DNS_Migration_PulseMultiplexer_connection_context Connection;
typedef DNS_Migration_PulseSend_descriptor Descriptor;
typedef DNS_Migration_PulseSend_send_slot Slot;
static uint8_t messages[4][16], response[32], original[32];
static unsigned cases;

static void run(const unsigned order[4], unsigned count, unsigned capacity,
                int duplicates, uint64_t id, uint64_t floor, unsigned outcome)
{
  Context contexts[4], before[4], *table[4];
  for (unsigned i = 0; i < 4; ++i) {
    contexts[i] = (Context){.sc_id = (duplicates ? i % 2 : i) * UINT64_C(4),
      .sc_phase = {.tag = DNS_QUIC_StreamModel_Processing, .case_Processing = 12 + i},
      .sc_buf = messages[i]};
    before[i] = contexts[i];
    table[i] = &contexts[order[i]];
  }
  Connection conn = {table, count, capacity};
  Slot slot = DNS_Migration_PulseSend_create_slot(floor);
  CHECK(slot != NULL);
  CHECK(slot->issued == floor && slot->active.tag == FStar_Pervasives_Native_None);
  CHECK(!DNS_Migration_PulseSend_reject_idle_notification(slot,
    (DNS_Migration_PulseSend_notification){id, floor}, outcome));
  unsigned found = 0;
  while (found < count && contexts[order[found]].sc_id != id) ++found;
  bool success = found < count && floor != UINT64_MAX;
  unsigned next[4];
  memcpy(next, order, sizeof next);
  uint32_t length = (cases % 2 == 0) ? 0 : sizeof response;
  bool fin = cases % 2 != 0;
  FStar_Pervasives_Native_option__DNS_Migration_PulseSend_descriptor started =
    DNS_Migration_PulseSend_begin_send(slot, &conn, response, length, id, fin);
  CHECK((started.tag == FStar_Pervasives_Native_Some) == success);
  if (success) {
    Descriptor d = DNS_Migration_PulseSend_inspect_pending(slot, &conn);
    CHECK(d.stream_id == id && d.generation == floor + 1 && d.context == &contexts[order[found]]);
    CHECK(d.data == response && d.length == length && d.fin == fin);
    DNS_Migration_PulseSend_notification n = DNS_Migration_PulseSend_notification_for(d);
    CHECK(!DNS_Migration_PulseSend_finish_send(slot, &conn,
      (DNS_Migration_PulseSend_notification){id, floor}, outcome));
    CHECK(!DNS_Migration_PulseSend_finish_send(slot, &conn,
      (DNS_Migration_PulseSend_notification){id ^ UINT64_C(1), n.notified_generation}, outcome));
    CHECK(conn.cc_num == count && slot->active.v.index == found && slot->issued == floor + 1);
    CHECK(!DNS_Migration_PulseSend_close_other(slot, &conn, id));
    CHECK(DNS_Migration_PulseSend_find_while_pending(slot, &conn, id) == found);
    CHECK(DNS_Migration_PulseSend_finish_send(slot, &conn, n, outcome));
    CHECK(!DNS_Migration_PulseSend_reject_idle_notification(slot, n, outcome));
    next[found] = order[count - 1];
    next[count - 1] = order[found];
    CHECK(conn.cc_num == count - 1 && slot->issued == floor + 1);
  } else {
    CHECK(conn.cc_num == count && slot->issued == floor);
  }
  CHECK(slot->active.tag == FStar_Pervasives_Native_None && conn.cc_capacity == capacity);
  for (unsigned i = 0; i < 4; ++i) {
    CHECK(table[i] == &contexts[next[i]]);
    CHECK(contexts[i].sc_id == before[i].sc_id && contexts[i].sc_buf == before[i].sc_buf);
    CHECK(contexts[i].sc_phase.tag == before[i].sc_phase.tag &&
          contexts[i].sc_phase.case_Processing == before[i].sc_phase.case_Processing);
    for (unsigned j = 0; j < sizeof messages[i]; ++j) CHECK(messages[i][j] == 0x79);
  }
  CHECK(memcmp(response, original, sizeof response) == 0);
  DNS_Migration_PulseSend_destroy_slot(slot);
  ++cases;
}

int main(void)
{
  memset(messages, 0x79, sizeof messages);
  memset(response, 0xa5, sizeof response);
  memcpy(original, response, sizeof response);
  const uint64_t ids[] = {0, 4, 8, 12, 99, UINT64_MAX};
  const uint64_t floors[] = {0, UINT64_MAX - 1, UINT64_MAX};
  for (unsigned a = 0; a < 4; ++a)
    for (unsigned b = 0; b < 4; ++b)
      for (unsigned c = 0; c < 4; ++c)
        for (unsigned d = 0; d < 4; ++d) {
          if (a == b || a == c || a == d || b == c || b == d || c == d) continue;
          const unsigned order[] = {a, b, c, d};
          for (unsigned capacity = 0; capacity <= 4; ++capacity)
            for (unsigned count = 0; count <= capacity; ++count)
              for (int duplicate = 0; duplicate <= 1; ++duplicate)
                for (unsigned id = 0; id < sizeof ids / sizeof ids[0]; ++id)
                  for (unsigned floor = 0; floor < sizeof floors / sizeof floors[0]; ++floor)
                    for (unsigned outcome = 0; outcome <= 1; ++outcome)
                      run(order, count, capacity, duplicate, ids[id], floors[floor], outcome);
        }
  printf("Pulse send C: %u direct identity/permutation/byte comparisons passed\n", cases);
  return 0;
}

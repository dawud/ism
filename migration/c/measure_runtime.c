#include <stdio.h>
#include <string.h>
#include <time.h>
#include "msquic_connection_runtime.h"

static ism_shell_connection conn;
static uint8_t header[14] = {0, 12};
static uint8_t query[] = {
  0, 33, 0, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0,
  3, 'w', 'w', 'w', 7, 'e', 'x', 'a', 'm', 'p', 'l', 'e',
  3, 'c', 'o', 'm', 0, 0, 1, 0, 1
};
static uint8_t response[128];

static bool process_request(bool question)
{
  uint8_t *input = question ? query : header;
  uint32_t len = question ? sizeof query : sizeof header;
#if ISM_USE_PULSE_INGRESS
  if (question) {
    if (ism_shell_on_authenticated_stream_fragment(&conn, 4, input, len, len, true) != 2) return false;
  } else
#endif
  {
    if (ism_shell_on_authenticated_stream_data(&conn, 4, input, len) != 4 ||
        ism_shell_on_authenticated_stream_fin(&conn, 4) != 2) return false;
  }
  if (question && ism_shell_process_ready_stream_validated_minimal_response(
        &conn, 4, response, sizeof response) != sizeof query - 2) return false;
  return ism_shell_dispatch_stream_reset(&conn, 4) == 1 && conn.ctx.cc_num == 0;
}

int main(int argc, char **argv)
{
  if (argc > 2 || (argc == 2 && strcmp(argv[1], "header") && strcmp(argv[1], "question"))) {
    fprintf(stderr, "Usage: %s [header|question]\n", argv[0]);
    return 2;
  }
  printf("bytes: connection=%zu event=%zu slot=%zu runtime=%zu\n",
         sizeof conn, sizeof(ism_shell_event), sizeof(ism_msquic_connection_stream_slot),
         sizeof(ism_msquic_connection_runtime));
  ism_shell_connection_init(&conn);
  for (int question = 0; question <= 1; ++question) {
    const char *name = question ? "question" : "header";
    if (argc == 2 && strcmp(argv[1], name)) continue;
    for (unsigned run = 0; run < 9; ++run) {
      clock_t start = clock();
      if (start == (clock_t)-1) return 1;
      for (unsigned i = 0; i < 1000000; ++i)
        if (!process_request(question)) return 1;
      clock_t end = clock();
      if (end == (clock_t)-1 || end < start) return 1;
      printf("%s %.1f ns/op\n", name,
             1000.0 * (end - start) / CLOCKS_PER_SEC);
    }
  }
  return 0;
}

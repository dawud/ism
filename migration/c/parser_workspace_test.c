#include "parser_workspace.h"
#include "parser_everparse.h"
#include "internal/DNS_Migration_PulseParser_DNS_Migration_ParserCall.h"
#include "../../shell/ism_shell_limits.h"
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

_Static_assert(ISM_PARSER_WORKSPACE_LIMIT == 2097152 && ISM_SHELL_STREAM_BUFFER_SIZE == 65535,
               "Review the workspace limits");
_Static_assert(_Alignof(max_align_t) == 16 &&
               sizeof(Prims_list__uint8_t) == 16 && sizeof(Prims_list__krml_checked_int_t) == 16 &&
               sizeof(DNS_Name_qname_gc) == 24 && sizeof(Prims_list__DNS_Protocol_question) == 32 &&
               sizeof(Prims_list__DNS_Protocol_resource_record) == 56 &&
               sizeof(Prims_list__DNS_Protocol_OPT_edns_option) == 40 &&
               sizeof(DNS_Protocol_dns_packet) == 56, "Review the generated parser layout");

static const uint8_t response[] = {
  0x12, 0x34, 0x81, 0x80, 0, 1, 0, 1, 0, 0, 0, 0,
  0, 0, 1, 0, 1, 0, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 1, 2, 3, 4
};

static void check_packet(const struct ism_parser_workspace *workspace)
{
  const DNS_Protocol_dns_packet *packet = workspace->packet;
  assert(packet && packet->header.id == 0x1234);
  assert(packet->answers->tag == Prims_Cons);
  const DNS_Protocol_resource_record *answer = &packet->answers->hd;
  assert(answer->rdlen == 4 && answer->rdata.length == 4);
  assert(memcmp(answer->rdata.data, response + sizeof response - 4, 4) == 0);
}

static void check_opaque_payload(struct ism_parser_workspace *workspace)
{
  enum { payload_size = 8192, header_size = sizeof response - 4 };
  static uint8_t input[header_size + payload_size];
  memcpy(input, response, header_size);
  input[18] = 0xff;
  input[19] = 0x00;
  input[header_size - 2] = payload_size >> 8;
  input[header_size - 1] = payload_size & 0xff;
  for (size_t i = 0; i < payload_size; ++i)
    input[header_size + i] = (uint8_t)(i ^ (i >> 8));

  assert(ism_parser_parse(workspace, input, sizeof input, sizeof input) == ISM_PARSER_OK);
  assert(workspace->packet->answers->tag == Prims_Cons);
  const DNS_Protocol_resource_record *answer = &workspace->packet->answers->hd;
  assert(answer->rdlen == payload_size && answer->rdata.length == payload_size);
  assert(memcmp(answer->rdata.data, input + header_size, payload_size) == 0);
  ism_parser_release(workspace);
}

static void check_edns_options(struct ism_parser_workspace *workspace)
{
  enum { count = 1024, payload_size = 5 * count, header_size = 23 };
  static uint8_t input[header_size + payload_size] = {
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1,
    0, 0, 41, 4, 208, 0, 0, 0, 0, payload_size >> 8, payload_size & 0xff
  };
  for (size_t i = 0; i < count; ++i) {
    uint8_t *option = input + header_size + 5 * i;
    option[0] = 0xfd;
    option[1] = 0xe8;
    option[3] = 1;
    option[4] = (uint8_t)i;
  }
  assert(ism_parser_parse(workspace, input, sizeof input, sizeof input) == ISM_PARSER_OK);
  assert(workspace->packet->additionals->tag == Prims_Cons);
  const DNS_Protocol_resource_record *opt = &workspace->packet->additionals->hd;
  assert(opt->rdata.length == payload_size);
  assert(memcmp(opt->rdata.data, input + header_size, payload_size) == 0);
  ism_parser_release(workspace);
}

static void check_name_depth(struct ism_parser_workspace *workspace)
{
  static const uint8_t suffix[] = {
    0, 0, 1, 0, 1, 0xc0, 12, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 1, 2, 3, 4
  };
  uint8_t input[12 + 127 * 2 + sizeof suffix];
  memcpy(input, response, 12);
  for (size_t i = 0; i < 127; ++i) {
    input[12 + 2 * i] = 1;
    input[13 + 2 * i] = 'a';
  }
  memcpy(input + 12 + 127 * 2, suffix, sizeof suffix);
  assert(ism_parser_parse(workspace, input, sizeof input, sizeof input) == ISM_PARSER_REJECTED);
  assert(!workspace->packet && !workspace->used);

  /* The owner pointer, 126 labels, and the root consume all 128 units of fuel. */
  memcpy(input + 12 + 126 * 2, suffix, sizeof suffix);
  assert(ism_parser_parse(workspace, input, sizeof input, sizeof input - 2) == ISM_PARSER_OK);
  check_packet(workspace);
  ism_parser_release(workspace);
}

static void check_txt_boundary(struct ism_parser_workspace *workspace)
{
  /* The question and the owner each use 255 wire bytes. Both parser profiles must exercise the extra scan. */
  enum { name_size = 255, owner = 12 + name_size + 4, header = owner + name_size,
         prefix = header + 10, last = 16484 };
  static uint8_t input[prefix + last + 1];
  memcpy(input, response, 12);
  for (size_t i = 0; i < name_size - 1; i += 2) {
    input[12 + i] = 1;
    input[owner + i] = 1;
  }
  input[owner - 3] = 1;
  input[owner - 1] = 1;
  input[owner + 8] = 3;
  input[header + 1] = 16;
  input[header + 3] = 1;
  for (size_t i = 0; i < last; i += 256) input[prefix + i] = 255;
  for (size_t size = last + 1; size >= last; --size) {
    /* The trial uses bytes 10 and 11 of the owner. */
    size_t trial = prefix + size - owner - 12;
    input[owner + 10] = trial >> 8;
    input[owner + 11] = trial & 255;
    input[prefix - 2] = size >> 8;
    input[prefix - 1] = size & 255;
    input[prefix + last / 256 * 256] = size % 256 - 1;
    enum ism_parser_result status = ism_parser_parse(workspace, input, sizeof input, prefix + size);
    if (size > last) {
      assert(status == ISM_PARSER_EXHAUSTED && !workspace->packet && !workspace->used);
    } else {
      assert(status == ISM_PARSER_OK && workspace->used == 2097128);
      assert(workspace->packet->answers->tag == Prims_Cons);
      const DNS_Protocol_resource_record *answer = &workspace->packet->answers->hd;
      assert(answer->rdata.length == size && memcmp(answer->rdata.data, input + prefix, size) == 0);
      ism_parser_release(workspace);
    }
  }
}

static void caller_cleanup(void *context)
{
  unsigned *calls = context;
  ++*calls;
}

static void check_error_paths(struct ism_parser_workspace *workspace)
{
  static const uint8_t nonroot_opt[] = {
    0x12, 0x34, 1, 0, 0, 0, 0, 0, 0, 0, 0, 1,
    1, 'x', 0, 0, 41, 4, 208, 0, 0, 0, 0, 0, 0
  };
  uint8_t input[sizeof nonroot_opt];
  memcpy(input, nonroot_opt, sizeof input);
  unsigned calls = 0;
  size_t capacity = workspace->capacity;
  pthread_cleanup_push(caller_cleanup, &calls);
  workspace->capacity = 0;
  assert(ism_parser_parse(workspace, input, sizeof input, sizeof input) == ISM_PARSER_EXHAUSTED);
  assert(!workspace->packet && !workspace->used && calls == 0);
  workspace->capacity = capacity;
  assert(ism_parser_parse(workspace, input, sizeof input, sizeof input) == ISM_PARSER_REJECTED);
  assert(!workspace->packet && !workspace->used && calls == 0);
  assert(memcmp(input, nonroot_opt, sizeof input) == 0);
  pthread_cleanup_pop(1);
  assert(calls == 1);
}

int main(void)
{
  uint8_t input[sizeof response];
  memcpy(input, response, sizeof input);
  uint8_t *storage = malloc(ISM_PARSER_WORKSPACE_LIMIT + 1);
  assert(storage);
  struct ism_parser_workspace first = { .storage = storage, .capacity = ISM_PARSER_WORKSPACE_LIMIT };
  assert(ism_parser_parse(&first, input, sizeof input, sizeof input) == ISM_PARSER_OK);
  size_t required = first.used;
  check_packet(&first);
  assert(required > 1 && required < first.capacity);
  assert(ism_parser_parse(&first, input, sizeof input, sizeof input) == ISM_PARSER_INVALID_ARGUMENT);
  assert(first.used == required);
  check_packet(&first);

  struct ism_parser_workspace second = { .storage = malloc(required), .capacity = required };
  assert(second.storage);
  assert(ism_parser_parse(&second, input, sizeof input, sizeof input) == ISM_PARSER_OK);
  assert(second.used == required);
  memset(input, 0, sizeof input);
  check_packet(&first);
  check_packet(&second);
  ism_parser_release(&first);
  assert(!first.packet && !first.used);
  memcpy(input, response, sizeof input);

  for (size_t capacity = 0; capacity < required; ++capacity) {
    first.capacity = capacity;
    storage[capacity] = 0xa5;
    assert(ism_parser_parse(&first, input, sizeof input, sizeof input) == ISM_PARSER_EXHAUSTED);
    assert(!first.packet && !first.used && storage[capacity] == 0xa5);
    assert(memcmp(input, response, sizeof input) == 0);
  }
  first.capacity = required;
  assert(ism_parser_parse(&first, input, sizeof input, sizeof input) == ISM_PARSER_OK);
  check_packet(&first);
  ism_parser_release(&first);
  memset(storage, 0, required);
  check_packet(&second);
  ism_parser_release(&second);
  free(second.storage);

  assert(ism_parser_parse(&first, input, sizeof input, 0) == ISM_PARSER_REJECTED);
  assert(!first.packet && !first.used);
  assert(ism_parser_parse(&first, input, sizeof input, sizeof input + 1) == ISM_PARSER_INVALID_ARGUMENT);
  assert(ism_parser_parse(&first, storage, required, sizeof input) == ISM_PARSER_INVALID_ARGUMENT);
  assert(ism_parser_parse(&first, (uint8_t *)&first, sizeof first, 0) == ISM_PARSER_INVALID_ARGUMENT);
  first.storage = storage + 1;
  assert(ism_parser_parse(&first, input, sizeof input, sizeof input) == ISM_PARSER_INVALID_ARGUMENT);
  first.storage = &first;
  assert(ism_parser_parse(&first, input, sizeof input, sizeof input) == ISM_PARSER_INVALID_ARGUMENT);
  first.storage = storage;
  first.capacity = ISM_PARSER_WORKSPACE_LIMIT + 1;
  assert(ism_parser_parse(&first, input, sizeof input, sizeof input) == ISM_PARSER_INVALID_ARGUMENT);
  assert(!first.packet && !first.used && memcmp(input, response, sizeof input) == 0);

  static uint8_t maximum[ISM_SHELL_STREAM_BUFFER_SIZE + 1];
  first.capacity = required;
  assert(ism_parser_parse(&first, maximum, sizeof maximum, sizeof maximum) == ISM_PARSER_INVALID_ARGUMENT);
  assert(ism_parser_parse(&first, maximum, sizeof maximum, sizeof maximum - 1) == ISM_PARSER_EXHAUSTED);
  assert(!first.packet && !first.used);
  first.capacity = ISM_PARSER_WORKSPACE_LIMIT;
  assert(ism_parser_parse(&first, maximum, sizeof maximum, sizeof maximum - 1) == ISM_PARSER_REJECTED);
  assert(!first.packet && !first.used);
  check_error_paths(&first);
  check_name_depth(&first);
  check_txt_boundary(&first);
  check_opaque_payload(&first);
  check_edns_options(&first);
  free(storage);
  printf("Workspace bytes for the reference response: %zu\n", required);
  return 0;
}

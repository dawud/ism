#include "parser_workspace.h"
#include "parser_workspace_memory.h"
#include "parser_everparse.h"
#include "pulse_response_ranges.h"
#include "../../shell/ism_shell_limits.h"
#include <setjmp.h>
#include <stdalign.h>

struct parse_scope {
  struct ism_parser_workspace *workspace;
  jmp_buf exhausted;
};

static _Thread_local struct parse_scope *active;

void *ism_parser_workspace_alloc(size_t size)
{
  struct ism_parser_workspace *workspace = active->workspace;
  size_t remaining = workspace->capacity - workspace->used;
  size_t alignment = alignof(max_align_t);
  size_t padding = (alignment - workspace->used % alignment) % alignment;
  if (padding > remaining || size > remaining - padding)
    longjmp(active->exhausted, 1);

  size_t start = workspace->used + padding;
  workspace->used = start + size;
  return (unsigned char *)workspace->storage + start;
}

void ism_parser_release(struct ism_parser_workspace *workspace)
{
  workspace->packet = NULL;
  workspace->used = 0;
}

enum ism_parser_result ism_parser_parse(struct ism_parser_workspace *workspace,
                                        uint8_t *input, size_t input_capacity, size_t length)
{
  if (!workspace || (uintptr_t)workspace % alignof(struct ism_parser_workspace) ||
      !ism_response_disjoint(workspace, sizeof *workspace, input, input_capacity) ||
      length > input_capacity || length > ISM_SHELL_STREAM_BUFFER_SIZE)
    return ISM_PARSER_INVALID_ARGUMENT;

  if (workspace->capacity > ISM_PARSER_WORKSPACE_LIMIT || workspace->packet || workspace->used ||
      (uintptr_t)workspace->storage % alignof(max_align_t) ||
      !ism_response_disjoint(workspace->storage, workspace->capacity, workspace, sizeof *workspace) ||
      !ism_response_disjoint(workspace->storage, workspace->capacity, input, input_capacity))
    return ISM_PARSER_INVALID_ARGUMENT;

  struct parse_scope scope = { .workspace = workspace };
  struct parse_scope *previous = active;
  active = &scope;
  if (setjmp(scope.exhausted)) {
    active = previous;
    ism_parser_release(workspace);
    return ISM_PARSER_EXHAUSTED;
  }

  FStar_Pervasives_Native_option__DNS_Protocol_dns_packet result =
    DNS_Migration_PulseParser_parse_dns_packet_buffer(NULL, ism_parser_validate, input, (uint32_t)length);
  if (result.tag == FStar_Pervasives_Native_None) {
    active = previous;
    ism_parser_release(workspace);
    return ISM_PARSER_REJECTED;
  }

  DNS_Protocol_dns_packet *packet = ism_parser_workspace_alloc(sizeof *packet);
  *packet = result.v;
  active = previous;
  workspace->packet = packet;
  return ISM_PARSER_OK;
}

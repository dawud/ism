#define _GNU_SOURCE
#include "parser_worker.h"
#include "parser_workspace.h"
#include "ism_pulse_worker.h"
#include "ism_shell_limits.h"
#include "pulse_response_ranges.h"
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>

#if !defined(__linux__) || !defined(__x86_64__) || defined(__ILP32__)
#error "The stack check requires x86-64 Linux."
#endif

static atomic_flag reserved = ATOMIC_FLAG_INIT;

static size_t available_stack(void)
{
  pthread_attr_t attr;
  void *base;
  size_t size, guard;
  if (pthread_getattr_np(pthread_self(), &attr) != 0) return 0;
  bool valid = pthread_attr_getstack(&attr, &base, &size) == 0 &&
               pthread_attr_getguardsize(&attr, &guard) == 0;
  if (pthread_attr_destroy(&attr) != 0 || !valid ||
      !ism_response_range_ok(base, size) || guard >= size) return 0;

  /* The stack grows toward lower addresses. Exclude the guard and reserve 16 KiB for the platform. */
  uintptr_t sp;
  __asm__ volatile ("movq %%rsp, %0" : "=r"(sp) : : "memory");
  uintptr_t low = (uintptr_t)base + guard;
  return sp > low && sp <= (uintptr_t)base + size ? sp - low : 0;
}

uint8_t ism_parser_worker_parse(uint8_t *request, uint32_t length)
{
  if (length > ISM_SHELL_STREAM_BUFFER_SIZE || !ism_response_range_ok(request, length) ||
      atomic_flag_test_and_set_explicit(&reserved, memory_order_acquire))
    return ISM_PULSE_PARSE_UNAVAILABLE;

  struct ism_parser_workspace workspace = {
    .storage = malloc(ISM_PARSER_WORKSPACE_LIMIT), .capacity = ISM_PARSER_WORKSPACE_LIMIT
  };
  size_t available = workspace.storage ? available_stack() : 0;
  enum ism_parser_result result = ISM_PARSER_EXHAUSTED;
  if (available >= ISM_PARSER_STACK_REQUIRED + ISM_PARSER_STACK_RESERVE) {
    result = ism_parser_parse(&workspace, request, length, length);
    ism_parser_release(&workspace);
  }
  free(workspace.storage);
  atomic_flag_clear_explicit(&reserved, memory_order_release);

  if (result == ISM_PARSER_OK) {
    ism_parser_worker_observe(length, available - ISM_PARSER_STACK_RESERVE);
    return ISM_PULSE_PARSE_ACCEPT;
  }
  return result == ISM_PARSER_REJECTED ? ISM_PULSE_PARSE_REJECT : ISM_PULSE_PARSE_UNAVAILABLE;
}

#include "parser_smoke_memory.h"
#include <stdint.h>
#include <assert.h>
#include <stdlib.h>

struct allocation {
  struct allocation *next;
  max_align_t data[];
};

static struct allocation *allocations;
static size_t used;

size_t ism_parser_smoke_used(void)
{
  return used;
}

void *ism_parser_smoke_alloc(size_t size)
{
  assert(size <= SIZE_MAX - sizeof(struct allocation));
  struct allocation *entry = malloc(sizeof *entry + size);
  if (!entry) abort();
  /* Count the aligned storage before each allocation. Exclude the test allocator's linked list. */
  size_t alignment = _Alignof(max_align_t);
  size_t padding = (alignment - used % alignment) % alignment;
  assert(used <= SIZE_MAX - padding && size <= SIZE_MAX - used - padding);
  used += padding + size;
  entry->next = allocations;
  allocations = entry;
  return entry->data;
}

void ism_parser_smoke_release(void)
{
  used = 0;
  while (allocations) {
    struct allocation *next = allocations->next;
    free(allocations);
    allocations = next;
  }
}

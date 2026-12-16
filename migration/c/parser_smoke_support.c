#include "parser_smoke_memory.h"
#include <stdint.h>
#include <assert.h>
#include <stdlib.h>

struct allocation {
  struct allocation *next;
  max_align_t data[];
};

static struct allocation *allocations;

void *ism_parser_smoke_alloc(size_t size)
{
  assert(size <= SIZE_MAX - sizeof(struct allocation));
  struct allocation *entry = malloc(sizeof *entry + size);
  if (!entry) abort();
  entry->next = allocations;
  allocations = entry;
  return entry->data;
}

void ism_parser_smoke_release(void)
{
  while (allocations) {
    struct allocation *next = allocations->next;
    free(allocations);
    allocations = next;
  }
}

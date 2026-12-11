#include "parser_smoke_memory.h"
#include "DNS_Protocol_Payload.h"
#include <assert.h>
#include <limits.h>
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

FStar_Bytes_bytes FStar_Bytes_empty_bytes = {0, NULL};

FStar_Bytes_bytes DNS_Protocol_Payload_bytes_of_payload(uint32_t len, Prims_list__uint8_t *data)
{
  char *result = ism_parser_smoke_alloc(len);
  for (uint32_t i = 0; i < len; ++i, data = data->tl) {
    assert(data && data->tag == Prims_Cons);
    ((uint8_t *)result)[i] = data->hd;
  }
  assert(data && data->tag == Prims_Nil);
  return (FStar_Bytes_bytes){len, result};
}

krml_checked_int_t FStar_Int_mul(krml_checked_int_t width, krml_checked_int_t a, krml_checked_int_t b)
{
  (void)width;
  RETURN_OR((int64_t)a * b);
}

krml_checked_int_t Prims_op_Division(krml_checked_int_t a, krml_checked_int_t b)
{
  assert(a >= 0 && b > 0);
  return a / b;
}

krml_checked_int_t Prims_op_Modulus(krml_checked_int_t a, krml_checked_int_t b)
{
  assert(a >= 0 && b > 0);
  return a % b;
}

uint8_t FStar_UInt8_uint_to_t(krml_checked_int_t n)
{
  assert(n >= 0 && n <= UINT8_MAX);
  return (uint8_t)n;
}

uint32_t FStar_Int_Cast_uint8_to_uint32(uint8_t n)
{
  return n;
}

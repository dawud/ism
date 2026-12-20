#include "DNS_Protocol_Payload.h"
#include <assert.h>
#include <limits.h>

FStar_Bytes_bytes FStar_Bytes_empty_bytes = {0, NULL};

static FStar_Bytes_bytes copy_payload(uint32_t len, Prims_list__uint8_t *data, bool exact)
{
  char *result = len ? KRML_HOST_MALLOC(len) : NULL;
  for (uint32_t i = 0; i < len; ++i, data = data->tl) {
    assert(data && data->tag == Prims_Cons);
    ((uint8_t *)result)[i] = data->hd;
  }
  if (exact)
    assert(data && data->tag == Prims_Nil);
  return (FStar_Bytes_bytes){len, result};
}

FStar_Bytes_bytes DNS_Protocol_Payload_bytes_of_payload(uint32_t len, Prims_list__uint8_t *data)
{
  return copy_payload(len, data, true);
}

FStar_Bytes_bytes DNS_Protocol_Payload_bytes_of_prefix(uint32_t len, Prims_list__uint8_t *data)
{
  /* The adapter copies the declared prefix. Another record can follow it. */
  return copy_payload(len, data, false);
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

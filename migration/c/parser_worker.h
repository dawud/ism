#ifndef ISM_PARSER_WORKER_H
#define ISM_PARSER_WORKER_H

#include <stddef.h>
#include <stdint.h>

#define ISM_PARSER_STACK_REQUIRED (64U * 1024U)
#define ISM_PARSER_STACK_RESERVE (16U * 1024U)

uint32_t ism_parser_worker_prepare(
  uint8_t *request, size_t request_capacity, uint32_t length,
  uint8_t *destination, size_t destination_capacity, uint32_t capacity);

/* The worker reports each successful parse to the test. The test reads the result after MsQuic stops. */
void ism_parser_worker_observe(uint32_t length, size_t available);

#endif

#ifndef ISM_PARSER_WORKER_H
#define ISM_PARSER_WORKER_H

#include <stddef.h>
#include <stdint.h>

#define ISM_PARSER_STACK_REQUIRED (64U * 1024U)
#define ISM_PARSER_STACK_RESERVE (16U * 1024U)

uint8_t ism_parser_worker_parse(uint8_t *request, uint32_t length);

/* The worker reports each successful parse to the test. The test reads the result after MsQuic stops. */
void ism_parser_worker_observe(uint32_t length, size_t available);

#endif

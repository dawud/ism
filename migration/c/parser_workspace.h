#ifndef ISM_PARSER_WORKSPACE_H
#define ISM_PARSER_WORKSPACE_H

#include <stddef.h>
#include <stdint.h>

#define ISM_PARSER_WORKSPACE_LIMIT (2U * 1024U * 1024U)

struct DNS_Protocol_dns_packet_s;

struct ism_parser_workspace {
  void *storage;
  size_t capacity;
  const struct DNS_Protocol_dns_packet_s *packet;
  size_t used;
};

enum ism_parser_result {
  ISM_PARSER_OK,
  ISM_PARSER_INVALID_ARGUMENT,
  ISM_PARSER_REJECTED,
  ISM_PARSER_EXHAUSTED
};

enum ism_parser_result ism_parser_parse(struct ism_parser_workspace *workspace,
                                        uint8_t *input, size_t input_capacity, size_t length);
void ism_parser_release(struct ism_parser_workspace *workspace);

#endif

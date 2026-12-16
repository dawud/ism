#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef ISM_PARSER_WORKSPACE
#include "parser_workspace.h"
#else
#include "parser_smoke_memory.h"
#endif
#ifdef ISM_PULSE_PARSER
#include "parser_everparse.h"
#include "../../shell/ism_shell_limits.h"
#else
#include "DNS_Protocol_Parser.h"
#endif

static void print_name(DNS_Name_qname_gc *name)
{
  for (; name->tag == Prims_Cons; name = name->tl) {
    putchar('.');
    for (Prims_list__uint8_t *byte = name->hd; byte->tag == Prims_Cons; byte = byte->tl)
      printf("%02x", (unsigned)byte->hd);
  }
  putchar('/');
}

static void print_type(DNS_Protocol_qtype type)
{
  printf("%u,", (unsigned)type.tag);
  if (type.tag == DNS_Protocol_UNKNOWN) printf("%u,", (unsigned)type._0);
}

static void print_records(Prims_list__DNS_Protocol_resource_record *records)
{
  putchar('[');
  for (; records->tag == Prims_Cons; records = records->tl) {
    DNS_Protocol_resource_record r = records->hd;
    print_name(r.name);
    print_type(r.rtype);
    printf("%u,%u,%u,", (unsigned)r.rclass, (unsigned)r.ttl, (unsigned)r.rdlen);
    assert(r.rdata.length == r.rdlen);
    for (uint32_t i = 0; i < r.rdata.length; ++i)
      printf("%02x", (unsigned)(uint8_t)r.rdata.data[i]);
    putchar(';');
  }
  putchar(']');
}

static void print_packet(DNS_Protocol_dns_packet p)
{
  DNS_Protocol_header h = p.header;
  DNS_Protocol_dns_flags f = h.flags;
  printf("packet %u,%d,%u,%d,%d,%d,%d,%d,%d,%d,%u,%u,%u,%u,%u ",
         h.id, f.qr, f.opcode, f.aa, f.tc, f.rd, f.ra, f.z, f.ad, f.cd, f.rcode,
         h.qdcount, h.ancount, h.nscount, h.arcount);
  for (Prims_list__DNS_Protocol_question *qs = p.questions; qs->tag == Prims_Cons; qs = qs->tl) {
    print_name(qs->hd.qname);
    print_type(qs->hd.qtype);
    printf("%u;", (unsigned)qs->hd.qclass);
  }
  print_records(p.answers);
  print_records(p.authorities);
  print_records(p.additionals);
  putchar('\n');
}

void DNSProtocolEverParseError(const char *structure, const char *field, const char *reason)
{
  (void)structure;
  (void)field;
  (void)reason;
}

uint8_t *parser_smoke_prefix;

#if defined(ISM_PULSE_PARSER) && !defined(ISM_PARSER_WORKSPACE)
static bool ghost_decision(DNS_Protocol_ParserModel_validator_kind kind, Prims_list__uint8_t *bytes)
{
  (void)kind;
  (void)bytes;
  abort();
}

static void check_input_copy(uint32_t pos, uint32_t stop)
{
  static uint8_t input[ISM_SHELL_STREAM_BUFFER_SIZE + 2];
  static uint8_t before[sizeof input];
  for (size_t i = 0; i < sizeof input; ++i)
    input[i] = (uint8_t)(i ^ (i >> 8));
  memcpy(before, input, sizeof input);

  Prims_list__uint8_t *bytes = DNS_Migration_PulseParser_read_range(input + 1, pos, stop);
  for (uint32_t i = pos; i < stop; ++i) {
    assert(bytes && bytes->tag == Prims_Cons && bytes->hd == before[i + 1]);
    bytes = bytes->tl;
  }
  assert(bytes && bytes->tag == Prims_Nil);
  assert(memcmp(before, input, sizeof input) == 0);
  ism_parser_smoke_release();
}
#endif

int main(int argc, char **argv)
{
#if defined(ISM_PULSE_PARSER) && !defined(ISM_PARSER_WORKSPACE)
  if (argc == 2 && strcmp(argv[1], "--check-input-copy") == 0) {
    check_input_copy(ISM_SHELL_STREAM_BUFFER_SIZE, ISM_SHELL_STREAM_BUFFER_SIZE);
    check_input_copy(127, 263);
    check_input_copy(0, ISM_SHELL_STREAM_BUFFER_SIZE);
    return 0;
  }
#else
  (void)argv;
#endif
  if (argc != 1) return 2;
  uint8_t input[1024], before[sizeof input];
  memset(input, 0xa5, sizeof input);
  parser_smoke_prefix = input + 1;
  size_t len = fread(parser_smoke_prefix, 1, sizeof input - 2, stdin);
  if (ferror(stdin) || getchar() != EOF) return 2;
  memcpy(before, input, sizeof input);
#ifdef ISM_PARSER_WORKSPACE
  struct ism_parser_workspace workspace = { .storage = malloc(ISM_PARSER_WORKSPACE_LIMIT),
                                            .capacity = ISM_PARSER_WORKSPACE_LIMIT };
  assert(workspace.storage);
  enum ism_parser_result status = ism_parser_parse(&workspace, parser_smoke_prefix, sizeof input - 2, len);
  assert(memcmp(before, input, sizeof input) == 0);
  if (status == ISM_PARSER_OK) print_packet(*workspace.packet);
  else { assert(status == ISM_PARSER_REJECTED); puts("none"); }
  ism_parser_release(&workspace);
  free(workspace.storage);
#else
#ifdef ISM_PULSE_PARSER
  FStar_Pervasives_Native_option__DNS_Protocol_dns_packet result =
    DNS_Migration_PulseParser_parse_dns_packet_buffer(ghost_decision, ism_parser_validate, parser_smoke_prefix, (uint32_t)len);
#else
  FStar_Pervasives_Native_option__DNS_Protocol_dns_packet result =
    DNS_Protocol_Parser_parse_dns_packet_buffer(parser_smoke_prefix, (uint32_t)len);
#endif
  assert(memcmp(before, input, sizeof input) == 0);
  if (result.tag == FStar_Pervasives_Native_Some) print_packet(result.v);
  else { assert(result.tag == FStar_Pervasives_Native_None); puts("none"); }
  ism_parser_smoke_release();
#endif
  return 0;
}

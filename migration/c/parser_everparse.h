#ifndef ISM_PARSER_EVERPARSE_H
#define ISM_PARSER_EVERPARSE_H
#include "DNS_Migration_PulseParser_DNS_Migration_ParserCall.h"

bool ism_parser_validate(uint8_t *input, uint32_t length,
                         DNS_Protocol_ParserModel_validator_kind kind, Prims_list__uint8_t *bytes);
#endif

#ifndef ISM_PARSER_SMOKE_MEMORY_H
#define ISM_PARSER_SMOKE_MEMORY_H

#include <stddef.h>

void *ism_parser_smoke_alloc(size_t size);
size_t ism_parser_smoke_used(void);
void ism_parser_smoke_release(void);
#define KRML_HOST_MALLOC ism_parser_smoke_alloc

#endif

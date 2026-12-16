#ifndef ISM_PARSER_WORKSPACE_MEMORY_H
#define ISM_PARSER_WORKSPACE_MEMORY_H

#include <stddef.h>

void *ism_parser_workspace_alloc(size_t size);
#define KRML_HOST_MALLOC ism_parser_workspace_alloc

#endif

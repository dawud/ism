PARSER_CANDIDATE_DIR = $(CANDIDATE_DIST_DIR)/parser-smoke
PARSER_STABLE_DIR = $(DIST_DIR)/parser-oracle
PARSER_BUNDLE = DNS_Migration_PulseParser_DNS_Migration_ParserCall
PARSER_MODEL_MODULES = Prims FStar.UInt FStar.Pervasives FStar.Seq.Base FStar.List.Tot.Base \
  FStar.Pervasives.Native FStar.UInt8 FStar.UInt16 FStar.UInt32 FStar.Int FStar.Bytes \
  DNS.Constants DNS.Protocol DNS.Name DNS.Protocol.Payload DNS.Protocol.OPT DNS.Protocol.ParserModel
PARSER_PRIVATE_MODULES = DNS.Constants,DNS.Name,DNS.Protocol,DNS.Protocol.OPT,DNS.Protocol.ParserModel
PARSER_KRML_FLAGS = -skip-compilation -ftail-calls -warn-error @2@4@11+15 -add-include '"krml/internal/compat.h"' \
  -library DNS.Protocol.Payload,FStar.Int
PARSER_CFLAGS = -std=c11 -O1 -D_DEFAULT_SOURCE -Werror=implicit-function-declaration \
  -I migration/c

PARSER_SMOKE_FLAGS = $(PARSER_CFLAGS) -include migration/c/parser_smoke_memory.h
PARSER_WORKSPACE_FLAGS = $(PARSER_CFLAGS) -include migration/c/parser_workspace_memory.h
PARSER_VALIDATOR_FLAGS = -std=c11 -O1 -D_DEFAULT_SOURCE -I $(EVERPARSE_OUT_DIR)

.PHONY: candidate-parser-extract parser-oracle-extract pulse-parser-everparse-check
candidate-parser-extract: candidate-parser-verify
	@mkdir -p $(PARSER_CANDIDATE_DIR)
	$(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) --warn_error +250 \
	  --cache_dir $(CANDIDATE_OBJ_DIR)/parser --odir $(PARSER_CANDIDATE_DIR) \
	  --include src/protocol $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) --codegen krml \
	  --extract '$(PARSER_MODEL_MODULES) DNS.Migration.PulseParser DNS.Migration.ParserCall Pulse.Lib.Pervasives' \
	  migration/DNS.Migration.ParserExtraction.fst
	$(FSTAR_HOME)/bin/krml $(PARSER_KRML_FLAGS) -tmpdir $(PARSER_CANDIDATE_DIR) \
	  -bundle 'DNS.Migration.PulseParser+DNS.Migration.ParserCall=$(PARSER_PRIVATE_MODULES),Pulse.Lib.Pervasives' \
	  $(PARSER_CANDIDATE_DIR)/out.krml
	$(CC) $(PARSER_SMOKE_FLAGS) -I $(FSTAR_HOME)/include/krml -I $(FSTAR_HOME)/lib/krml/dist/minimal \
	  -I $(PARSER_CANDIDATE_DIR) -c $(PARSER_CANDIDATE_DIR)/$(PARSER_BUNDLE).c -o $(PARSER_CANDIDATE_DIR)/parser.o
	$(CC) $(PARSER_WORKSPACE_FLAGS) $(PARSER_FRAME_FLAGS) -I $(FSTAR_HOME)/include/krml -I $(FSTAR_HOME)/lib/krml/dist/minimal \
	  -I $(PARSER_CANDIDATE_DIR) -c $(PARSER_CANDIDATE_DIR)/$(PARSER_BUNDLE).c -o $(PARSER_CANDIDATE_DIR)/workspace-parser.o

parser-oracle-extract: verify
	@mkdir -p $(PARSER_STABLE_DIR)
	$(FSTAR_HOME)/bin/fstar.exe $(FSTAR_OPTS) src/protocol/DNS.Protocol.Parser.fst
	$(FSTAR_HOME)/bin/fstar.exe $(FSTAR_OPTS) --odir $(PARSER_STABLE_DIR) --codegen krml \
	  --extract '$(PARSER_MODEL_MODULES) DNS.Protocol.Parser DNS.Protocol.Parser.EverParseRuntime' \
	  src/protocol/DNS.Protocol.Parser.fst
	$(KRML_HOME)/krml $(PARSER_KRML_FLAGS) -tmpdir $(PARSER_STABLE_DIR) \
	  -bundle 'DNS.Protocol.Parser=$(PARSER_PRIVATE_MODULES)' $(PARSER_STABLE_DIR)/out.krml

PARSER_SUPPORT = migration/c/parser_support.c shell/link_krml_compat_stubs.c shell/everparse_error.c
PARSER_TEST_SOURCES = migration/c/parser_differential.c migration/c/parser_smoke_support.c $(PARSER_SUPPORT)
PARSER_WORKSPACE_SOURCES = migration/c/parser_workspace.c migration/c/parser_everparse.c $(PARSER_SUPPORT)
PARSER_WORKSPACE_INCLUDES = -I $(PARSER_CANDIDATE_DIR) -I $(EVERPARSE_OUT_DIR) \
  -I "$$($(KRML_HOME)/krml -locate-include)" -I "$$($(KRML_HOME)/krml -locate-krmllib)/dist/minimal"
PARSER_TRACE = $(PARSER_STABLE_DIR)/trace
pulse-parser-everparse-check: parser-oracle-extract everparse-verify
	@mkdir -p $(PARSER_TRACE)
	python3 migration/parser_smoke.py trace $(EVERPARSE_OUT_DIR)/DNSProtocolWrapper.h $(PARSER_TRACE)
	$(CC) $(PARSER_VALIDATOR_FLAGS) -c $(EVERPARSE_OUT_DIR)/DNSProtocol.c -o $(PARSER_TRACE)/validators.o
	$(CC) $(PARSER_VALIDATOR_FLAGS) -c $(EVERPARSE_OUT_DIR)/DNSProtocolWrapper.c -o $(PARSER_TRACE)/wrappers.o
	$(CC) $(PARSER_VALIDATOR_FLAGS) -c $(PARSER_TRACE)/calls.c -o $(PARSER_TRACE)/calls.o
	$(CC) $(PARSER_SMOKE_FLAGS) -DISM_PULSE_PARSER -I $(PARSER_CANDIDATE_DIR) -I $(EVERPARSE_OUT_DIR) \
	  -I "$$($(KRML_HOME)/krml -locate-include)" -I "$$($(KRML_HOME)/krml -locate-krmllib)/dist/minimal" \
	  $(PARSER_TEST_SOURCES) migration/c/parser_everparse.c $(PARSER_CANDIDATE_DIR)/parser.o \
	  $(PARSER_TRACE)/validators.o $(PARSER_TRACE)/wrappers.o $(PARSER_TRACE)/calls.o \
	  @$(PARSER_TRACE)/link.rsp -o $(PARSER_STABLE_DIR)/pulse
	$(CC) $(PARSER_SMOKE_FLAGS) -I $(PARSER_STABLE_DIR) -I $(EVERPARSE_OUT_DIR) \
	  -I "$$($(KRML_HOME)/krml -locate-include)" -I "$$($(KRML_HOME)/krml -locate-krmllib)/dist/minimal" \
	  $(PARSER_TEST_SOURCES) $(PARSER_STABLE_DIR)/DNS_Protocol_Parser.c \
	  $(PARSER_TRACE)/validators.o $(PARSER_TRACE)/wrappers.o $(PARSER_TRACE)/calls.o \
	  @$(PARSER_TRACE)/link.rsp -o $(PARSER_STABLE_DIR)/stable
	(ulimit -s 256 && $(PARSER_STABLE_DIR)/pulse --check-input-copy)
	python3 migration/parser_smoke.py compare $(PARSER_STABLE_DIR)
	$(CC) $(PARSER_WORKSPACE_FLAGS) $(PARSER_WORKSPACE_INCLUDES) -DISM_PULSE_PARSER -DISM_PARSER_WORKSPACE \
	  migration/c/parser_differential.c $(PARSER_WORKSPACE_SOURCES) $(PARSER_CANDIDATE_DIR)/workspace-parser.o \
	  $(PARSER_TRACE)/validators.o $(PARSER_TRACE)/wrappers.o $(PARSER_TRACE)/calls.o \
	  @$(PARSER_TRACE)/link.rsp -o $(PARSER_STABLE_DIR)/workspace
	python3 migration/parser_smoke.py compare $(PARSER_STABLE_DIR) workspace
	python3 migration/parser_workspace.py $(PARSER_STABLE_DIR)
	$(CC) $(PARSER_WORKSPACE_FLAGS) $(PARSER_WORKSPACE_INCLUDES) migration/c/parser_workspace_test.c \
	  $(PARSER_WORKSPACE_SOURCES) $(PARSER_CANDIDATE_DIR)/workspace-parser.o \
	  $(PARSER_TRACE)/validators.o $(PARSER_TRACE)/wrappers.o -pthread -o $(PARSER_STABLE_DIR)/workspace-test
	(ulimit -s 64 && $(PARSER_STABLE_DIR)/workspace-test)

PARSER_STACK_DIR = $(PARSER_STABLE_DIR)/stack
PARSER_STACK_CANDIDATE = $(PARSER_CANDIDATE_DIR)
PARSER_STACK_FLAGS = -fstack-usage -fcallgraph-info=su
PARSER_RELEASE_FLAGS = $(PULSE_RUNTIME_CFLAGS) -pthread
PARSER_STACK_SOURCES = migration/c/parser_workspace_test.c $(PARSER_WORKSPACE_SOURCES)
PARSER_STACK_OBJECTS = $(addprefix $(PARSER_STACK_DIR)/,$(notdir $(PARSER_STACK_SOURCES:.c=.o))) \
  $(PARSER_STACK_CANDIDATE)/workspace-parser.o $(PARSER_STACK_DIR)/DNSProtocol.o $(PARSER_STACK_DIR)/DNSProtocolWrapper.o

.PHONY: candidate-parser-stack-frames pulse-parser-stack-assess
candidate-parser-stack-frames: PARSER_FRAME_FLAGS = $(PARSER_STACK_FLAGS)
candidate-parser-stack-frames: candidate-parser-extract
	@test "$$($(CC) -dumpmachine)" = x86_64-redhat-linux
	@mkdir -p $(PARSER_CANDIDATE_DIR)/release
	$(CC) $(PARSER_RELEASE_FLAGS) $(PARSER_STACK_FLAGS) -include migration/c/parser_workspace_memory.h \
	  -I $(FSTAR_HOME)/include/krml -I $(FSTAR_HOME)/lib/krml/dist/minimal -I $(PARSER_CANDIDATE_DIR) \
	  -c $(PARSER_CANDIDATE_DIR)/$(PARSER_BUNDLE).c -o $(PARSER_CANDIDATE_DIR)/release/workspace-parser.o
	sha256sum $(CANDIDATE_PARSER_FILES) Makefile migration/parser.mk migration/candidate.mk migration/runtime.mk migration/toolchain.lock \
	  migration/c/parser_workspace_memory.h $(PARSER_CANDIDATE_DIR)/$(PARSER_BUNDLE).c \
	  $(PARSER_CANDIDATE_DIR)/*.h $(PARSER_CANDIDATE_DIR)/internal/*.h \
	  $(PARSER_CANDIDATE_DIR)/workspace-parser.o $(PARSER_CANDIDATE_DIR)/workspace-parser.ci \
	  $(PARSER_CANDIDATE_DIR)/release/workspace-parser.o $(PARSER_CANDIDATE_DIR)/release/workspace-parser.ci \
	  > $(PARSER_CANDIDATE_DIR)/stack.sha256

.PHONY: pulse-parser-release-check
pulse-parser-release-check: private PARSER_STACK_DIR = $(PARSER_STABLE_DIR)/release
pulse-parser-release-check: private PARSER_STACK_CANDIDATE = $(PARSER_CANDIDATE_DIR)/release
pulse-parser-release-check: private PARSER_CFLAGS = $(PARSER_RELEASE_FLAGS) -I migration/c
pulse-parser-release-check: private PARSER_VALIDATOR_FLAGS = $(PARSER_RELEASE_FLAGS) -I $(EVERPARSE_OUT_DIR)
pulse-parser-release-check: private PARSER_STACK_CHECK = --release-binary $(PARSER_STACK_DIR)/workspace-test

pulse-parser-stack-assess pulse-parser-release-check: everparse-verify
	@test "$$($(CC) -dumpmachine)" = x86_64-redhat-linux
	sha256sum -c --quiet $(PARSER_CANDIDATE_DIR)/stack.sha256
	@mkdir -p $(PARSER_STACK_DIR)
	@set -e; for src in $(PARSER_STACK_SOURCES); do \
	  $(CC) $(PARSER_WORKSPACE_FLAGS) $(PARSER_WORKSPACE_INCLUDES) $(PARSER_STACK_FLAGS) \
	    -c $$src -o $(PARSER_STACK_DIR)/$$(basename $$src .c).o; \
	done
	@set -e; for src in DNSProtocol DNSProtocolWrapper; do \
	  $(CC) $(PARSER_VALIDATOR_FLAGS) $(PARSER_STACK_FLAGS) \
	    -c $(EVERPARSE_OUT_DIR)/$$src.c -o $(PARSER_STACK_DIR)/$$src.o; \
	done
	$(CC) $(PARSER_STACK_OBJECTS) -pthread -Wl,-z,now -o $(PARSER_STACK_DIR)/workspace-test
	python3 migration/parser_stack.py $(PARSER_STACK_CHECK) $(PARSER_STACK_OBJECTS:.o=.ci)
	(ulimit -s 64 && $(PARSER_STACK_DIR)/workspace-test)

include migration/parser_runtime.mk

PARSER_CANDIDATE_DIR = $(CANDIDATE_DIST_DIR)/parser-smoke
PARSER_STABLE_DIR = $(DIST_DIR)/parser-oracle
PARSER_BUNDLE = DNS_Migration_PulseParser_DNS_Migration_ParserCall
PARSER_MODEL_MODULES = Prims FStar.UInt FStar.Pervasives FStar.Seq.Base FStar.List.Tot.Base \
  FStar.Pervasives.Native FStar.UInt8 FStar.UInt16 FStar.UInt32 FStar.Int FStar.Bytes \
  DNS.Constants DNS.Protocol DNS.Name DNS.Protocol.Payload DNS.Protocol.OPT DNS.Protocol.ParserModel
PARSER_PRIVATE_MODULES = DNS.Constants,DNS.Name,DNS.Protocol,DNS.Protocol.OPT,DNS.Protocol.ParserModel
PARSER_KRML_FLAGS = -skip-compilation -warn-error @2@4@11+15 -add-include '"krml/internal/compat.h"' \
  -library DNS.Protocol.Payload,FStar.Int
PARSER_CFLAGS = -std=c11 -O1 -D_DEFAULT_SOURCE -Werror=implicit-function-declaration \
  -I migration/c -include migration/c/parser_smoke_memory.h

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
	$(CC) $(PARSER_CFLAGS) -I $(FSTAR_HOME)/include/krml -I $(FSTAR_HOME)/lib/krml/dist/minimal \
	  -I $(PARSER_CANDIDATE_DIR) -c $(PARSER_CANDIDATE_DIR)/$(PARSER_BUNDLE).c -o $(PARSER_CANDIDATE_DIR)/parser.o

parser-oracle-extract: verify
	@mkdir -p $(PARSER_STABLE_DIR)
	$(FSTAR_HOME)/bin/fstar.exe $(FSTAR_OPTS) src/protocol/DNS.Protocol.Parser.fst
	$(FSTAR_HOME)/bin/fstar.exe $(FSTAR_OPTS) --odir $(PARSER_STABLE_DIR) --codegen krml \
	  --extract '$(PARSER_MODEL_MODULES) DNS.Protocol.Parser DNS.Protocol.Parser.EverParseRuntime' \
	  src/protocol/DNS.Protocol.Parser.fst
	$(KRML_HOME)/krml $(PARSER_KRML_FLAGS) -tmpdir $(PARSER_STABLE_DIR) \
	  -bundle 'DNS.Protocol.Parser=$(PARSER_PRIVATE_MODULES)' $(PARSER_STABLE_DIR)/out.krml

PARSER_TEST_SOURCES = migration/c/parser_differential.c migration/c/parser_smoke_support.c shell/link_krml_compat_stubs.c
PARSER_TRACE = $(PARSER_STABLE_DIR)/trace
pulse-parser-everparse-check: parser-oracle-extract everparse-verify
	@mkdir -p $(PARSER_TRACE)
	python3 migration/parser_smoke.py trace $(EVERPARSE_OUT_DIR)/DNSProtocolWrapper.h $(PARSER_TRACE)
	$(CC) -std=c11 -O1 -D_DEFAULT_SOURCE -I $(EVERPARSE_OUT_DIR) -c $(EVERPARSE_OUT_DIR)/DNSProtocol.c -o $(PARSER_TRACE)/validators.o
	$(CC) -std=c11 -O1 -D_DEFAULT_SOURCE -I $(EVERPARSE_OUT_DIR) -c $(EVERPARSE_OUT_DIR)/DNSProtocolWrapper.c -o $(PARSER_TRACE)/wrappers.o
	$(CC) -std=c11 -O1 -D_DEFAULT_SOURCE -I $(EVERPARSE_OUT_DIR) -c $(PARSER_TRACE)/calls.c -o $(PARSER_TRACE)/calls.o
	$(CC) $(PARSER_CFLAGS) -DISM_PULSE_PARSER -I $(PARSER_CANDIDATE_DIR) -I $(EVERPARSE_OUT_DIR) \
	  -I "$$($(KRML_HOME)/krml -locate-include)" -I "$$($(KRML_HOME)/krml -locate-krmllib)/dist/minimal" \
	  $(PARSER_TEST_SOURCES) migration/c/parser_everparse.c $(PARSER_CANDIDATE_DIR)/parser.o \
	  $(PARSER_TRACE)/validators.o $(PARSER_TRACE)/wrappers.o $(PARSER_TRACE)/calls.o \
	  @$(PARSER_TRACE)/link.rsp -o $(PARSER_STABLE_DIR)/pulse
	$(CC) $(PARSER_CFLAGS) -I $(PARSER_STABLE_DIR) -I $(EVERPARSE_OUT_DIR) \
	  -I "$$($(KRML_HOME)/krml -locate-include)" -I "$$($(KRML_HOME)/krml -locate-krmllib)/dist/minimal" \
	  $(PARSER_TEST_SOURCES) $(PARSER_STABLE_DIR)/DNS_Protocol_Parser.c \
	  $(PARSER_TRACE)/validators.o $(PARSER_TRACE)/wrappers.o $(PARSER_TRACE)/calls.o \
	  @$(PARSER_TRACE)/link.rsp -o $(PARSER_STABLE_DIR)/stable
	(ulimit -s 256 && $(PARSER_STABLE_DIR)/pulse --check-input-copy)
	python3 migration/parser_smoke.py compare $(PARSER_STABLE_DIR)

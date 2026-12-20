PARSER_RUNTIME_DIR = dist/pulse-parser-runtime-$(FSTAR_VERSION)
PARSER_RUNTIME_FLAGS = $(PULSE_RUNTIME_FLAGS) -DISM_USE_PULSE_PARSER=1 -pthread
PARSER_RUNTIME_OBJECTS = $(filter-out $(PULSE_RUNTIME_OBJ_DIR)/link_%.o \
  $(addprefix $(PULSE_RUNTIME_OBJ_DIR)/,pulse_worker_adapter.o DNSProtocol.o DNSProtocolWrapper.o everparse_error.o),\
  $(PULSE_RUNTIME_CALLBACK_OBJECTS)) $(filter-out %/parser_workspace_test.o,$(PARSER_STACK_OBJECTS)) \
  $(PARSER_RUNTIME_DIR)/parser_worker.o $(PARSER_RUNTIME_DIR)/pulse_worker_adapter.o

.PHONY: pulse-parser-runtime-check pulse-parser-runtime-link
pulse-parser-runtime-check:
	$(MAKE) pulse-parser-runtime-link PULSE_INGRESS_ENABLED=1 PULSE_GUARDED_INGRESS_ENABLED=1

pulse-parser-runtime-link: private PARSER_STACK_DIR = $(PARSER_STABLE_DIR)/release
pulse-parser-runtime-link: private PARSER_STACK_CANDIDATE = $(PARSER_CANDIDATE_DIR)/release
pulse-parser-runtime-link: pulse-parser-release-check pulse-worker-runtime-check
	@mkdir -p $(PARSER_RUNTIME_DIR)
	$(CC) $(PARSER_RUNTIME_FLAGS) -c shell/pulse_worker_adapter.c -o $(PARSER_RUNTIME_DIR)/pulse_worker_adapter.o
	$(CC) $(PARSER_RUNTIME_FLAGS) -c migration/c/parser_worker.c -o $(PARSER_RUNTIME_DIR)/parser_worker.o
	$(CC) $(PARSER_RUNTIME_FLAGS) shell/msquic_stream_smoke.c $(PARSER_RUNTIME_OBJECTS) \
	  $(PULSE_RUNTIME_ARCHIVES) -Wl,-z,now $(MSQUIC_LDFLAGS) -o $(PARSER_RUNTIME_DIR)/stream-smoke
	python3 migration/parser_stack.py --server-binary $(PARSER_RUNTIME_DIR)/stream-smoke $(PARSER_STACK_OBJECTS:.o=.ci)
	$(CC) $(PARSER_RUNTIME_FLAGS) migration/c/parser_worker_test.c $(PARSER_RUNTIME_OBJECTS) \
	  $(PULSE_RUNTIME_ARCHIVES) -Wl,-z,now,--wrap=malloc,--wrap=pthread_getattr_np,--wrap=ism_parser_parse \
	  -o $(PARSER_RUNTIME_DIR)/worker-test
	$(PARSER_RUNTIME_DIR)/worker-test
	$(PARSER_RUNTIME_DIR)/stream-smoke $(MSQUIC_STREAM_CERT) $(MSQUIC_STREAM_KEY)

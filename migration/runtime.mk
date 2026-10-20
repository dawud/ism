PULSE_RUNTIME_DIR = dist/pulse-worker-runtime-$(FSTAR_VERSION)
PULSE_RUNTIME_OBJ_DIR = obj/pulse-worker-runtime-$(FSTAR_VERSION)
PULSE_RUNTIME_FLAGS = -std=c11 -O2 -D_DEFAULT_SOURCE -D_BSD_SOURCE -Wall -Wextra -Werror \
  -DISM_USE_PULSE_STREAM=1 -DISM_USE_PULSE_TABLE=1 -DISM_USE_PULSE_RESPONSE=1 \
  -DISM_USE_PULSE_SEND=1 -DISM_USE_PULSE_WORKER=1 -DISM_ENABLE_MSQUIC=1 \
  -I shell -I migration/c -I $(EVERPARSE_OUT_DIR) -I $(EVERPARSE_HOME)/src/3d/prelude $(MSQUIC_CFLAGS)
PULSE_RUNTIME_SOURCES = shell/ism_shell.c shell/pulse_stream_adapter.c shell/pulse_table_adapter.c \
  shell/pulse_response_adapter.c shell/pulse_send_adapter.c shell/pulse_worker_adapter.c \
  shell/msquic_adapter.c shell/msquic_runtime.c shell/msquic_connection_runtime.c shell/ism_event_queue.c \
  migration/c/ism_pulse_worker_everparse.c $(EVERPARSE_OUT_DIR)/DNSProtocol.c \
  $(EVERPARSE_OUT_DIR)/DNSProtocolWrapper.c shell/link_everparse_smoke.c \
  shell/link_shell_scaffold_smoke.c shell/link_msquic_adapter_smoke.c shell/link_msquic_runtime_smoke.c \
  shell/link_event_queue_smoke.c shell/link_proof_audit_smoke.c
PULSE_RUNTIME_TESTS = migration/c/pulse_runtime_link_smoke.c migration/c/pulse_send_runtime_smoke.c \
  migration/c/pulse_worker_runtime_smoke.c shell/msquic_connection_smoke.c shell/msquic_stream_smoke.c
PULSE_RUNTIME_OBJECTS = $(addprefix $(PULSE_RUNTIME_OBJ_DIR)/,$(notdir $(PULSE_RUNTIME_SOURCES:.c=.o)))
PULSE_RUNTIME_CALLBACK_OBJECTS = $(filter-out $(PULSE_RUNTIME_OBJ_DIR)/link_everparse_smoke.o,$(PULSE_RUNTIME_OBJECTS))
PULSE_RUNTIME_TEST_OBJECTS = $(addprefix $(PULSE_RUNTIME_OBJ_DIR)/,$(notdir $(PULSE_RUNTIME_TESTS:.c=.o)))
PULSE_RUNTIME_ARCHIVES = $(CANDIDATE_STREAM_ARCHIVE) $(CANDIDATE_TABLE_ARCHIVE) \
  $(CANDIDATE_RESPONSE_ARCHIVE) $(CANDIDATE_SEND_ARCHIVE) $(CANDIDATE_WORKER_ARCHIVE)
PULSE_RUNTIME_BINARIES = $(addprefix $(PULSE_RUNTIME_DIR)/,link-smoke send-runtime-smoke worker-runtime-smoke connection-smoke stream-smoke)

.PHONY: pulse-worker-runtime-check
pulse-worker-runtime-check: pulse-stream-artifacts-check pulse-table-artifacts-check \
  pulse-response-artifacts-check pulse-send-artifacts-check pulse-worker-artifacts-check everparse-generate
	@mkdir -p $(PULSE_RUNTIME_DIR) $(PULSE_RUNTIME_OBJ_DIR)
	@for source in $(PULSE_RUNTIME_SOURCES) $(PULSE_RUNTIME_TESTS); do \
	  name=$${source##*/}; name=$${name%.c}; \
	  $(CC) $(PULSE_RUNTIME_FLAGS) -MMD -MF $(PULSE_RUNTIME_OBJ_DIR)/$$name.d \
	    -c $$source -o $(PULSE_RUNTIME_OBJ_DIR)/$$name.o || exit $$?; \
	done
	python3 migration/check_worker_artifacts.py bridge --object $(PULSE_RUNTIME_OBJ_DIR)/ism_pulse_worker_everparse.o
	python3 migration/check_worker_artifacts.py selection --object $(PULSE_RUNTIME_OBJ_DIR)/ism_shell.o \
	  --adapter $(PULSE_RUNTIME_OBJ_DIR)/pulse_worker_adapter.o --transport $(PULSE_RUNTIME_OBJ_DIR)/msquic_adapter.o \
	  --queue $(PULSE_RUNTIME_OBJ_DIR)/ism_event_queue.o --bridge $(PULSE_RUNTIME_OBJ_DIR)/ism_pulse_worker_everparse.o
	python3 migration/check_response_artifacts.py selection --object $(PULSE_RUNTIME_OBJ_DIR)/ism_shell.o \
	  --adapter $(PULSE_RUNTIME_OBJ_DIR)/pulse_response_adapter.o --worker
	$(CC) $(PULSE_RUNTIME_OBJ_DIR)/pulse_runtime_link_smoke.o $(PULSE_RUNTIME_OBJECTS) $(PULSE_RUNTIME_ARCHIVES) -o $(PULSE_RUNTIME_DIR)/link-smoke
	$(CC) $(PULSE_RUNTIME_OBJ_DIR)/pulse_send_runtime_smoke.o $(PULSE_RUNTIME_OBJECTS) $(PULSE_RUNTIME_ARCHIVES) \
	  -Wl,--wrap=malloc,--wrap=calloc,--wrap=free -o $(PULSE_RUNTIME_DIR)/send-runtime-smoke
	$(CC) $(PULSE_RUNTIME_OBJ_DIR)/pulse_worker_runtime_smoke.o $(PULSE_RUNTIME_OBJECTS) $(PULSE_RUNTIME_ARCHIVES) \
	  -Wl,--wrap=ism_pulse_worker_prepare -o $(PULSE_RUNTIME_DIR)/worker-runtime-smoke
	$(CC) $(PULSE_RUNTIME_OBJ_DIR)/msquic_connection_smoke.o $(PULSE_RUNTIME_CALLBACK_OBJECTS) $(PULSE_RUNTIME_ARCHIVES) -o $(PULSE_RUNTIME_DIR)/connection-smoke
	$(CC) $(PULSE_RUNTIME_OBJ_DIR)/msquic_stream_smoke.o $(PULSE_RUNTIME_CALLBACK_OBJECTS) $(PULSE_RUNTIME_ARCHIVES) \
	  $(MSQUIC_LDFLAGS) -pthread -o $(PULSE_RUNTIME_DIR)/stream-smoke
	python3 migration/check_runtime_independence.py \
	  --dependencies $(PULSE_RUNTIME_OBJECTS:.o=.d) $(PULSE_RUNTIME_TEST_OBJECTS:.o=.d) --binary $(PULSE_RUNTIME_BINARIES)
	$(PULSE_RUNTIME_DIR)/link-smoke
	$(PULSE_RUNTIME_DIR)/send-runtime-smoke
	$(PULSE_RUNTIME_DIR)/worker-runtime-smoke
	$(PULSE_RUNTIME_DIR)/connection-smoke
	$(PULSE_RUNTIME_DIR)/stream-smoke $(MSQUIC_STREAM_CERT) $(MSQUIC_STREAM_KEY)

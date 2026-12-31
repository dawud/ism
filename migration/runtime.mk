PULSE_RUNTIME_KIND = $(if $(filter 1,$(PULSE_GUARDED_INGRESS_ENABLED)),guarded-ingress,$(if $(filter 1,$(PULSE_INGRESS_ENABLED)),ingress,worker))
ifeq ($(ISM_BACKEND),pulse)
PULSE_RUNTIME_DIR = $(DIST_DIR)/runtime
PULSE_RUNTIME_OBJ_DIR = $(OBJ_DIR)/runtime
else
PULSE_RUNTIME_DIR = dist/pulse-$(PULSE_RUNTIME_KIND)-runtime-$(FSTAR_VERSION)
PULSE_RUNTIME_OBJ_DIR = obj/pulse-$(PULSE_RUNTIME_KIND)-runtime-$(FSTAR_VERSION)
endif
PULSE_RUNTIME_CFLAGS = -std=c11 -O2 -D_DEFAULT_SOURCE -D_BSD_SOURCE -Wall -Wextra -Werror
PULSE_RUNTIME_FLAGS = $(PULSE_RUNTIME_CFLAGS) \
  -DISM_USE_PULSE_STREAM=1 -DISM_USE_PULSE_TABLE=1 -DISM_USE_PULSE_RESPONSE=1 \
  -DISM_USE_PULSE_SEND=1 -DISM_USE_PULSE_WORKER=1 -DISM_ENABLE_MSQUIC=1 \
  $(if $(filter 1,$(PULSE_INGRESS_ENABLED)),-DISM_USE_PULSE_INGRESS=1) \
  $(if $(filter 1,$(PULSE_GUARDED_INGRESS_ENABLED)),-DISM_USE_PULSE_GUARDED_INGRESS=1) \
  -I shell -I migration/c -I $(EVERPARSE_OUT_DIR) -I $(EVERPARSE_HOME)/src/3d/prelude $(MSQUIC_CFLAGS)
PULSE_RUNTIME_SOURCES = shell/ism_shell.c shell/pulse_stream_adapter.c shell/pulse_table_adapter.c \
  shell/pulse_response_adapter.c shell/pulse_send_adapter.c shell/pulse_worker_adapter.c \
  shell/msquic_adapter.c shell/msquic_runtime.c shell/msquic_connection_runtime.c shell/ism_event_queue.c \
  migration/c/ism_pulse_worker_everparse.c $(EVERPARSE_OUT_DIR)/DNSProtocol.c \
  $(EVERPARSE_OUT_DIR)/DNSProtocolWrapper.c shell/everparse_error.c shell/link_everparse_smoke.c \
  shell/link_shell_scaffold_smoke.c shell/link_msquic_adapter_smoke.c shell/link_msquic_runtime_smoke.c \
  shell/link_event_queue_smoke.c shell/link_proof_audit_smoke.c
PULSE_RUNTIME_TESTS = migration/c/pulse_runtime_link_smoke.c migration/c/pulse_send_runtime_smoke.c \
  migration/c/pulse_worker_runtime_smoke.c shell/msquic_connection_smoke.c shell/msquic_stream_smoke.c \
  $(if $(filter 1,$(PULSE_INGRESS_ENABLED)),migration/c/pulse_ingress_runtime_smoke.c) \
  $(if $(filter 1,$(PULSE_GUARDED_INGRESS_ENABLED)),migration/c/pulse_guarded_ingress_runtime_smoke.c)
PULSE_RUNTIME_OBJECTS = $(addprefix $(PULSE_RUNTIME_OBJ_DIR)/,$(notdir $(PULSE_RUNTIME_SOURCES:.c=.o)))
PULSE_RUNTIME_CALLBACK_OBJECTS = $(filter-out $(PULSE_RUNTIME_OBJ_DIR)/link_%.o,$(PULSE_RUNTIME_OBJECTS))
PULSE_RUNTIME_TEST_OBJECTS = $(addprefix $(PULSE_RUNTIME_OBJ_DIR)/,$(notdir $(PULSE_RUNTIME_TESTS:.c=.o)))
PULSE_RUNTIME_ARCHIVES = $(if $(filter 1,$(PULSE_INGRESS_ENABLED)),$(CANDIDATE_INGRESS_ARCHIVE),$(CANDIDATE_STREAM_ARCHIVE)) $(CANDIDATE_TABLE_ARCHIVE) \
  $(CANDIDATE_RESPONSE_ARCHIVE) $(CANDIDATE_SEND_ARCHIVE) $(CANDIDATE_WORKER_ARCHIVE)
PULSE_RUNTIME_BINARIES = $(addprefix $(PULSE_RUNTIME_DIR)/,link-smoke send-runtime-smoke worker-runtime-smoke connection-smoke stream-smoke $(if $(filter 1,$(PULSE_INGRESS_ENABLED)),ingress-runtime-smoke) $(if $(filter 1,$(PULSE_GUARDED_INGRESS_ENABLED)),guarded-ingress-runtime-smoke))

PULSE_RUNTIME_CHECKS = pulse-stream-artifacts-check pulse-table-artifacts-check \
  pulse-response-artifacts-check pulse-send-artifacts-check pulse-worker-artifacts-check \
  $(if $(filter 1,$(PULSE_INGRESS_ENABLED)),pulse-ingress-artifacts-check)

ifeq ($(ISM_BACKEND),pulse)
.PHONY: pulse-runtime-artifacts
pulse-runtime-artifacts: extract
	$(MAKE) $(PULSE_RUNTIME_CHECKS)
pulse-runtime-compile: pulse-runtime-artifacts
c-compile-smoke: pulse-runtime-compile
msquic-runtime-compile-smoke: pulse-runtime-compile
	$(CC) $(PULSE_RUNTIME_FLAGS) -fsyntax-only shell/msquic_runtime.c shell/msquic_connection_runtime.c
c-link-smoke: pulse-runtime-link-test
msquic-runtime-connection-smoke: pulse-runtime-connection-test
msquic-runtime-stream-smoke: pulse-runtime-stream-test
else
pulse-runtime-compile: $(PULSE_RUNTIME_CHECKS)
endif

.PHONY: pulse-worker-runtime-check pulse-runtime-compile pulse-runtime-link \
  pulse-runtime-link-test pulse-runtime-connection-test pulse-runtime-stream-test
pulse-worker-runtime-check: pulse-runtime-link-test pulse-runtime-connection-test pulse-runtime-stream-test

pulse-runtime-compile: everparse-generate
	@mkdir -p $(PULSE_RUNTIME_DIR) $(PULSE_RUNTIME_OBJ_DIR)
	@for source in $(PULSE_RUNTIME_SOURCES) $(PULSE_RUNTIME_TESTS); do \
	  name=$${source##*/}; name=$${name%.c}; \
	  $(CC) $(PULSE_RUNTIME_FLAGS) -MMD -MF $(PULSE_RUNTIME_OBJ_DIR)/$$name.d \
	    -c $$source -o $(PULSE_RUNTIME_OBJ_DIR)/$$name.o || exit $$?; \
	done
	python3 migration/check_worker_artifacts.py bridge --object $(PULSE_RUNTIME_OBJ_DIR)/ism_pulse_worker_everparse.o
	python3 migration/check_table_artifacts.py selection --object $(PULSE_RUNTIME_OBJ_DIR)/ism_shell.o \
	  --adapter $(PULSE_RUNTIME_OBJ_DIR)/pulse_table_adapter.o
	python3 migration/check_send_artifacts.py selection \
	  $(if $(filter 1,$(PULSE_GUARDED_INGRESS_ENABLED)),--guarded-ingress) \
	  --object $(PULSE_RUNTIME_OBJ_DIR)/ism_shell.o --adapter $(PULSE_RUNTIME_OBJ_DIR)/pulse_send_adapter.o \
	  --transport $(PULSE_RUNTIME_OBJ_DIR)/msquic_adapter.o --runtime $(PULSE_RUNTIME_OBJ_DIR)/msquic_runtime.o \
	  --queue $(PULSE_RUNTIME_OBJ_DIR)/ism_event_queue.o
	python3 migration/check_worker_artifacts.py selection --object $(PULSE_RUNTIME_OBJ_DIR)/ism_shell.o \
	  --adapter $(PULSE_RUNTIME_OBJ_DIR)/pulse_worker_adapter.o --transport $(PULSE_RUNTIME_OBJ_DIR)/msquic_adapter.o \
	  --queue $(PULSE_RUNTIME_OBJ_DIR)/ism_event_queue.o --bridge $(PULSE_RUNTIME_OBJ_DIR)/ism_pulse_worker_everparse.o
	python3 migration/check_response_artifacts.py selection --object $(PULSE_RUNTIME_OBJ_DIR)/ism_shell.o \
	  --adapter $(PULSE_RUNTIME_OBJ_DIR)/pulse_response_adapter.o --worker
ifeq ($(PULSE_INGRESS_ENABLED),1)
	python3 migration/check_ingress_artifacts.py selection --object $(PULSE_RUNTIME_OBJ_DIR)/ism_shell.o \
	  --adapter $(PULSE_RUNTIME_OBJ_DIR)/pulse_stream_adapter.o \
	  --runtime $(PULSE_RUNTIME_OBJ_DIR)/msquic_runtime.o --queue $(PULSE_RUNTIME_OBJ_DIR)/ism_event_queue.o
endif

pulse-runtime-link: pulse-runtime-compile
ifeq ($(PULSE_INGRESS_ENABLED),1)
	$(CC) $(PULSE_RUNTIME_OBJ_DIR)/pulse_ingress_runtime_smoke.o $(PULSE_RUNTIME_OBJECTS) $(PULSE_RUNTIME_ARCHIVES) \
	  -Wl,--wrap=ism_pulse_ingress_fragment,--wrap=ism_pulse_ingress_abi_version \
	  $(if $(filter 1,$(PULSE_GUARDED_INGRESS_ENABLED)),-Xlinker --wrap=ism_pulse_send_ingress) -o $(PULSE_RUNTIME_DIR)/ingress-runtime-smoke
endif
ifeq ($(PULSE_GUARDED_INGRESS_ENABLED),1)
	$(CC) $(PULSE_RUNTIME_OBJ_DIR)/pulse_guarded_ingress_runtime_smoke.o $(PULSE_RUNTIME_OBJECTS) $(PULSE_RUNTIME_ARCHIVES) \
	  -Wl,--wrap=ism_pulse_send_ingress,--wrap=ism_pulse_send_check_input,--wrap=ism_pulse_send_abi_version \
	  -Wl,--wrap=ism_pulse_ingress_abi_version \
	  -o $(PULSE_RUNTIME_DIR)/guarded-ingress-runtime-smoke
endif
	$(CC) $(PULSE_RUNTIME_OBJ_DIR)/pulse_runtime_link_smoke.o $(PULSE_RUNTIME_OBJECTS) $(PULSE_RUNTIME_ARCHIVES) -o $(PULSE_RUNTIME_DIR)/link-smoke
	$(CC) $(PULSE_RUNTIME_OBJ_DIR)/pulse_send_runtime_smoke.o $(PULSE_RUNTIME_OBJECTS) $(PULSE_RUNTIME_ARCHIVES) \
	  -Wl,--wrap=malloc,--wrap=calloc,--wrap=free -o $(PULSE_RUNTIME_DIR)/send-runtime-smoke
	$(CC) $(PULSE_RUNTIME_OBJ_DIR)/pulse_worker_runtime_smoke.o $(PULSE_RUNTIME_OBJECTS) $(PULSE_RUNTIME_ARCHIVES) \
	  -Wl,--wrap=ism_pulse_worker_dispatch -o $(PULSE_RUNTIME_DIR)/worker-runtime-smoke
	$(CC) $(PULSE_RUNTIME_OBJ_DIR)/msquic_connection_smoke.o $(PULSE_RUNTIME_CALLBACK_OBJECTS) $(PULSE_RUNTIME_ARCHIVES) -o $(PULSE_RUNTIME_DIR)/connection-smoke
	$(CC) $(PULSE_RUNTIME_OBJ_DIR)/msquic_stream_smoke.o $(PULSE_RUNTIME_CALLBACK_OBJECTS) $(PULSE_RUNTIME_ARCHIVES) \
	  $(PULSE_STREAM_OBSERVER) $(MSQUIC_LDFLAGS) -pthread -o $(PULSE_RUNTIME_DIR)/stream-smoke
	python3 migration/check_runtime_independence.py $(if $(filter 1,$(PULSE_INGRESS_ENABLED)),--ingress) \
	  $(if $(filter 1,$(PULSE_GUARDED_INGRESS_ENABLED)),--guarded-ingress) \
	  $(PULSE_RUNTIME_PROVIDER) --dependencies $(PULSE_RUNTIME_OBJECTS:.o=.d) $(PULSE_RUNTIME_TEST_OBJECTS:.o=.d) --binary $(PULSE_RUNTIME_BINARIES)

pulse-runtime-link-test: pulse-runtime-link
ifeq ($(PULSE_INGRESS_ENABLED),1)
	$(PULSE_RUNTIME_DIR)/ingress-runtime-smoke
endif
ifeq ($(PULSE_GUARDED_INGRESS_ENABLED),1)
	$(PULSE_RUNTIME_DIR)/guarded-ingress-runtime-smoke
endif
	$(PULSE_RUNTIME_DIR)/link-smoke
	$(PULSE_RUNTIME_DIR)/send-runtime-smoke
	$(PULSE_RUNTIME_DIR)/worker-runtime-smoke

pulse-runtime-connection-test: pulse-runtime-link
	$(PULSE_RUNTIME_DIR)/connection-smoke

pulse-runtime-stream-test: pulse-runtime-link
	$(PULSE_RUNTIME_DIR)/stream-smoke $(MSQUIC_STREAM_CERT) $(MSQUIC_STREAM_KEY)

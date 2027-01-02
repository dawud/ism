CANDIDATE_LANE ?= candidate-$(FSTAR_VERSION)
CANDIDATE_OBJ_DIR = obj/$(CANDIDATE_LANE)
CANDIDATE_DIST_DIR = dist/$(CANDIDATE_LANE)
CANDIDATE_C_DIR = $(CANDIDATE_DIST_DIR)/pulse-c
CANDIDATE_STREAM_C_DIR = $(CANDIDATE_DIST_DIR)/pulse-stream
CANDIDATE_STREAM_ARCHIVE = $(CANDIDATE_STREAM_C_DIR)/libism_pulse_stream.a
CANDIDATE_STREAM_CFLAGS = -std=c11 -O2 -D_DEFAULT_SOURCE -D_BSD_SOURCE \
                         -Wall -Wextra -Werror -I migration/c -I $(CANDIDATE_STREAM_C_DIR) \
                         -I $(FSTAR_HOME)/include/krml -I $(FSTAR_HOME)/lib/krml/dist/minimal
CANDIDATE_Z3 = $(FSTAR_HOME)/lib/fstar/z3-$(Z3_VERSION)/bin/z3
CANDIDATE_FSTAR_OPTS = --z3version $(Z3_VERSION) --smt $(CANDIDATE_Z3) \
                      --cache_checked_modules

.PHONY: candidate-check candidate-toolchain-check candidate-verify candidate-extract \
        candidate-c-smoke migration-inventory-check candidate-stream-verify \
        candidate-stream-extract candidate-stream-library candidate-stream-c-smoke

CANDIDATE_STREAM_FILES = src/transport/DNS.QUIC.StreamModel.fst \
                         src/transport/DNS.QUIC.StreamModel.Tests.fst \
                         migration/DNS.Migration.PulseStream.fst \
                         migration/DNS.Migration.PulseStream.Tests.fst \
                         $(PULSE_RUST_STREAM_ROOT)

CANDIDATE_INGRESS_FILES = migration/DNS.Migration.PulseIngress.fst \
                          migration/DNS.Migration.PulseIngress.Tests.fst \
                          $(PULSE_RUST_INGRESS_ROOT)

.PHONY: candidate-ingress-verify
candidate-ingress-verify: candidate-stream-verify
	@mkdir -p $(CANDIDATE_OBJ_DIR)/ingress
	@for f in $(CANDIDATE_INGRESS_FILES); do \
	  $(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) \
	    --odir $(CANDIDATE_OBJ_DIR)/ingress --cache_dir $(CANDIDATE_OBJ_DIR)/ingress \
	    --include $(CANDIDATE_OBJ_DIR)/stream --include src/transport \
	    $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) $$f || exit $$?; \
	done

CANDIDATE_RESPONSE_FILES = src/transport/DNS.QUIC.ResponseModel.fst \
                           src/transport/DNS.QUIC.ResponseModel.Tests.fst \
                           migration/DNS.Migration.PulseResponse.fst \
                           migration/DNS.Migration.PulseResponse.Tests.fst

CANDIDATE_PARSER_FILES = $(filter-out src/protocol/DNS.Protocol.Parser.fst,$(PROTOCOL_FST_FILES)) \
                         migration/DNS.Migration.PulseParser.fst \
                         migration/DNS.Migration.PulseParser.Tests.fst \
                         migration/DNS.Migration.ParserCall.fst \
                         migration/DNS.Migration.ParserExtraction.fst

.PHONY: candidate-parser-verify
candidate-parser-verify: candidate-toolchain-check
	@mkdir -p $(CANDIDATE_OBJ_DIR)/parser
	@for f in $(CANDIDATE_PARSER_FILES); do \
	  $(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) \
	    --odir $(CANDIDATE_OBJ_DIR)/parser --cache_dir $(CANDIDATE_OBJ_DIR)/parser \
	    --include src/protocol $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) $$f || exit $$?; \
	done

CANDIDATE_WORKER_FILES = src/concurrency/DNS.Worker.MinimalModel.fst \
                         src/concurrency/DNS.Worker.MinimalModel.Tests.fst \
                         src/concurrency/DNS.Worker.QuestionModel.fst \
                         src/concurrency/DNS.Worker.QuestionModel.Tests.fst \
                         migration/DNS.Migration.PulseWorkerMinimal.fst \
                         migration/DNS.Migration.PulseWorkerMinimal.Tests.fst \
                         migration/DNS.Migration.PulseWorkerQuestion.fst \
                         migration/DNS.Migration.PulseWorkerQuestion.Tests.fst \
                         src/concurrency/DNS.Worker.ReadyModel.fst \
                         src/concurrency/DNS.Worker.ReadyModel.Tests.fst \
                         migration/DNS.Migration.PulseWorkerReady.fst \
                         migration/DNS.Migration.PulseWorkerReady.Tests.fst

.PHONY: candidate-worker-verify
candidate-worker-verify: candidate-multiplexer-verify
	@mkdir -p $(CANDIDATE_OBJ_DIR)/worker
	@for f in $(CANDIDATE_WORKER_FILES); do \
	  $(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) \
	    --odir $(CANDIDATE_OBJ_DIR)/worker --cache_dir $(CANDIDATE_OBJ_DIR)/worker \
	    --include $(CANDIDATE_OBJ_DIR)/multiplexer \
	    --include $(CANDIDATE_OBJ_DIR)/stream --include src/transport \
	    --include src/concurrency $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) \
	    $$f || exit $$?; \
	done

CANDIDATE_FULL_WORKER_FILES = src/logic/DNS.Zone.RadixTree.fst \
                              src/concurrency/DNS.Worker.FullModel.fst \
                              src/concurrency/DNS.Worker.FullModel.Tests.fst \
                              migration/DNS.Migration.PulseWorker.fst \
                              migration/DNS.Migration.PulseWorker.Tests.fst

.PHONY: candidate-full-worker-verify
candidate-full-worker-verify: candidate-parser-verify candidate-worker-verify candidate-response-verify
	@mkdir -p $(CANDIDATE_OBJ_DIR)/full-worker
	@for f in $(CANDIDATE_FULL_WORKER_FILES); do \
	  $(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) \
	    --odir $(CANDIDATE_OBJ_DIR)/full-worker --cache_dir $(CANDIDATE_OBJ_DIR)/full-worker \
	    $(addprefix --include $(CANDIDATE_OBJ_DIR)/,parser worker response multiplexer stream) \
	    --include src/protocol --include src/logic --include src/transport --include src/concurrency \
	    $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) $$f || exit $$?; \
	done

CANDIDATE_CACHE_FILES = src/logic/DNS.Recursive.Security.fst \
                        src/logic/DNS.Recursive.CacheModel.fst \
                        src/logic/DNS.Recursive.CacheModel.Tests.fst \
                        migration/DNS.Migration.PulseCache.fst \
                        migration/DNS.Migration.PulseCache.Tests.fst

.PHONY: candidate-cache-verify
candidate-cache-verify: candidate-parser-verify
	@mkdir -p $(CANDIDATE_OBJ_DIR)/cache
	@for f in $(CANDIDATE_CACHE_FILES); do \
	  $(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) \
	    --odir $(CANDIDATE_OBJ_DIR)/cache --cache_dir $(CANDIDATE_OBJ_DIR)/cache \
	    --include $(CANDIDATE_OBJ_DIR)/parser --include src/protocol --include src/logic \
	    $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) $$f || exit $$?; \
	done

CANDIDATE_AUDIT_FILES = src/security/DNS.Security.Context.fst \
                        src/logic/DNS.Zone.Parser.fst \
                        src/protocol/DNS.ProofAudit.Model.Tests.fst

.PHONY: candidate-audit-verify
candidate-audit-verify: candidate-cache-verify candidate-full-worker-verify
	@mkdir -p $(CANDIDATE_OBJ_DIR)/audit
	@for f in $(CANDIDATE_AUDIT_FILES); do \
	  $(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) \
	    --odir $(CANDIDATE_OBJ_DIR)/audit --cache_dir $(CANDIDATE_OBJ_DIR)/audit \
	    $(addprefix --include $(CANDIDATE_OBJ_DIR)/,parser cache full-worker) \
	    --include src/protocol --include src/logic --include src/security $$f || exit $$?; \
	done

CANDIDATE_SCHEDULER_FILES = migration/DNS.Migration.PulseShellScheduler.fst \
                            migration/DNS.Migration.PulseShellScheduler.Tests.fst
CANDIDATE_SCHEDULER_INCLUDES = $(addprefix --include $(CANDIDATE_OBJ_DIR)/,worker send response ingress multiplexer stream) \
                               --include src/transport --include src/concurrency $(addprefix --include ,$(PULSE_INCLUDE_DIRS))

.PHONY: candidate-scheduler-verify
candidate-scheduler-verify: candidate-worker-verify candidate-send-verify
	@mkdir -p $(CANDIDATE_OBJ_DIR)/scheduler
	@for f in $(CANDIDATE_SCHEDULER_FILES); do \
	  $(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) \
	    --odir $(CANDIDATE_OBJ_DIR)/scheduler --cache_dir $(CANDIDATE_OBJ_DIR)/scheduler \
	    $(CANDIDATE_SCHEDULER_INCLUDES) $$f || exit $$?; \
	done

CANDIDATE_RESPONSE_C_DIR = $(CANDIDATE_DIST_DIR)/pulse-response
CANDIDATE_WORKER_C_DIR = $(CANDIDATE_DIST_DIR)/pulse-worker
CANDIDATE_WORKER_ARCHIVE = $(CANDIDATE_WORKER_C_DIR)/libism_pulse_worker.a
CANDIDATE_WORKER_MODULES = DNS.QUIC.StreamModel DNS.Worker.MinimalModel DNS.Worker.QuestionModel DNS.Migration.PulseStream DNS.Migration.PulseWorkerMinimal DNS.Migration.PulseWorkerQuestion DNS.QUIC.TableModel DNS.Migration.PulseMultiplexer DNS.Migration.PulseWorkerReady Pulse.Lib.Pervasives

CANDIDATE_SCHEDULER_C_DIR = $(CANDIDATE_DIST_DIR)/pulse-scheduler
CANDIDATE_SCHEDULER_MODULES = $(CANDIDATE_WORKER_MODULES) DNS.QUIC.ResponseModel \
                              DNS.Migration.PulseResponse DNS.Migration.PulseIngress \
                              DNS.Migration.PulseSend DNS.Migration.PulseShellScheduler \
                              Pulse.Lib.Box FStar.Pervasives.Native

.PHONY: candidate-scheduler-extract candidate-scheduler-c-smoke
candidate-scheduler-extract: candidate-scheduler-verify
	@mkdir -p $(CANDIDATE_SCHEDULER_C_DIR)
	$(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) --warn_error +250 \
	  --cache_dir $(CANDIDATE_OBJ_DIR)/scheduler --odir $(CANDIDATE_SCHEDULER_C_DIR) \
	  $(CANDIDATE_SCHEDULER_INCLUDES) \
	  --codegen krml --extract '$(CANDIDATE_SCHEDULER_MODULES)' migration/DNS.Migration.PulseShellScheduler.fst
	$(FSTAR_HOME)/bin/krml -tmpdir $(CANDIDATE_SCHEDULER_C_DIR) -skip-compilation \
	  -warn-error @1@2@4@5@15 -fparentheses \
	  -bundle 'DNS.Migration.PulseShellScheduler=DNS.QUIC.*,DNS.Worker.*,DNS.Migration.*,Pulse.Lib.Box,Pulse.Lib.Pervasives,FStar.Pervasives.Native' \
	  $(CANDIDATE_SCHEDULER_C_DIR)/out.krml
	@test -s $(CANDIDATE_SCHEDULER_C_DIR)/DNS_Migration_PulseShellScheduler.c
	@test -s $(CANDIDATE_SCHEDULER_C_DIR)/DNS_Migration_PulseShellScheduler.h

candidate-scheduler-c-smoke: candidate-scheduler-extract
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_SCHEDULER_C_DIR) \
	  $(CANDIDATE_SCHEDULER_C_DIR)/DNS_Migration_PulseShellScheduler.c \
	  migration/c/pulse_scheduler_smoke.c -o $(CANDIDATE_SCHEDULER_C_DIR)/pulse-scheduler-smoke
	$(CANDIDATE_SCHEDULER_C_DIR)/pulse-scheduler-smoke

.PHONY: candidate-worker-extract
candidate-worker-extract: candidate-worker-verify
	@mkdir -p $(CANDIDATE_WORKER_C_DIR)
	$(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) --warn_error +250 \
	  --cache_dir $(CANDIDATE_OBJ_DIR)/worker --odir $(CANDIDATE_WORKER_C_DIR) \
	  --include $(CANDIDATE_OBJ_DIR)/multiplexer \
	  --include $(CANDIDATE_OBJ_DIR)/stream --include src/transport --include src/concurrency \
	  $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) \
	  --codegen krml --extract '$(CANDIDATE_WORKER_MODULES)' migration/DNS.Migration.PulseWorkerReady.fst
	$(FSTAR_HOME)/bin/krml -tmpdir $(CANDIDATE_WORKER_C_DIR) -skip-compilation \
	  -warn-error @2@4@15 -fparentheses \
	  -bundle 'DNS.Migration.PulseWorkerMinimal=DNS.Worker.MinimalModel,DNS.Migration.PulseWorkerMinimal,Pulse.Lib.Pervasives' \
	  -bundle 'DNS.Migration.PulseWorkerQuestion=DNS.QUIC.StreamModel,DNS.Worker.QuestionModel,DNS.Migration.PulseStream,DNS.Migration.PulseWorkerQuestion' \
	  -bundle 'DNS.Migration.PulseWorkerReady=DNS.QUIC.TableModel,DNS.Migration.PulseMultiplexer,DNS.Migration.PulseWorkerReady' \
	  $(CANDIDATE_WORKER_C_DIR)/out.krml
	@test -s $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerReady.c
	@test -s $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerReady.h
	@test -s $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerQuestion.c
	@test -s $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerQuestion.h
	@test -s $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerMinimal.c
	@test -s $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerMinimal.h

.PHONY: candidate-worker-library candidate-worker-c-smoke pulse-worker-artifacts-check pulse-worker-everparse-check
candidate-worker-library: candidate-worker-extract
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_WORKER_C_DIR) \
	  -c $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerMinimal.c -o $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerMinimal.o
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_WORKER_C_DIR) \
	  -c $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerQuestion.c -o $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerQuestion.o
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_WORKER_C_DIR) \
	  -c $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerReady.c -o $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerReady.o
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_WORKER_C_DIR) \
	  -c migration/c/ism_pulse_worker.c -o $(CANDIDATE_WORKER_C_DIR)/ism_pulse_worker.o
	$(AR) rcs $(CANDIDATE_WORKER_ARCHIVE) $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerReady.o $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerQuestion.o $(CANDIDATE_WORKER_C_DIR)/DNS_Migration_PulseWorkerMinimal.o $(CANDIDATE_WORKER_C_DIR)/ism_pulse_worker.o

candidate-worker-c-smoke: candidate-worker-library
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_WORKER_C_DIR) -DISM_WORKER_DIRECT_TEST \
	  migration/c/pulse_worker_smoke.c $(CANDIDATE_WORKER_ARCHIVE) -o $(CANDIDATE_WORKER_C_DIR)/pulse-worker-direct-smoke
	$(CANDIDATE_WORKER_C_DIR)/pulse-worker-direct-smoke
	$(CC) -std=c11 -O2 -Wall -Wextra -Werror -I migration/c \
	  migration/c/pulse_worker_smoke.c $(CANDIDATE_WORKER_ARCHIVE) -o $(CANDIDATE_WORKER_C_DIR)/pulse-worker-abi-smoke
	$(CANDIDATE_WORKER_C_DIR)/pulse-worker-abi-smoke
	python3 migration/check_worker_artifacts.py record --root "$(MANIFEST_ROOT)" --directory $(CANDIDATE_WORKER_C_DIR) --cc '$(CC)'

PULSE_WORKER_CHECK_DIR = dist/pulse-worker-everparse-$(FSTAR_VERSION)
pulse-worker-artifacts-check:
	python3 migration/check_worker_artifacts.py check --directory $(CANDIDATE_WORKER_C_DIR) --cc '$(CC)'

pulse-worker-everparse-check: extract pulse-worker-artifacts-check
	@mkdir -p $(PULSE_WORKER_CHECK_DIR)
	$(CC) -std=c11 -O2 -Wall -Wextra -Werror -I migration/c \
	  -I $(EVERPARSE_OUT_DIR) -I $(EVERPARSE_HOME)/src/3d/prelude \
	  -c migration/c/ism_pulse_worker_everparse.c -o $(PULSE_WORKER_CHECK_DIR)/ism_pulse_worker_everparse.o
	python3 migration/check_worker_artifacts.py bridge --object $(PULSE_WORKER_CHECK_DIR)/ism_pulse_worker_everparse.o
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) -I migration/c \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  migration/c/pulse_worker_everparse_smoke.c \
	  $(C_COMPILE_SMOKE_SOURCES) $(PULSE_WORKER_CHECK_DIR)/ism_pulse_worker_everparse.o \
	  $(CANDIDATE_WORKER_ARCHIVE) -Wl,--wrap=DnsprotocolCheckDnsUncompressedQuestion \
	  -Wl,--wrap=DNSProtocolEverParseError \
	  -o $(PULSE_WORKER_CHECK_DIR)/pulse-worker-everparse-smoke
	$(PULSE_WORKER_CHECK_DIR)/pulse-worker-everparse-smoke

CANDIDATE_RESPONSE_ARCHIVE = $(CANDIDATE_RESPONSE_C_DIR)/libism_pulse_response.a
CANDIDATE_RESPONSE_MODULES = DNS.QUIC.StreamModel DNS.QUIC.ResponseModel DNS.Migration.PulseStream DNS.Migration.PulseResponse Pulse.Lib.Pervasives

# Verify the sealed implementation before clients and strict standalone C
# extraction. Send regressions stay proof-only; runtime selection is separate.
CANDIDATE_SEND_FILES = migration/DNS.Migration.PulseSend.fsti \
                       migration/DNS.Migration.PulseSend.fst \
                       migration/DNS.Migration.PulseSend.Tests.fst \
                       migration/DNS.Migration.PulseSend.Reservation.Tests.fst \
                       migration/DNS.Migration.PulseSend.Identity.Tests.fst \
                       migration/DNS.Migration.PulseSend.Ingress.Tests.fst \
                       migration/DNS.Migration.PulseSend.Close.Tests.fst
.PHONY: candidate-send-verify
candidate-send-verify: candidate-multiplexer-verify candidate-response-verify candidate-ingress-verify
	@mkdir -p $(CANDIDATE_OBJ_DIR)/send
	@for f in $(CANDIDATE_SEND_FILES); do \
	  $(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) \
	    --odir $(CANDIDATE_OBJ_DIR)/send --cache_dir $(CANDIDATE_OBJ_DIR)/send \
	    --include $(CANDIDATE_OBJ_DIR)/multiplexer --include $(CANDIDATE_OBJ_DIR)/response \
	    --include $(CANDIDATE_OBJ_DIR)/ingress \
	    --include $(CANDIDATE_OBJ_DIR)/stream --include src/transport \
	    $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) $$f || exit $$?; \
	done

CANDIDATE_SEND_C_DIR = $(CANDIDATE_DIST_DIR)/pulse-send
CANDIDATE_SEND_ARCHIVE = $(CANDIDATE_SEND_C_DIR)/libism_pulse_send.a
CANDIDATE_SEND_MODULES = DNS.QUIC.StreamModel DNS.QUIC.TableModel DNS.Migration.PulseStream DNS.Migration.PulseIngress DNS.Migration.PulseMultiplexer DNS.Migration.PulseSend Pulse.Lib.Box Pulse.Lib.Pervasives FStar.Pervasives.Native

.PHONY: candidate-send-extract
candidate-send-extract: candidate-send-verify
	@mkdir -p $(CANDIDATE_SEND_C_DIR)
	$(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) --warn_error +250 \
	  --cache_dir $(CANDIDATE_OBJ_DIR)/send --odir $(CANDIDATE_SEND_C_DIR) \
	  --include $(CANDIDATE_OBJ_DIR)/multiplexer --include $(CANDIDATE_OBJ_DIR)/stream \
	  --include $(CANDIDATE_OBJ_DIR)/ingress \
	  --include src/transport $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) \
	  --codegen krml --extract '$(CANDIDATE_SEND_MODULES)' migration/DNS.Migration.PulseSend.fst
	$(FSTAR_HOME)/bin/krml -tmpdir $(CANDIDATE_SEND_C_DIR) -skip-compilation \
	  -warn-error @2@4@15 \
	  -bundle 'DNS.Migration.PulseSend=DNS.QUIC.StreamModel,DNS.QUIC.TableModel,DNS.Migration.PulseStream,DNS.Migration.PulseIngress,DNS.Migration.PulseMultiplexer,DNS.Migration.PulseSend,Pulse.Lib.Box,Pulse.Lib.Pervasives,FStar.Pervasives.Native' \
	  $(CANDIDATE_SEND_C_DIR)/out.krml
	@test -s $(CANDIDATE_SEND_C_DIR)/DNS_Migration_PulseSend.c
	@test -s $(CANDIDATE_SEND_C_DIR)/DNS_Migration_PulseSend.h

.PHONY: candidate-send-library candidate-send-c-smoke
candidate-send-library: candidate-send-extract
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_SEND_C_DIR) \
	  -c $(CANDIDATE_SEND_C_DIR)/DNS_Migration_PulseSend.c -o $(CANDIDATE_SEND_C_DIR)/DNS_Migration_PulseSend.o
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_SEND_C_DIR) \
	  -c migration/c/ism_pulse_send.c -o $(CANDIDATE_SEND_C_DIR)/ism_pulse_send.o
	$(AR) rcs $(CANDIDATE_SEND_ARCHIVE) $(CANDIDATE_SEND_C_DIR)/DNS_Migration_PulseSend.o $(CANDIDATE_SEND_C_DIR)/ism_pulse_send.o

candidate-send-c-smoke: candidate-send-library
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_SEND_C_DIR) \
	  migration/c/pulse_send_smoke.c $(CANDIDATE_SEND_ARCHIVE) -o $(CANDIDATE_SEND_C_DIR)/pulse-send-smoke
	$(CANDIDATE_SEND_C_DIR)/pulse-send-smoke
	$(CC) $(CANDIDATE_STREAM_CFLAGS) migration/c/pulse_send_abi_smoke.c \
	  $(CANDIDATE_SEND_ARCHIVE) -o $(CANDIDATE_SEND_C_DIR)/pulse-send-abi-smoke
	$(CANDIDATE_SEND_C_DIR)/pulse-send-abi-smoke
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -DISM_SEND_ALLOC_FAILURE_TEST \
	  migration/c/pulse_send_abi_smoke.c $(CANDIDATE_SEND_ARCHIVE) \
	  -Wl,--wrap=malloc,--wrap=calloc,--wrap=free -o $(CANDIDATE_SEND_C_DIR)/pulse-send-allocation-smoke
	$(CANDIDATE_SEND_C_DIR)/pulse-send-allocation-smoke
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_SEND_C_DIR) -DISM_SEND_INGRESS_DIRECT_TEST \
	  migration/c/pulse_send_ingress_smoke.c $(CANDIDATE_SEND_ARCHIVE) -o $(CANDIDATE_SEND_C_DIR)/pulse-send-ingress-direct-smoke
	$(CANDIDATE_SEND_C_DIR)/pulse-send-ingress-direct-smoke
	$(CC) -std=c11 -O2 -Wall -Wextra -Werror -I migration/c \
	  migration/c/pulse_send_ingress_smoke.c $(CANDIDATE_SEND_ARCHIVE) -o $(CANDIDATE_SEND_C_DIR)/pulse-send-ingress-abi-smoke
	$(CANDIDATE_SEND_C_DIR)/pulse-send-ingress-abi-smoke
	python3 migration/check_send_artifacts.py record --root "$(MANIFEST_ROOT)" --directory $(CANDIDATE_SEND_C_DIR) --cc '$(CC)'

.PHONY: candidate-response-verify
candidate-response-verify: candidate-stream-verify
	@mkdir -p $(CANDIDATE_OBJ_DIR)/response
	@for f in $(CANDIDATE_RESPONSE_FILES); do \
	  $(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) \
	    --odir $(CANDIDATE_OBJ_DIR)/response --cache_dir $(CANDIDATE_OBJ_DIR)/response \
	    --include $(CANDIDATE_OBJ_DIR)/stream --include src/transport \
	    $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) $$f || exit $$?; \
	done

.PHONY: candidate-response-extract candidate-response-library candidate-response-c-smoke
candidate-response-extract: candidate-response-verify
	@mkdir -p $(CANDIDATE_RESPONSE_C_DIR)
	$(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) --warn_error +250 \
	  --cache_dir $(CANDIDATE_OBJ_DIR)/response --odir $(CANDIDATE_RESPONSE_C_DIR) \
	  --include $(CANDIDATE_OBJ_DIR)/stream --include src/transport \
	  $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) \
	  --codegen krml --extract '$(CANDIDATE_RESPONSE_MODULES)' migration/DNS.Migration.PulseResponse.fst
	$(FSTAR_HOME)/bin/krml -tmpdir $(CANDIDATE_RESPONSE_C_DIR) -skip-compilation \
	  -warn-error @2@4@15 \
	  -bundle 'DNS.Migration.PulseResponse=DNS.QUIC.StreamModel,DNS.QUIC.ResponseModel,DNS.Migration.PulseStream,DNS.Migration.PulseResponse,Pulse.Lib.Pervasives' \
	  $(CANDIDATE_RESPONSE_C_DIR)/out.krml
	@test -s $(CANDIDATE_RESPONSE_C_DIR)/DNS_Migration_PulseResponse.c
	@test -s $(CANDIDATE_RESPONSE_C_DIR)/DNS_Migration_PulseResponse.h

candidate-response-library: candidate-response-extract
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_RESPONSE_C_DIR) \
	  -c $(CANDIDATE_RESPONSE_C_DIR)/DNS_Migration_PulseResponse.c \
	  -o $(CANDIDATE_RESPONSE_C_DIR)/DNS_Migration_PulseResponse.o
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_RESPONSE_C_DIR) \
	  -c migration/c/ism_pulse_response.c -o $(CANDIDATE_RESPONSE_C_DIR)/ism_pulse_response.o
	$(AR) rcs $(CANDIDATE_RESPONSE_ARCHIVE) \
	  $(CANDIDATE_RESPONSE_C_DIR)/DNS_Migration_PulseResponse.o $(CANDIDATE_RESPONSE_C_DIR)/ism_pulse_response.o

candidate-response-c-smoke: candidate-response-library
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_RESPONSE_C_DIR) \
	  migration/c/pulse_response_smoke.c $(CANDIDATE_RESPONSE_ARCHIVE) \
	  -o $(CANDIDATE_RESPONSE_C_DIR)/pulse-response-smoke
	$(CANDIDATE_RESPONSE_C_DIR)/pulse-response-smoke
	python3 migration/check_response_artifacts.py record --root "$(MANIFEST_ROOT)" --directory $(CANDIDATE_RESPONSE_C_DIR) --cc '$(CC)'

CANDIDATE_MULTIPLEXER_FILES = src/transport/DNS.QUIC.TableModel.fst \
                              src/transport/DNS.QUIC.TableModel.Tests.fst \
                              migration/DNS.Migration.PulseMultiplexer.fst \
                              migration/DNS.Migration.PulseMultiplexer.Tests.fst
CANDIDATE_MULTIPLEXER_C_DIR = $(CANDIDATE_DIST_DIR)/pulse-multiplexer
CANDIDATE_TABLE_ARCHIVE = $(CANDIDATE_MULTIPLEXER_C_DIR)/libism_pulse_table.a
CANDIDATE_MULTIPLEXER_MODULES = DNS.QUIC.StreamModel DNS.QUIC.TableModel DNS.Migration.PulseStream DNS.Migration.PulseMultiplexer Pulse.Lib.Pervasives

.PHONY: candidate-multiplexer-verify candidate-multiplexer-extract candidate-multiplexer-c-smoke
candidate-multiplexer-verify: candidate-stream-verify
	@mkdir -p $(CANDIDATE_OBJ_DIR)/multiplexer
	@for f in $(CANDIDATE_MULTIPLEXER_FILES); do \
	  $(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) \
	    --odir $(CANDIDATE_OBJ_DIR)/multiplexer --cache_dir $(CANDIDATE_OBJ_DIR)/multiplexer \
	    --include $(CANDIDATE_OBJ_DIR)/stream --include src/transport \
	    $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) $$f || exit $$?; \
	done

candidate-multiplexer-extract: candidate-multiplexer-verify
	@mkdir -p $(CANDIDATE_MULTIPLEXER_C_DIR)
	$(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) --warn_error +250 \
	  --cache_dir $(CANDIDATE_OBJ_DIR)/multiplexer --odir $(CANDIDATE_MULTIPLEXER_C_DIR) \
	  --include $(CANDIDATE_OBJ_DIR)/stream --include src/transport \
	  $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) \
	  --codegen krml --extract '$(CANDIDATE_MULTIPLEXER_MODULES)' migration/DNS.Migration.PulseMultiplexer.fst
	$(FSTAR_HOME)/bin/krml -tmpdir $(CANDIDATE_MULTIPLEXER_C_DIR) -skip-compilation \
	  -warn-error @2@4@15 \
	  -bundle 'DNS.Migration.PulseMultiplexer=DNS.QUIC.StreamModel,DNS.QUIC.TableModel,DNS.Migration.PulseStream,DNS.Migration.PulseMultiplexer,Pulse.Lib.Pervasives' \
	  $(CANDIDATE_MULTIPLEXER_C_DIR)/out.krml
	@test -s $(CANDIDATE_MULTIPLEXER_C_DIR)/DNS_Migration_PulseMultiplexer.c
	@test -s $(CANDIDATE_MULTIPLEXER_C_DIR)/DNS_Migration_PulseMultiplexer.h

.PHONY: candidate-table-library
candidate-table-library: candidate-multiplexer-extract
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_MULTIPLEXER_C_DIR) \
	  -c $(CANDIDATE_MULTIPLEXER_C_DIR)/DNS_Migration_PulseMultiplexer.c \
	  -o $(CANDIDATE_MULTIPLEXER_C_DIR)/DNS_Migration_PulseMultiplexer.o
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_MULTIPLEXER_C_DIR) \
	  -c migration/c/ism_pulse_table.c -o $(CANDIDATE_MULTIPLEXER_C_DIR)/ism_pulse_table.o
	$(AR) rcs $(CANDIDATE_TABLE_ARCHIVE) \
	  $(CANDIDATE_MULTIPLEXER_C_DIR)/DNS_Migration_PulseMultiplexer.o $(CANDIDATE_MULTIPLEXER_C_DIR)/ism_pulse_table.o

# Direct generated API plus neutral ABI; runtime selection is checked separately.
candidate-multiplexer-c-smoke: candidate-table-library
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -I $(CANDIDATE_MULTIPLEXER_C_DIR) \
	  $(CANDIDATE_MULTIPLEXER_C_DIR)/DNS_Migration_PulseMultiplexer.c \
	  migration/c/pulse_multiplexer_smoke.c -o $(CANDIDATE_MULTIPLEXER_C_DIR)/pulse-multiplexer-smoke
	$(CANDIDATE_MULTIPLEXER_C_DIR)/pulse-multiplexer-smoke
	$(CC) $(CANDIDATE_STREAM_CFLAGS) migration/c/pulse_table_abi_smoke.c \
	  $(CANDIDATE_TABLE_ARCHIVE) -o $(CANDIDATE_MULTIPLEXER_C_DIR)/pulse-table-abi-smoke
	$(CANDIDATE_MULTIPLEXER_C_DIR)/pulse-table-abi-smoke
	python3 migration/check_table_artifacts.py record --root "$(MANIFEST_ROOT)" --directory $(CANDIDATE_MULTIPLEXER_C_DIR) --cc '$(CC)'

candidate-stream-verify: candidate-toolchain-check
	@mkdir -p $(CANDIDATE_OBJ_DIR)/stream
	@for f in $(CANDIDATE_STREAM_FILES); do \
	  $(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) \
	    --odir $(CANDIDATE_OBJ_DIR)/stream --cache_dir $(CANDIDATE_OBJ_DIR)/stream \
	    --include src/transport $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) \
	    $$f || exit $$?; \
	done

candidate-toolchain-check:
	@mkdir -p $(CANDIDATE_DIST_DIR)
	python3 migration/check_toolchain.py --fstar-home $(FSTAR_HOME) --cc '$(CC)' \
	  > $(CANDIDATE_DIST_DIR)/toolchain.json.tmp
	@mv $(CANDIDATE_DIST_DIR)/toolchain.json.tmp $(CANDIDATE_DIST_DIR)/toolchain.json
	@cat $(CANDIDATE_DIST_DIR)/toolchain.json

migration-inventory-check:
	@mkdir -p $(CANDIDATE_DIST_DIR)
	python3 migration/check_inventory.py --everparse $(EVERPARSE_PROOFS) --verified $(ALL_FST_FILES) \
	  --extracted $(EXTRACT_FST_FILES) \
	  --candidate $(PULSE_PILOT_FST_FILES) $(CANDIDATE_STREAM_FILES) $(CANDIDATE_INGRESS_FILES) $(CANDIDATE_MULTIPLEXER_FILES) $(CANDIDATE_RESPONSE_FILES) $(CANDIDATE_SEND_FILES) $(CANDIDATE_WORKER_FILES) $(CANDIDATE_SCHEDULER_FILES) $(CANDIDATE_PARSER_FILES) $(CANDIDATE_FULL_WORKER_FILES) $(CANDIDATE_CACHE_FILES) $(CANDIDATE_AUDIT_FILES) \
	  --candidate-extracted $(PULSE_VALUE_PILOT_FST_FILE) \
	    src/protocol/DNS.Name.fst src/protocol/DNS.Constants.fst src/protocol/DNS.Protocol.fst \
	    src/protocol/DNS.Protocol.Payload.fst src/protocol/DNS.Protocol.OPT.fst src/protocol/DNS.Protocol.ParserModel.fst \
	    migration/DNS.Migration.PulseParser.fst migration/DNS.Migration.ParserCall.fst \
	    src/transport/DNS.QUIC.StreamModel.fst migration/DNS.Migration.PulseStream.fst \
	    migration/DNS.Migration.PulseIngress.fst \
	    src/transport/DNS.QUIC.TableModel.fst migration/DNS.Migration.PulseMultiplexer.fst \
	    src/transport/DNS.QUIC.ResponseModel.fst migration/DNS.Migration.PulseResponse.fst \
	    migration/DNS.Migration.PulseSend.fsti migration/DNS.Migration.PulseSend.fst \
	    src/concurrency/DNS.Worker.MinimalModel.fst src/concurrency/DNS.Worker.QuestionModel.fst \
	    migration/DNS.Migration.PulseWorkerMinimal.fst migration/DNS.Migration.PulseWorkerQuestion.fst \
	    migration/DNS.Migration.PulseWorkerReady.fst migration/DNS.Migration.PulseShellScheduler.fst \
	  > $(CANDIDATE_DIST_DIR)/inventory.json.tmp
	@mv $(CANDIDATE_DIST_DIR)/inventory.json.tmp $(CANDIDATE_DIST_DIR)/inventory.json
	@echo "Migration inventory checked; see $(CANDIDATE_DIST_DIR)/inventory.json"

candidate-verify: candidate-audit-verify candidate-scheduler-verify candidate-toolchain-check candidate-stream-verify candidate-ingress-verify candidate-multiplexer-verify candidate-response-verify candidate-send-verify candidate-worker-verify
	$(MAKE) verify-pulse-pilot BUILD_LANE=$(CANDIDATE_LANE) \
	  PULSE_PILOT_FSTAR_OPTS='--odir $(CANDIDATE_OBJ_DIR)/pulse-pilot \
	    --cache_dir $(CANDIDATE_OBJ_DIR)/pulse-pilot $(CANDIDATE_FSTAR_OPTS) \
	    $(addprefix --include ,$(PULSE_INCLUDE_DIRS))'

# Retain the original M1 value-only pilot independently of the real stream gate.
candidate-extract: candidate-verify
	@mkdir -p $(CANDIDATE_C_DIR)/checked
	$(FSTAR_HOME)/bin/krml -fstar $(FSTAR_HOME)/bin/fstar.exe \
	  -fsopt --no_cmi $(foreach opt,$(CANDIDATE_FSTAR_OPTS),-fsopt $(opt)) \
	  -fsopt --cache_dir -fsopt $(CANDIDATE_C_DIR)/checked \
	  $(addprefix -I ,$(PULSE_INCLUDE_DIRS)) \
	  -tmpdir $(CANDIDATE_C_DIR) -skip-translation \
	  $(PULSE_VALUE_PILOT_FST_FILE)
	$(FSTAR_HOME)/bin/krml -tmpdir $(CANDIDATE_C_DIR) -skip-compilation \
	  $(CANDIDATE_C_DIR)/DNS_Migration_PulseShellBoundaryValue.krml
	@test -s $(CANDIDATE_C_DIR)/DNS_Migration_PulseShellBoundaryValue.c
	@test -s $(CANDIDATE_C_DIR)/DNS_Migration_PulseShellBoundaryValue.h

candidate-c-smoke: candidate-extract
	$(CC) -std=c11 -D_DEFAULT_SOURCE -D_BSD_SOURCE -Wall -Wextra -Werror \
	  -I $(CANDIDATE_C_DIR) \
	  -I "$$($(FSTAR_HOME)/bin/krml -locate-include)" \
	  -I "$$($(FSTAR_HOME)/bin/krml -locate-krmllib)/dist/minimal" \
	  $(CANDIDATE_C_DIR)/DNS_Migration_PulseShellBoundaryValue.c \
	  migration/c/pulse_value_smoke.c -o $(CANDIDATE_C_DIR)/pulse-value-smoke
	$(CANDIDATE_C_DIR)/pulse-value-smoke

# Cross-module inlining is required for Pulse's reference/array primitives.
# Pervasives contributes the bundled _zero_for_deref extraction helper; do not
# replace missing primitives with hand-written/assumed runtime implementations.
# Use the checked extraction pass directly, without KaRaMeL's default --lax.
candidate-stream-extract: candidate-stream-verify
	@mkdir -p $(CANDIDATE_STREAM_C_DIR)
	$(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) --warn_error +250 \
	  --cache_dir $(CANDIDATE_OBJ_DIR)/stream --odir $(CANDIDATE_STREAM_C_DIR) \
	  --include src/transport $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) \
	  --codegen krml --extract 'DNS.QUIC.StreamModel DNS.Migration.PulseStream Pulse.Lib.Pervasives' \
	  migration/DNS.Migration.PulseStream.fst
	$(FSTAR_HOME)/bin/krml -tmpdir $(CANDIDATE_STREAM_C_DIR) -skip-compilation \
	  -warn-error @2@4@15 \
	  -bundle 'DNS.Migration.PulseStream=DNS.QUIC.StreamModel,DNS.Migration.PulseStream,Pulse.Lib.Pervasives' \
	  $(CANDIDATE_STREAM_C_DIR)/out.krml
	@test -s $(CANDIDATE_STREAM_C_DIR)/DNS_Migration_PulseStream.c
	@test -s $(CANDIDATE_STREAM_C_DIR)/DNS_Migration_PulseStream.h

candidate-stream-library: candidate-stream-extract
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -c $(CANDIDATE_STREAM_C_DIR)/DNS_Migration_PulseStream.c \
	  -o $(CANDIDATE_STREAM_C_DIR)/DNS_Migration_PulseStream.o
	$(CC) $(CANDIDATE_STREAM_CFLAGS) -c migration/c/ism_pulse_stream.c \
	  -o $(CANDIDATE_STREAM_C_DIR)/ism_pulse_stream.o
	$(AR) rcs $(CANDIDATE_STREAM_ARCHIVE) \
	  $(CANDIDATE_STREAM_C_DIR)/DNS_Migration_PulseStream.o $(CANDIDATE_STREAM_C_DIR)/ism_pulse_stream.o

candidate-stream-c-smoke: candidate-stream-library
	$(CC) $(CANDIDATE_STREAM_CFLAGS) migration/c/pulse_stream_smoke.c \
	  $(CANDIDATE_STREAM_ARCHIVE) -o $(CANDIDATE_STREAM_C_DIR)/pulse-stream-smoke
	$(CANDIDATE_STREAM_C_DIR)/pulse-stream-smoke
	python3 migration/check_stream_artifacts.py record --root "$(MANIFEST_ROOT)" --directory $(CANDIDATE_STREAM_C_DIR) --cc '$(CC)'

MANIFEST_ROOT = .
.PHONY: candidate-isolated-check candidate-products
candidate-isolated-check: migration-inventory-check
	python3 migration/isolated_candidate.py $(CANDIDATE_DIST_DIR)

candidate-check: migration-inventory-check candidate-products
candidate-products: candidate-scheduler-c-smoke candidate-parser-extract candidate-c-smoke candidate-stream-c-smoke candidate-ingress-c-smoke candidate-multiplexer-c-smoke candidate-response-c-smoke candidate-send-c-smoke candidate-worker-c-smoke

# Run with the STABLE image after candidate-check has produced the archive.
# Only C objects and the neutral ABI cross this boundary. A manifest rejects
# stale sources/objects, wrong pins, foreign C targets or missing runtime pieces.
PULSE_TABLE_ENABLED ?= 0
PULSE_RESPONSE_ENABLED ?= 0
PULSE_SEND_ENABLED ?= 0
PULSE_WORKER_ENABLED ?= 0
PULSE_INGRESS_ENABLED ?= 0
PULSE_GUARDED_INGRESS_ENABLED ?= 0
PULSE_INTEGRATION_KIND = $(if $(filter 1,$(PULSE_GUARDED_INGRESS_ENABLED)),-guarded-ingress,$(if $(filter 1,$(PULSE_INGRESS_ENABLED)),-ingress,$(if $(filter 1,$(PULSE_WORKER_ENABLED)),-worker,$(if $(filter 1,$(PULSE_SEND_ENABLED)),-send,$(if $(filter 1,$(PULSE_RESPONSE_ENABLED)),-response,$(if $(filter 1,$(PULSE_TABLE_ENABLED)),-table))))))
PULSE_INTEGRATION_DIR = dist/pulse$(PULSE_INTEGRATION_KIND)-integration-$(FSTAR_VERSION)
PULSE_INTEGRATION_OBJ_DIR = obj/pulse$(PULSE_INTEGRATION_KIND)-integration-$(FSTAR_VERSION)
PULSE_SHELL_FLAGS = -DISM_USE_PULSE_STREAM=1 -I migration/c $(if $(filter 1,$(PULSE_TABLE_ENABLED)),-DISM_USE_PULSE_TABLE=1) \
                    $(if $(filter 1,$(PULSE_RESPONSE_ENABLED)),-DISM_USE_PULSE_RESPONSE=1) \
                    $(if $(filter 1,$(PULSE_SEND_ENABLED)),-DISM_USE_PULSE_SEND=1) \
                    $(if $(filter 1,$(PULSE_WORKER_ENABLED)),-DISM_USE_PULSE_WORKER=1) \
                    $(if $(filter 1,$(PULSE_INGRESS_ENABLED)),-DISM_USE_PULSE_INGRESS=1) \
                    $(if $(filter 1,$(PULSE_GUARDED_INGRESS_ENABLED)),-DISM_USE_PULSE_GUARDED_INGRESS=1)
PULSE_SHELL_OBJECTS = $(PULSE_INTEGRATION_OBJ_DIR)/pulse_stream_adapter.o $(if $(filter 1,$(PULSE_INGRESS_ENABLED)),$(CANDIDATE_INGRESS_ARCHIVE),$(CANDIDATE_STREAM_ARCHIVE)) \
                     $(if $(filter 1,$(PULSE_TABLE_ENABLED)),$(PULSE_INTEGRATION_OBJ_DIR)/pulse_table_adapter.o $(CANDIDATE_TABLE_ARCHIVE)) \
                     $(if $(filter 1,$(PULSE_RESPONSE_ENABLED)),$(PULSE_INTEGRATION_OBJ_DIR)/pulse_response_adapter.o $(CANDIDATE_RESPONSE_ARCHIVE)) \
                     $(if $(filter 1,$(PULSE_SEND_ENABLED)),$(PULSE_INTEGRATION_OBJ_DIR)/pulse_send_adapter.o $(CANDIDATE_SEND_ARCHIVE)) \
                     $(if $(filter 1,$(PULSE_WORKER_ENABLED)),$(PULSE_INTEGRATION_OBJ_DIR)/pulse_worker_adapter.o $(PULSE_INTEGRATION_OBJ_DIR)/ism_pulse_worker_everparse.o $(CANDIDATE_WORKER_ARCHIVE))

.PHONY: pulse-worker-integration-check
pulse-worker-integration-check: extract pulse-worker-artifacts-check
	$(MAKE) -o extract pulse-integration-check PULSE_TABLE_ENABLED=1 PULSE_RESPONSE_ENABLED=1 PULSE_SEND_ENABLED=1 PULSE_WORKER_ENABLED=1
	$(MAKE) pulse-worker-runtime-check

.PHONY: pulse-send-integration-check pulse-send-artifacts-check
pulse-send-artifacts-check:
	python3 migration/check_send_artifacts.py check --directory $(CANDIDATE_SEND_C_DIR) --cc '$(CC)'

pulse-send-integration-check: extract pulse-send-artifacts-check
	$(MAKE) -o extract pulse-integration-check PULSE_TABLE_ENABLED=1 PULSE_RESPONSE_ENABLED=1 PULSE_SEND_ENABLED=1

.PHONY: pulse-stream-artifacts-check pulse-integration-check
pulse-stream-artifacts-check:
	python3 migration/check_stream_artifacts.py check --directory $(CANDIDATE_STREAM_C_DIR) --cc '$(CC)'

.PHONY: pulse-table-artifacts-check pulse-table-integration-check
pulse-table-artifacts-check:
	python3 migration/check_table_artifacts.py check --directory $(CANDIDATE_MULTIPLEXER_C_DIR) --cc '$(CC)'

pulse-table-integration-check: extract pulse-table-artifacts-check
	$(MAKE) -o extract pulse-integration-check PULSE_TABLE_ENABLED=1

.PHONY: pulse-response-artifacts-check pulse-response-integration-check
pulse-response-artifacts-check:
	python3 migration/check_response_artifacts.py check --directory $(CANDIDATE_RESPONSE_C_DIR) --cc '$(CC)'

pulse-response-integration-check: extract pulse-response-artifacts-check
	$(MAKE) -o extract pulse-integration-check PULSE_TABLE_ENABLED=1 PULSE_RESPONSE_ENABLED=1

pulse-integration-check: extract pulse-stream-artifacts-check
	@mkdir -p $(PULSE_INTEGRATION_DIR) $(PULSE_INTEGRATION_OBJ_DIR)
ifeq ($(PULSE_WORKER_ENABLED),1)
	python3 migration/check_worker_artifacts.py check --directory $(CANDIDATE_WORKER_C_DIR) --cc '$(CC)'
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(PULSE_SHELL_FLAGS) -O2 -Wall -Wextra -Werror \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  -c shell/pulse_worker_adapter.c -o $(PULSE_INTEGRATION_OBJ_DIR)/pulse_worker_adapter.o
	$(CC) -std=c11 -O2 -Wall -Wextra -Werror -I migration/c \
	  -I $(EVERPARSE_OUT_DIR) -I $(EVERPARSE_HOME)/src/3d/prelude \
	  -c migration/c/ism_pulse_worker_everparse.c -o $(PULSE_INTEGRATION_OBJ_DIR)/ism_pulse_worker_everparse.o
endif
ifeq ($(PULSE_SEND_ENABLED),1)
	python3 migration/check_send_artifacts.py check --directory $(CANDIDATE_SEND_C_DIR) --cc '$(CC)'
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(PULSE_SHELL_FLAGS) -O2 -Wall -Wextra -Werror \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  -c shell/pulse_send_adapter.c -o $(PULSE_INTEGRATION_OBJ_DIR)/pulse_send_adapter.o
endif
ifeq ($(PULSE_RESPONSE_ENABLED),1)
	python3 migration/check_response_artifacts.py check --directory $(CANDIDATE_RESPONSE_C_DIR) --cc '$(CC)'
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(PULSE_SHELL_FLAGS) -O2 -Wall -Wextra -Werror \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  -c shell/pulse_response_adapter.c -o $(PULSE_INTEGRATION_OBJ_DIR)/pulse_response_adapter.o
endif
ifeq ($(PULSE_TABLE_ENABLED),1)
	python3 migration/check_table_artifacts.py check --directory $(CANDIDATE_MULTIPLEXER_C_DIR) --cc '$(CC)'
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(PULSE_SHELL_FLAGS) -O2 -Wall -Wextra -Werror \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  -c shell/pulse_table_adapter.c -o $(PULSE_INTEGRATION_OBJ_DIR)/pulse_table_adapter.o
endif
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(PULSE_SHELL_FLAGS) -O2 -Wall -Wextra -Werror \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  -c shell/pulse_stream_adapter.c -o $(PULSE_INTEGRATION_OBJ_DIR)/pulse_stream_adapter.o && \
	$(CC) $(C_SMOKE_CFLAGS) $(PULSE_SHELL_FLAGS) -O2 -Wall -Wextra -Werror \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  -c shell/ism_shell.c -o $(PULSE_INTEGRATION_OBJ_DIR)/ism_shell.o
ifneq ($(PULSE_INGRESS_ENABLED),1)
	python3 migration/check_stream_artifacts.py selection --object $(PULSE_INTEGRATION_OBJ_DIR)/ism_shell.o
endif
ifeq ($(PULSE_SEND_ENABLED),1)
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	for source in msquic_adapter msquic_runtime ism_event_queue; do \
	  $(CC) $(C_SMOKE_CFLAGS) $(PULSE_SHELL_FLAGS) $(MSQUIC_CFLAGS) -DISM_ENABLE_MSQUIC=1 \
	    -O2 -Wall -Wextra -Werror -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	    -c shell/$$source.c -o $(PULSE_INTEGRATION_OBJ_DIR)/$$source.o || exit $$?; \
	done
	python3 migration/check_send_artifacts.py selection \
	  $(if $(filter 1,$(PULSE_GUARDED_INGRESS_ENABLED)),--guarded-ingress) \
	  --object $(PULSE_INTEGRATION_OBJ_DIR)/ism_shell.o \
	  --adapter $(PULSE_INTEGRATION_OBJ_DIR)/pulse_send_adapter.o \
	  --transport $(PULSE_INTEGRATION_OBJ_DIR)/msquic_adapter.o \
	  --runtime $(PULSE_INTEGRATION_OBJ_DIR)/msquic_runtime.o \
	  --queue $(PULSE_INTEGRATION_OBJ_DIR)/ism_event_queue.o
ifeq ($(PULSE_INGRESS_ENABLED),1)
	python3 migration/check_ingress_artifacts.py selection --object $(PULSE_INTEGRATION_OBJ_DIR)/ism_shell.o \
	  --adapter $(PULSE_INTEGRATION_OBJ_DIR)/pulse_stream_adapter.o \
	  --runtime $(PULSE_INTEGRATION_OBJ_DIR)/msquic_runtime.o --queue $(PULSE_INTEGRATION_OBJ_DIR)/ism_event_queue.o
endif
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(PULSE_SHELL_FLAGS) $(MSQUIC_CFLAGS) -DISM_ENABLE_MSQUIC=1 -I shell \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  migration/c/pulse_send_runtime_smoke.c shell/link_everparse_smoke.c \
	  $(C_COMPILE_SMOKE_SOURCES) $(PULSE_INTEGRATION_OBJ_DIR)/ism_shell.o \
	  $(PULSE_INTEGRATION_OBJ_DIR)/msquic_adapter.o $(PULSE_INTEGRATION_OBJ_DIR)/msquic_runtime.o \
	  $(PULSE_INTEGRATION_OBJ_DIR)/ism_event_queue.o $(PULSE_SHELL_OBJECTS) \
	  -Wl,--wrap=malloc,--wrap=calloc,--wrap=free -o $(PULSE_INTEGRATION_DIR)/send-runtime-smoke && \
	$(PULSE_INTEGRATION_DIR)/send-runtime-smoke
endif
ifeq ($(PULSE_WORKER_ENABLED),1)
	python3 migration/check_worker_artifacts.py selection \
	  --object $(PULSE_INTEGRATION_OBJ_DIR)/ism_shell.o \
	  --adapter $(PULSE_INTEGRATION_OBJ_DIR)/pulse_worker_adapter.o \
	  --transport $(PULSE_INTEGRATION_OBJ_DIR)/msquic_adapter.o \
	  --queue $(PULSE_INTEGRATION_OBJ_DIR)/ism_event_queue.o \
	  --bridge $(PULSE_INTEGRATION_OBJ_DIR)/ism_pulse_worker_everparse.o
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(PULSE_SHELL_FLAGS) -I shell -O2 \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  migration/c/pulse_worker_differential.c migration/c/legacy_shell_oracle.c \
	  shell/link_everparse_smoke.c \
	  $(C_COMPILE_SMOKE_SOURCES) $(PULSE_INTEGRATION_OBJ_DIR)/ism_shell.o $(PULSE_SHELL_OBJECTS) \
	  -Wl,--wrap=ism_pulse_worker_dispatch,--wrap=ism_pulse_worker_abi_version \
	  -Wl,--wrap=ism_pulse_worker_validate_question \
	  -o $(PULSE_INTEGRATION_DIR)/worker-differential && $(PULSE_INTEGRATION_DIR)/worker-differential
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(PULSE_SHELL_FLAGS) -I shell -O2 \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  migration/c/pulse_worker_runtime_smoke.c shell/link_everparse_smoke.c \
	  $(C_COMPILE_SMOKE_SOURCES) $(PULSE_INTEGRATION_OBJ_DIR)/ism_shell.o \
	  $(PULSE_INTEGRATION_OBJ_DIR)/msquic_adapter.o $(PULSE_INTEGRATION_OBJ_DIR)/ism_event_queue.o \
	  $(PULSE_SHELL_OBJECTS) -Wl,--wrap=ism_pulse_worker_dispatch \
	  -o $(PULSE_INTEGRATION_DIR)/worker-runtime-smoke && $(PULSE_INTEGRATION_DIR)/worker-runtime-smoke
endif
ifeq ($(PULSE_RESPONSE_ENABLED),1)
	python3 migration/check_response_artifacts.py selection --object $(PULSE_INTEGRATION_OBJ_DIR)/ism_shell.o \
	  --adapter $(PULSE_INTEGRATION_OBJ_DIR)/pulse_response_adapter.o $(if $(filter 1,$(PULSE_WORKER_ENABLED)),--worker)
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(PULSE_SHELL_FLAGS) -I shell -Wall -Wextra -Werror \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  migration/c/pulse_response_handoff_smoke.c $(PULSE_INTEGRATION_OBJ_DIR)/pulse_response_adapter.o \
	  $(CANDIDATE_RESPONSE_ARCHIVE) -Xlinker --wrap=ism_pulse_response_abi_version \
	  $(if $(filter 1,$(PULSE_WORKER_ENABLED)),-Xlinker --wrap=ism_pulse_response_prepare) \
	  -o $(PULSE_INTEGRATION_DIR)/response-handoff-smoke && \
	$(PULSE_INTEGRATION_DIR)/response-handoff-smoke
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(if $(filter 1,$(PULSE_SEND_ENABLED)),$(PULSE_SHELL_FLAGS)) -I migration/c -I shell \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  migration/c/pulse_response_differential.c migration/c/legacy_shell_oracle.c \
	  shell/link_everparse_smoke.c \
	  $(C_COMPILE_SMOKE_SOURCES) $(PULSE_INTEGRATION_OBJ_DIR)/ism_shell.o $(PULSE_SHELL_OBJECTS) \
	  -o $(PULSE_INTEGRATION_DIR)/response-differential && $(PULSE_INTEGRATION_DIR)/response-differential
endif
ifeq ($(PULSE_TABLE_ENABLED),1)
	python3 migration/check_table_artifacts.py selection --object $(PULSE_INTEGRATION_OBJ_DIR)/ism_shell.o \
	  --adapter $(PULSE_INTEGRATION_OBJ_DIR)/pulse_table_adapter.o
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(if $(filter 1,$(PULSE_SEND_ENABLED)),$(PULSE_SHELL_FLAGS)) -I migration/c -I shell \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  migration/c/pulse_table_differential.c migration/c/legacy_shell_oracle.c \
	  -Wl,--wrap=ism_pulse_table_apply,--wrap=ism_pulse_table_abi_version \
	  shell/link_everparse_smoke.c \
	  $(C_COMPILE_SMOKE_SOURCES) $(PULSE_INTEGRATION_OBJ_DIR)/ism_shell.o $(PULSE_SHELL_OBJECTS) \
	  -o $(PULSE_INTEGRATION_DIR)/table-differential && $(PULSE_INTEGRATION_DIR)/table-differential
endif
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(if $(filter 1,$(PULSE_WORKER_ENABLED)),$(PULSE_SHELL_FLAGS)) -I migration/c -I shell \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  migration/c/pulse_stream_differential.c $(if $(filter 1,$(PULSE_WORKER_ENABLED)),migration/c/legacy_shell_oracle.c) \
	  shell/link_everparse_smoke.c \
	  $(C_COMPILE_SMOKE_SOURCES) $(PULSE_SHELL_OBJECTS) \
	  -o $(PULSE_INTEGRATION_DIR)/stream-differential && \
	$(PULSE_INTEGRATION_DIR)/stream-differential
	$(MAKE) -o extract c-compile-smoke c-link-smoke \
	  msquic-runtime-compile-smoke msquic-runtime-link-smoke \
	  msquic-runtime-lifecycle-smoke msquic-runtime-listener-smoke \
	  msquic-runtime-connection-smoke msquic-runtime-stream-smoke \
	  SMOKE_DIR=$(PULSE_INTEGRATION_DIR) \
	  SHELL_IMPL_SOURCE=$(PULSE_INTEGRATION_OBJ_DIR)/ism_shell.o \
	  SHELL_INGRESS_CFLAGS='$(PULSE_SHELL_FLAGS)' \
	  SHELL_INGRESS_OBJECTS='$(PULSE_SHELL_OBJECTS)'

ifeq ($(ISM_BACKEND),pulse)
override PULSE_INGRESS_ENABLED = 1
override PULSE_GUARDED_INGRESS_ENABLED = 1
endif
include migration/runtime.mk
include migration/ingress.mk

include migration/parser.mk

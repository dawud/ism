CANDIDATE_INGRESS_C_DIR = $(CANDIDATE_DIST_DIR)/pulse-ingress
CANDIDATE_INGRESS_ARCHIVE = $(CANDIDATE_INGRESS_C_DIR)/libism_pulse_ingress.a
CANDIDATE_INGRESS_MODULES = DNS.QUIC.StreamModel DNS.Migration.PulseStream DNS.Migration.PulseIngress Pulse.Lib.Pervasives
CANDIDATE_INGRESS_CFLAGS = -std=c11 -O2 -D_DEFAULT_SOURCE -D_BSD_SOURCE \
                          -Wall -Wextra -Werror -I migration/c -I $(CANDIDATE_INGRESS_C_DIR) \
                          -I $(FSTAR_HOME)/include/krml -I $(FSTAR_HOME)/lib/krml/dist/minimal

.PHONY: candidate-ingress-extract candidate-ingress-library candidate-ingress-c-smoke \
        pulse-ingress-artifacts-check pulse-ingress-differential-check

candidate-ingress-extract: candidate-ingress-verify
	@mkdir -p $(CANDIDATE_INGRESS_C_DIR)
	$(FSTAR_HOME)/bin/fstar.exe $(CANDIDATE_FSTAR_OPTS) --warn_error +250 \
	  --cache_dir $(CANDIDATE_OBJ_DIR)/ingress --odir $(CANDIDATE_INGRESS_C_DIR) \
	  --include $(CANDIDATE_OBJ_DIR)/stream --include src/transport \
	  $(addprefix --include ,$(PULSE_INCLUDE_DIRS)) \
	  --codegen krml --extract '$(CANDIDATE_INGRESS_MODULES)' migration/DNS.Migration.PulseIngress.fst
	$(FSTAR_HOME)/bin/krml -tmpdir $(CANDIDATE_INGRESS_C_DIR) -skip-compilation \
	  -warn-error @2@4@15 \
	  -bundle 'DNS.Migration.PulseIngress=DNS.QUIC.StreamModel,DNS.Migration.PulseStream,DNS.Migration.PulseIngress,Pulse.Lib.Pervasives' \
	  $(CANDIDATE_INGRESS_C_DIR)/out.krml
	@test -s $(CANDIDATE_INGRESS_C_DIR)/DNS_Migration_PulseIngress.c
	@test -s $(CANDIDATE_INGRESS_C_DIR)/DNS_Migration_PulseIngress.h

candidate-ingress-library: candidate-ingress-extract
	$(CC) $(CANDIDATE_INGRESS_CFLAGS) -c $(CANDIDATE_INGRESS_C_DIR)/DNS_Migration_PulseIngress.c \
	  -o $(CANDIDATE_INGRESS_C_DIR)/DNS_Migration_PulseIngress.o
	$(CC) $(CANDIDATE_INGRESS_CFLAGS) -c migration/c/ism_pulse_ingress.c \
	  -o $(CANDIDATE_INGRESS_C_DIR)/ism_pulse_ingress.o
	$(AR) rcs $(CANDIDATE_INGRESS_ARCHIVE) \
	  $(CANDIDATE_INGRESS_C_DIR)/DNS_Migration_PulseIngress.o $(CANDIDATE_INGRESS_C_DIR)/ism_pulse_ingress.o

candidate-ingress-c-smoke: candidate-ingress-library
	$(CC) $(CANDIDATE_INGRESS_CFLAGS) -DISM_INGRESS_DIRECT_TEST \
	  migration/c/pulse_ingress_smoke.c $(CANDIDATE_INGRESS_ARCHIVE) -o $(CANDIDATE_INGRESS_C_DIR)/pulse-ingress-direct-smoke
	$(CANDIDATE_INGRESS_C_DIR)/pulse-ingress-direct-smoke
	$(CC) -std=c11 -O2 -Wall -Wextra -Werror -I migration/c \
	  migration/c/pulse_ingress_smoke.c $(CANDIDATE_INGRESS_ARCHIVE) -o $(CANDIDATE_INGRESS_C_DIR)/pulse-ingress-abi-smoke
	$(CANDIDATE_INGRESS_C_DIR)/pulse-ingress-abi-smoke
	python3 migration/check_ingress_artifacts.py record --root "$(MANIFEST_ROOT)" --directory $(CANDIDATE_INGRESS_C_DIR) --cc '$(CC)'

PULSE_INGRESS_CHECK_DIR = dist/pulse-ingress-differential-$(FSTAR_VERSION)
.PHONY: pulse-ingress-integration-check pulse-ingress-runtime-check
pulse-ingress-integration-check: extract pulse-ingress-artifacts-check
	$(MAKE) -o extract pulse-integration-check PULSE_TABLE_ENABLED=1 PULSE_RESPONSE_ENABLED=1 PULSE_SEND_ENABLED=1 PULSE_WORKER_ENABLED=1 PULSE_INGRESS_ENABLED=1
	$(MAKE) pulse-ingress-runtime-check

pulse-ingress-runtime-check: pulse-ingress-artifacts-check
	$(MAKE) pulse-worker-runtime-check PULSE_INGRESS_ENABLED=1

.PHONY: pulse-guarded-ingress-integration-check pulse-guarded-ingress-runtime-check
pulse-guarded-ingress-integration-check: extract pulse-ingress-artifacts-check pulse-send-artifacts-check
	$(MAKE) -o extract pulse-integration-check PULSE_TABLE_ENABLED=1 PULSE_RESPONSE_ENABLED=1 PULSE_SEND_ENABLED=1 PULSE_WORKER_ENABLED=1 PULSE_INGRESS_ENABLED=1 PULSE_GUARDED_INGRESS_ENABLED=1
	$(MAKE) pulse-guarded-ingress-runtime-check

ifeq ($(ISM_BACKEND),pulse)
pulse-guarded-ingress-runtime-check: pulse-worker-runtime-check
else
pulse-guarded-ingress-runtime-check: pulse-ingress-artifacts-check pulse-send-artifacts-check
	$(MAKE) pulse-worker-runtime-check PULSE_INGRESS_ENABLED=1 PULSE_GUARDED_INGRESS_ENABLED=1
endif

pulse-ingress-artifacts-check:
	python3 migration/check_ingress_artifacts.py check --directory $(CANDIDATE_INGRESS_C_DIR) --cc '$(CC)'

pulse-ingress-differential-check: extract pulse-ingress-artifacts-check
	@mkdir -p $(PULSE_INGRESS_CHECK_DIR)
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) -O2 -I migration/c -DISM_INGRESS_LEGACY_TEST \
	  -I "$$KRML_INCLUDEDIR" -I "$$KRML_LIBDIR/dist/minimal" \
	  migration/c/pulse_ingress_smoke.c shell/link_everparse_smoke.c \
	  $(filter-out $(DIST_DIR)/DNS_ShellBoundary.c,$(C_COMPILE_SMOKE_SOURCES)) \
	  $(CANDIDATE_INGRESS_ARCHIVE) -o $(PULSE_INGRESS_CHECK_DIR)/pulse-ingress-differential
	$(PULSE_INGRESS_CHECK_DIR)/pulse-ingress-differential

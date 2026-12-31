# Use the comparison rules with the pinned F* bundle. Only the test driver includes this file.
override ISM_BACKEND := lowstar
override BUILD_LANE = exploration-$(FSTAR_VERSION)
override CANDIDATE_LANE = $(PULSE_RUST_ORACLE_LANE)
override PULSE_INGRESS_ENABLED := 1
override PULSE_GUARDED_INGRESS_ENABLED := 1
include Makefile

PULSE_RUNTIME_DIR = $(DIST_DIR)/rust-runtime
PULSE_RUNTIME_OBJ_DIR = $(OBJ_DIR)/rust-runtime
PULSE_RUNTIME_FLAGS += -DISM_TEST_RUST_INGRESS=1
PULSE_RUST_RUNTIME_SEND = $(PULSE_RUST_STREAM_DIR)/send-functions.o
PULSE_RUNTIME_ARCHIVES = $(CANDIDATE_TABLE_ARCHIVE) $(CANDIDATE_RESPONSE_ARCHIVE) $(CANDIDATE_WORKER_ARCHIVE) \
  $(PULSE_RUST_SEND_ADAPTERS) $(PULSE_RUST_RUNTIME_SEND) $(PULSE_RUST_LINK) -Wl,--gc-sections
PULSE_STREAM_OBSERVER = -Wl,--wrap=ism_pulse_ingress_fragment
PULSE_RUNTIME_PROVIDER = --rust-ingress

.PHONY: pulse-rust-runtime-test pulse-rust-runtime-archives
pulse-rust-runtime-archives: pulse-rust-ingress-shell-smoke
	$(MAKE) candidate-response-c-smoke candidate-worker-c-smoke CANDIDATE_LANE=$(PULSE_RUST_ORACLE_LANE)
	$(CC) $(PULSE_RUST_CFLAGS) -I $(PULSE_RUST_SEND_DIR) -ffunction-sections \
	  -c $(PULSE_RUST_SEND_DIR)/DNS_Migration_PulseSend.c -o $(PULSE_RUST_RUNTIME_SEND)
$(PULSE_RUNTIME_CHECKS): pulse-rust-runtime-archives

pulse-rust-runtime-test: pulse-rust-smoke everparse-verify pulse-worker-runtime-check
	$(RUSTC) -Vv > $(PULSE_RUNTIME_DIR)/rustc.txt
	sha256sum $(PULSE_RUST_STREAM_FILE) $(PULSE_RUST_STREAM_FFI) $(PULSE_RUST_SEND_ADAPTERS) $(PULSE_RUST_RUNTIME_SEND) \
	  $(PULSE_RUNTIME_BINARIES) $(MSQUIC_HOME)/lib/libmsquic.so > $(PULSE_RUNTIME_DIR)/SHA256SUMS

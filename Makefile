# Paths to your F* and KaRaMel installations
FSTAR_HOME  ?= /opt/fstar/fstar
KRML_HOME   ?= /opt/karamel
INCLUDE_DIR = $(FSTAR_HOME)/ulib/.cache

# Project Directories
SRC_DIRS    = src/protocol src/security src/transport src/logic src/concurrency spec
MIGRATION_DIR = migration
# Keep Pulse, Low*, and exploratory builds in separate directories.
include migration/toolchain.lock
ISM_BACKEND ?= pulse
ifeq ($(ISM_BACKEND),pulse)
BUILD_LANE ?= pulse-$(FSTAR_VERSION)
CANDIDATE_LANE = $(BUILD_LANE)
ifeq ($(strip $(BUILD_LANE)),)
$(error Pulse requires a separate build directory)
endif
ifneq ($(filter stable,$(BUILD_LANE)),)
$(error The stable directory belongs to the Low* baseline)
endif
LOWSTAR_ONLY = pulse-integration-check pulse-%-integration-check pulse-ingress-differential-check \
               pulse-worker-everparse-check pulse-ingress-runtime-check parser-oracle-extract pulse-parser-%
ifneq ($(filter $(LOWSTAR_ONLY),$(MAKECMDGOALS)),)
$(error Use the Low* image with ISM_BACKEND=lowstar for these comparison targets)
endif
else ifeq ($(ISM_BACKEND),lowstar)
BUILD_LANE ?= stable
ifeq ($(BUILD_LANE),pulse-$(FSTAR_VERSION))
$(error The Pulse directory requires ISM_BACKEND=pulse)
endif
else
$(error ISM_BACKEND must be pulse or lowstar)
endif
LANE_SUFFIX = $(if $(filter stable,$(BUILD_LANE)),,/$(BUILD_LANE))
OBJ_DIR     = obj$(LANE_SUFFIX)
DIST_DIR    = dist$(LANE_SUFFIX)
GENERATED_DIR = generated$(LANE_SUFFIX)
EVERPARSE_SRC_DIR = everparse
EVERPARSE_OUT_DIR = $(GENERATED_DIR)/everparse
EVERPARSE_CMD ?= everparse.sh
EVERPARSE_HOME ?= /opt/everparse
MSQUIC_HOME ?= /opt/msquic
PULSE_HOME ?= $(FSTAR_HOME)/lib/fstar/pulse
PULSE_KRML ?= $(FSTAR_HOME)/bin/krml
EVERPARSE_INCLUDE_DIRS = $(EVERPARSE_OUT_DIR) \
                         $(EVERPARSE_HOME)/src/3d/prelude/buffer \
                         $(EVERPARSE_HOME)/src/3d/prelude \
                         $(EVERPARSE_HOME)/src/lowparse \
                         $(EVERPARSE_HOME)/krmllib \
                         $(EVERPARSE_HOME)/krmllib/obj
PULSE_INCLUDE_DIRS = $(MIGRATION_DIR) \
                     $(PULSE_HOME)/common \
                     $(PULSE_HOME)/common.checked \
                     $(PULSE_HOME)/pulse \
                     $(PULSE_HOME)/pulse.checked \
                     $(PULSE_HOME)/pulse/lib \
                     $(PULSE_HOME)/pulse/lib/class

# F* configuration
FSTAR_OPTS  = --odir $(OBJ_DIR) --cache_dir $(OBJ_DIR) \
              --cache_checked_modules \
              $(addprefix --include , $(SRC_DIRS))

PULSE_PILOT_OBJ_DIR = $(OBJ_DIR)/pulse-pilot
PULSE_PILOT_RUST_DIR = $(DIST_DIR)/pulse-rust
PULSE_VALUE_PILOT = DNS.Migration.PulseShellBoundaryValue
PULSE_REF32_PILOT = DNS.Migration.PulseShellBoundaryRef32
PULSE_VALUE_PILOT_FST_FILE = $(MIGRATION_DIR)/$(PULSE_VALUE_PILOT).fst
PULSE_REF32_PILOT_FST_FILE = $(MIGRATION_DIR)/$(PULSE_REF32_PILOT).fst
PULSE_PILOT_FST_FILES = $(MIGRATION_DIR)/DNS.Migration.PulseShellBoundary.fst \
                        $(PULSE_VALUE_PILOT_FST_FILE) $(PULSE_REF32_PILOT_FST_FILE)
PULSE_PILOT_FSTAR_OPTS = --cache_checked_modules --cache_dir $(PULSE_PILOT_OBJ_DIR) \
                         $(addprefix --include , $(PULSE_INCLUDE_DIRS))
PULSE_RUST_REF_FILE = $(PULSE_PILOT_RUST_DIR)/dns/migration_pulseshellboundaryref32.rs
PULSE_RUST_VALUE_FILE = $(PULSE_PILOT_RUST_DIR)/dns/migration_pulseshellboundaryvalue.rs
PULSE_RUST_PILOT_BUNDLE = $(PULSE_REF32_PILOT)=$(PULSE_REF32_PILOT),Pulse.Lib.Pervasives
PULSE_RUST_MODULES = $(PULSE_VALUE_PILOT) $(PULSE_REF32_PILOT) Pulse.Lib.Pervasives
PULSE_RUST_SOURCE = $(PULSE_PILOT_RUST_DIR)/pulse_value_ffi.rs
PULSE_RUST_SMOKE_BIN = $(PULSE_PILOT_RUST_DIR)/pulse-rust-smoke
PULSE_RUST_FFI_LIB = $(PULSE_PILOT_RUST_DIR)/libpulse_value_ffi.a
PULSE_RUST_FFI_SMOKE_BIN = $(PULSE_PILOT_RUST_DIR)/pulse-value-ffi-smoke
PULSE_RUST_STREAM_DIR = $(DIST_DIR)/pulse-rust-stream
PULSE_RUST_STREAM_OBJ = $(OBJ_DIR)/pulse-rust-stream
PULSE_RUST_STREAM_LIB = $(PULSE_RUST_STREAM_DIR)/libpulse_stream.rlib
PULSE_RUST_STREAM_ROOT = migration/DNS.Migration.PulseStreamRust.fst
PULSE_RUST_STREAM_FILES = src/transport/DNS.QUIC.StreamModel.fst migration/DNS.Migration.PulseStream.fst \
                          $(PULSE_RUST_STREAM_ROOT) migration/DNS.Migration.PulseIngress.fst $(PULSE_RUST_INGRESS_ROOT)
PULSE_RUST_INGRESS_ROOT = migration/DNS.Migration.PulseIngressRust.fst
PULSE_RUST_STREAM_MODULES = DNS.QUIC.StreamModel DNS.Migration.PulseStream \
                            DNS.Migration.PulseStreamRust DNS.Migration.PulseIngressRust Pulse.Lib.Pervasives
PULSE_RUST_STREAM_FILE = $(PULSE_RUST_STREAM_DIR)/dns/migration_pulsestreamrust_dns_migration_pulseingressrust.rs
PULSE_RUST_STREAM_OPTS = --cache_checked_modules --cache_dir $(PULSE_RUST_STREAM_OBJ) \
                         --include src/transport $(addprefix --include ,$(PULSE_INCLUDE_DIRS))
PULSE_RUST_STREAM_BUNDLE = DNS.Migration.PulseStreamRust+DNS.Migration.PulseIngressRust=DNS.QUIC.StreamModel,DNS.Migration.PulseStream,Pulse.Lib.Pervasives
RUSTC ?= rustc
RUSTDOC ?= rustdoc

EVERPARSE_FSTAR_OPTS = --odir $(EVERPARSE_OUT_DIR) --cache_dir $(EVERPARSE_OUT_DIR) \
                       $(addprefix --include , $(EVERPARSE_INCLUDE_DIRS)) \
                       --already_cached 'Prims,LowStar,FStar,LowParse,C,EverParse3d.*,Spec'

# KaRaMel configuration
KRML_OPTS   = -drop 'FStar.Tactics.*' -drop 'FStar.Reflection.*' \
              -fsopt --include -fsopt src/concurrency \
              -bundle DNS.Protocol=DNS.Protocol,DNS.Name,DNS.Constants,DNS.RCode,DNS.Protocol.* \
              -bundle DNS.ShellBoundary=DNS.Security.Context,DNS.QUIC.*,DNS.Worker.Minimal,DNS.ShellScheduler,DNS.ShellBoundary \
              -bundle DNS.ShellResponseBoundary=DNS.ShellResponseBoundary \
              -add-include '"krml/internal/compat.h"' \
              -tmpdir $(DIST_DIR) -skip-compilation

# C syntax smoke gate for generated artifacts. This deliberately stops short of
# linking a runnable shell; it checks that the current extracted C surface and
# EverParse wrapper are consumable by a C compiler.
CC ?= cc
C_SMOKE_CFLAGS = -std=c11 -D_DEFAULT_SOURCE -D_BSD_SOURCE \
                 $(SHELL_INGRESS_CFLAGS) \
                 -I $(DIST_DIR) \
                 -I $(DIST_DIR)/internal \
                 -I $(EVERPARSE_OUT_DIR) \
                 -I $(EVERPARSE_HOME)/krmllib/dist/minimal \
                 -I $(EVERPARSE_HOME)/src/3d/prelude \
                 -I $(EVERPARSE_HOME)/src/3d/prelude/buffer
C_COMPILE_SMOKE_CFLAGS = $(C_SMOKE_CFLAGS) -fsyntax-only
C_COMPILE_SMOKE_SOURCES = $(DIST_DIR)/DNS_Protocol.c \
                          $(DIST_DIR)/DNS_ShellBoundary.c \
                          $(DIST_DIR)/DNS_ShellResponseBoundary.c \
                          $(EVERPARSE_OUT_DIR)/DNSProtocol.c \
                          $(EVERPARSE_OUT_DIR)/DNSProtocolWrapper.c \
                          shell/everparse_error.c
SMOKE_DIR ?= $(DIST_DIR)
# Empty in the stable lane. M3 supplies separately compiled objects through a
# checked C ABI; never mix F* checked files or KaRaMeL inputs across toolchains.
SHELL_INGRESS_CFLAGS ?=
SHELL_INGRESS_OBJECTS ?=
SHELL_IMPL_SOURCE ?= shell/ism_shell.c
C_LINK_SMOKE = $(SMOKE_DIR)/c-link-smoke
C_LINK_SMOKE_SOURCES = shell/link_smoke.c \
                       shell/link_proof_audit_smoke.c \
                       shell/link_protocol_smoke.c \
                       shell/link_everparse_smoke.c \
                       shell/link_shell_boundary_smoke.c \
                       shell/link_shell_response_boundary_smoke.c \
                       shell/link_shell_scaffold_smoke.c \
                       shell/link_msquic_adapter_smoke.c \
                       shell/link_msquic_runtime_smoke.c \
                       shell/link_event_queue_smoke.c \
                       shell/ism_event_queue.c \
                       shell/msquic_adapter.c \
                       shell/msquic_runtime.c \
                       $(SHELL_IMPL_SOURCE) \
                       $(C_COMPILE_SMOKE_SOURCES) $(SHELL_INGRESS_OBJECTS)
MSQUIC_CFLAGS ?= -I $(MSQUIC_HOME)/include
MSQUIC_LDFLAGS ?= -L $(MSQUIC_HOME)/lib -Wl,-rpath,$(MSQUIC_HOME)/lib -lmsquic
MSQUIC_LINK_SMOKE = $(SMOKE_DIR)/msquic-runtime-link-smoke
MSQUIC_LIFECYCLE_SMOKE = $(SMOKE_DIR)/msquic-runtime-lifecycle-smoke
MSQUIC_LISTENER_SMOKE = $(SMOKE_DIR)/msquic-runtime-listener-smoke
MSQUIC_CONNECTION_SMOKE = $(SMOKE_DIR)/msquic-runtime-connection-smoke
MSQUIC_STREAM_SMOKE = $(SMOKE_DIR)/msquic-runtime-stream-smoke
MSQUIC_STREAM_CERT = shell/msquic_loopback_cert.pem
MSQUIC_STREAM_KEY = shell/msquic_loopback_key.pem

# 1. Collect all F* source files
PROTOCOL_FST_FILES = src/protocol/DNS.Name.fst \
                     src/protocol/DNS.Protocol.fst \
                     src/protocol/DNS.Constants.fst \
                     src/protocol/DNS.RCode.fst \
                     src/protocol/DNS.Protocol.Payload.fst \
                     src/protocol/DNS.Protocol.OPT.fst \
                     src/protocol/DNS.Protocol.ParserModel.fst \
                     src/protocol/DNS.Protocol.Parser.fst \
                     src/protocol/DNS.Protocol.Parser.EverParseGenerated.fst \
                     src/protocol/DNS.Protocol.Parser.EverParseBoundary.fst \
                     src/protocol/DNS.Protocol.Serializer.fst \
                     src/protocol/DNS.Protocol.Parser.Tests.fst

ALL_FST_FILES = $(PROTOCOL_FST_FILES) \
                $(wildcard src/security/*.fst) \
                $(wildcard src/transport/*.fst) \
                $(wildcard src/logic/*.fst) \
                $(wildcard src/concurrency/*.fst) \
                $(wildcard spec/*.fsti) \
                src/protocol/DNS.ProofAudit.Model.Tests.fst \
                src/protocol/DNS.ProofAudit.Tests.fst

# Extraction is narrower than verification while most Phase 3/4 scaffolds still
# contain specification-oriented lists and Steel placeholders. It includes the
# shell-facing minimal worker/dispatcher boundary so the unverified shell can
# target an extracted API while the full worker, cache, and broader concurrency
# proofs remain verification-only.
EXTRACT_FST_FILES = $(filter-out src/protocol/%.Tests.fst, $(PROTOCOL_FST_FILES)) \
                    $(wildcard src/security/*.fst) \
                    $(filter-out src/transport/%.Tests.fst,$(wildcard src/transport/*.fst)) \
                    src/concurrency/DNS.Worker.Minimal.fst \
                    src/concurrency/DNS.ShellScheduler.fst \
                    src/concurrency/DNS.ShellBoundary.fst \
                    src/concurrency/DNS.ShellResponseBoundary.fst \
                    $(wildcard spec/*.fsti)

EVERPARSE_3D_FILES = $(wildcard $(EVERPARSE_SRC_DIR)/*.3d)
EVERPARSE_MODELS = src/protocol/DNS.Name.fst src/protocol/DNS.Protocol.fst \
                   src/protocol/DNS.Constants.fst src/protocol/DNS.Protocol.Payload.fst \
                   src/protocol/DNS.Protocol.OPT.fst src/protocol/DNS.Protocol.ParserModel.fst \
                   src/transport/DNS.QUIC.StreamModel.fst src/concurrency/DNS.Worker.MinimalModel.fst \
                   src/concurrency/DNS.Worker.QuestionModel.fst
EVERPARSE_PROOFS = src/protocol/DNS.Protocol.Parser.EverParseAdapter.fst \
                   src/protocol/DNS.Protocol.Parser.EverParseHeader.fsti \
                   src/protocol/DNS.Protocol.Parser.EverParseHeader.fst \
                   src/protocol/DNS.Protocol.Parser.EverParseName.fst \
                   src/protocol/DNS.Protocol.Parser.EverParseLabels.fsti \
                   src/protocol/DNS.Protocol.Parser.EverParseLabels.fst \
                   src/protocol/DNS.Protocol.Parser.EverParseQuestion.fsti \
                   src/protocol/DNS.Protocol.Parser.EverParseQuestion.fst

.PHONY: all verify verify-pulse-pilot assess-pulse-pilot-rust pulse-rust-smoke extract c-compile-smoke c-link-smoke msquic-runtime-compile-smoke msquic-runtime-link-smoke msquic-runtime-lifecycle-smoke msquic-runtime-listener-smoke msquic-runtime-connection-smoke msquic-runtime-stream-smoke everparse-generate everparse-verify clean

all: extract

ifeq ($(ISM_BACKEND),pulse)
verify: migration-inventory-check candidate-verify
extract: verify everparse-verify candidate-products
else
# 2. Verification Stage
# Current F*'s fly_deps accepts one root per invocation. Keep all roots (including
# local interfaces and tests), stop at the first failure, and cache dependencies.
verify:
	@mkdir -p $(OBJ_DIR)
	@echo "Verifying Source Files..."
	@for f in $(ALL_FST_FILES); do \
		$(FSTAR_HOME)/bin/fstar.exe $(FSTAR_OPTS) $$f || exit $$?; \
	done

endif

verify-pulse-pilot:
	@mkdir -p $(PULSE_PILOT_OBJ_DIR)
	@echo "Verifying Pulse migration pilot..."
	@for f in $(PULSE_PILOT_FST_FILES); do \
		$(FSTAR_HOME)/bin/fstar.exe $(PULSE_PILOT_FSTAR_OPTS) $$f || exit $$?; \
	done

define translate_pulse_rust
	@test -s $(1)/out.krml
	@$(PULSE_KRML) -tmpdir $(1) -backend rust -skip-compilation \
	  -warn-error @1@2@4@5@15 -bundle '$(2)' \
	  $(1)/out.krml >$(1)/rust-translation.log 2>&1 || { cat $(1)/rust-translation.log; exit 1; }
	@if grep -q 'ERROR translating' $(1)/rust-translation.log; then cat $(1)/rust-translation.log; exit 1; fi
endef

.PHONY: assess-pulse-stream-rust pulse-rust-stream-library pulse-rust-stream-smoke
assess-pulse-stream-rust:
	@mkdir -p $(PULSE_RUST_STREAM_OBJ) $(PULSE_RUST_STREAM_DIR)
	$(RM) $(PULSE_RUST_STREAM_DIR)/out.krml $(PULSE_RUST_STREAM_FILE) $(PULSE_RUST_STREAM_DIR)/rust-translation.log
	@for f in $(PULSE_RUST_STREAM_FILES); do \
		$(FSTAR_HOME)/bin/fstar.exe $(PULSE_RUST_STREAM_OPTS) $$f || exit $$?; \
	done
	$(FSTAR_HOME)/bin/fstar.exe $(PULSE_RUST_STREAM_OPTS) --warn_error +250 \
	  --odir $(PULSE_RUST_STREAM_DIR) --codegen krml --extract '$(PULSE_RUST_STREAM_MODULES)' \
	  $(PULSE_RUST_INGRESS_ROOT)
	$(call translate_pulse_rust,$(PULSE_RUST_STREAM_DIR),$(PULSE_RUST_STREAM_BUNDLE))
	@test -s $(PULSE_RUST_STREAM_FILE)

pulse-rust-stream-library: assess-pulse-stream-rust
	cp migration/rust/pulse_stream.rs $(PULSE_RUST_STREAM_DIR)/
	$(RUSTC) --edition=2021 --crate-type rlib -F unsafe-code $(PULSE_RUST_STREAM_DIR)/pulse_stream.rs \
	  -o $(PULSE_RUST_STREAM_LIB)

pulse-rust-stream-smoke: pulse-rust-stream-library
	$(RUSTC) --edition=2021 --test -F unsafe-code migration/rust/pulse_stream_smoke.rs \
	  --extern pulse_stream=$(PULSE_RUST_STREAM_LIB) \
	  -o $(PULSE_RUST_STREAM_DIR)/pulse-stream-smoke
	$(PULSE_RUST_STREAM_DIR)/pulse-stream-smoke
	$(RUSTDOC) --edition=2021 --test $(PULSE_RUST_STREAM_DIR)/pulse_stream.rs \
	  --extern pulse_stream=$(PULSE_RUST_STREAM_LIB)

PULSE_RUST_ORACLE_LANE = $(BUILD_LANE)/rust-stream-oracle
.PHONY: pulse-rust-stream-compare
pulse-rust-stream-compare: pulse-rust-stream-smoke
	$(MAKE) candidate-stream-c-smoke CANDIDATE_LANE=$(PULSE_RUST_ORACLE_LANE)
	$(CC) -std=c11 -Wall -Wextra -Werror -I migration/c migration/rust/pulse_stream_oracle.c \
	  dist/$(PULSE_RUST_ORACLE_LANE)/pulse-stream/libism_pulse_stream.a -o $(PULSE_RUST_STREAM_DIR)/oracle
	$(RUSTC) --edition=2021 -F unsafe-code migration/rust/pulse_stream_compare.rs \
	  --extern pulse_stream=$(PULSE_RUST_STREAM_LIB) \
	  -o $(PULSE_RUST_STREAM_DIR)/compare
	$(PULSE_RUST_STREAM_DIR)/compare $(PULSE_RUST_STREAM_DIR)/oracle

PULSE_RUST_STREAM_FFI = $(PULSE_RUST_STREAM_DIR)/libpulse_stream_ffi.a
PULSE_RUST_SHELL_FLAGS = -std=c11 -O2 -Wall -Wextra -Werror -I migration/c -I shell \
  -DISM_USE_PULSE_STREAM=1 -DISM_USE_PULSE_TABLE=1 -DISM_USE_PULSE_RESPONSE=1 \
  -DISM_USE_PULSE_SEND=1 -DISM_USE_PULSE_WORKER=1 -ffunction-sections
PULSE_RUST_REVIEWED_SHA256 = d5008b7584312b3952260a078f877699a9506d79941b4983b0050023d41d087e

.PHONY: pulse-rust-stream-shell-smoke
pulse-rust-stream-shell-smoke: pulse-rust-stream-compare
	@printf '%s  %s\n' $(PULSE_RUST_REVIEWED_SHA256) $(PULSE_RUST_STREAM_FILE) | sha256sum --check -
	$(RUSTC) --edition=2021 --crate-type staticlib -D warnings -C panic=abort -C opt-level=2 \
	  migration/rust/pulse_stream_ffi.rs --extern pulse_stream=$(PULSE_RUST_STREAM_LIB) \
	  -o $(PULSE_RUST_STREAM_FFI)
	$(CC) -std=c11 -Wall -Wextra -Werror -I migration/c migration/c/pulse_stream_smoke.c \
	  $(PULSE_RUST_STREAM_FFI) -lpthread -ldl -lm -o $(PULSE_RUST_STREAM_DIR)/ffi-smoke
	$(PULSE_RUST_STREAM_DIR)/ffi-smoke
	$(CC) -std=c11 -Wall -Wextra -Werror -I migration/c migration/rust/pulse_stream_oracle.c \
	  $(PULSE_RUST_STREAM_FFI) -lpthread -ldl -lm -o $(PULSE_RUST_STREAM_DIR)/ffi-oracle
	$(PULSE_RUST_STREAM_DIR)/compare $(PULSE_RUST_STREAM_DIR)/oracle $(PULSE_RUST_STREAM_DIR)/ffi-oracle
	$(MAKE) candidate-multiplexer-c-smoke candidate-send-c-smoke CANDIDATE_LANE=$(PULSE_RUST_ORACLE_LANE)
	$(CC) $(PULSE_RUST_SHELL_FLAGS) -c shell/ism_shell.c -o $(PULSE_RUST_STREAM_DIR)/ism_shell.o
	python3 migration/check_stream_artifacts.py selection --object $(PULSE_RUST_STREAM_DIR)/ism_shell.o
	$(CC) $(PULSE_RUST_SHELL_FLAGS) -Wl,--gc-sections migration/rust/pulse_stream_shell_smoke.c \
	  $(PULSE_RUST_STREAM_DIR)/ism_shell.o shell/pulse_stream_adapter.c shell/pulse_table_adapter.c \
	  shell/pulse_send_adapter.c dist/$(PULSE_RUST_ORACLE_LANE)/pulse-multiplexer/libism_pulse_table.a \
	  dist/$(PULSE_RUST_ORACLE_LANE)/pulse-send/libism_pulse_send.a \
	  $(PULSE_RUST_STREAM_FFI) -lpthread -ldl -lm -o $(PULSE_RUST_STREAM_DIR)/shell-smoke
	$(PULSE_RUST_STREAM_DIR)/shell-smoke

PULSE_RUST_CFLAGS = -std=c11 -O2 -D_DEFAULT_SOURCE -D_BSD_SOURCE -Wall -Wextra -Werror -I migration/c \
  -I $(FSTAR_HOME)/include/krml -I $(FSTAR_HOME)/lib/krml/dist/minimal
PULSE_RUST_INGRESS_DIR = dist/$(PULSE_RUST_ORACLE_LANE)/pulse-ingress
PULSE_RUST_SEND_DIR = dist/$(PULSE_RUST_ORACLE_LANE)/pulse-send
PULSE_RUST_GUARDED_FLAGS = $(PULSE_RUST_SHELL_FLAGS) -DISM_USE_PULSE_INGRESS=1 -DISM_USE_PULSE_GUARDED_INGRESS=1
PULSE_RUST_GUARDED_SOURCES = migration/rust/pulse_ingress_shell_smoke.c shell/ism_shell.c \
  shell/pulse_stream_adapter.c shell/pulse_table_adapter.c shell/pulse_send_adapter.c \
  dist/$(PULSE_RUST_ORACLE_LANE)/pulse-multiplexer/libism_pulse_table.a
PULSE_RUST_SEND_ADAPTERS = $(PULSE_RUST_STREAM_DIR)/rust-send.o $(PULSE_RUST_STREAM_DIR)/pending-adapter.o
PULSE_RUST_SEND_OBJECTS = $(PULSE_RUST_SEND_ADAPTERS) $(PULSE_RUST_SEND_DIR)/DNS_Migration_PulseSend.o
PULSE_RUST_LINK = $(PULSE_RUST_STREAM_FFI) -lpthread -ldl -lm

.PHONY: pulse-rust-ingress-shell-smoke
pulse-rust-ingress-shell-smoke: pulse-rust-stream-shell-smoke
	$(MAKE) candidate-ingress-c-smoke CANDIDATE_LANE=$(PULSE_RUST_ORACLE_LANE)
	$(CC) $(PULSE_RUST_CFLAGS) -I $(PULSE_RUST_INGRESS_DIR) -DISM_INGRESS_DIRECT_TEST \
	  migration/c/pulse_ingress_smoke.c $(PULSE_RUST_INGRESS_DIR)/DNS_Migration_PulseIngress.o \
	  $(PULSE_RUST_LINK) -o $(PULSE_RUST_STREAM_DIR)/ingress-compare
	$(PULSE_RUST_STREAM_DIR)/ingress-compare
	$(CC) $(PULSE_RUST_CFLAGS) -I $(PULSE_RUST_SEND_DIR) \
	  -DDNS_Migration_PulseSend_ingress_while_pending=ism_rust_ingress_while_pending \
	  -c migration/c/ism_pulse_send.c -o $(PULSE_RUST_STREAM_DIR)/rust-send.o
	$(CC) $(PULSE_RUST_CFLAGS) -I $(PULSE_RUST_SEND_DIR) \
	  -c migration/rust/pulse_pending_adapter.c -o $(PULSE_RUST_STREAM_DIR)/pending-adapter.o
	$(CC) $(PULSE_RUST_CFLAGS) -I $(PULSE_RUST_SEND_DIR) -DISM_SEND_INGRESS_DIRECT_TEST \
	  migration/c/pulse_send_ingress_smoke.c $(PULSE_RUST_SEND_OBJECTS) \
	  $(PULSE_RUST_LINK) -o $(PULSE_RUST_STREAM_DIR)/pending-compare
	$(PULSE_RUST_STREAM_DIR)/pending-compare
	$(CC) $(PULSE_RUST_GUARDED_FLAGS) -Wl,--gc-sections $(PULSE_RUST_GUARDED_SOURCES) \
	  $(PULSE_RUST_INGRESS_DIR)/libism_pulse_ingress.a $(PULSE_RUST_SEND_DIR)/libism_pulse_send.a \
	  -o $(PULSE_RUST_STREAM_DIR)/guarded-c
	$(PULSE_RUST_STREAM_DIR)/guarded-c
	$(CC) $(PULSE_RUST_GUARDED_FLAGS) -DISM_TEST_RUST_INGRESS -Wl,--gc-sections $(PULSE_RUST_GUARDED_SOURCES) \
	  $(PULSE_RUST_SEND_OBJECTS) $(PULSE_RUST_LINK) -o $(PULSE_RUST_STREAM_DIR)/guarded-rust
	$(PULSE_RUST_STREAM_DIR)/guarded-rust

.PHONY: pulse-rust-runtime-check
pulse-rust-runtime-check:
	$(MAKE) -f migration/rust_runtime.mk pulse-rust-runtime-test

assess-pulse-pilot-rust: verify-pulse-pilot
	@mkdir -p $(PULSE_PILOT_RUST_DIR)
	$(RM) $(PULSE_PILOT_RUST_DIR)/out.krml $(PULSE_RUST_REF_FILE) $(PULSE_RUST_VALUE_FILE) $(PULSE_PILOT_RUST_DIR)/rust-translation.log
	$(FSTAR_HOME)/bin/fstar.exe $(PULSE_PILOT_FSTAR_OPTS) --warn_error +250 \
	  --odir $(PULSE_PILOT_RUST_DIR) --codegen krml --extract '$(PULSE_RUST_MODULES)' \
	  $(PULSE_REF32_PILOT_FST_FILE)
	$(call translate_pulse_rust,$(PULSE_PILOT_RUST_DIR),$(PULSE_RUST_PILOT_BUNDLE))
	@test -s $(PULSE_RUST_REF_FILE)
	@test -s $(PULSE_RUST_VALUE_FILE)

pulse-rust-smoke: assess-pulse-pilot-rust
	cp $(MIGRATION_DIR)/rust/pulse_value_ffi.rs $(PULSE_RUST_SOURCE)
	$(RUSTC) --edition=2021 --test $(PULSE_RUST_SOURCE) -o $(PULSE_RUST_SMOKE_BIN)
	$(PULSE_RUST_SMOKE_BIN)
	$(RUSTC) --edition=2021 --crate-type staticlib $(PULSE_RUST_SOURCE) -o $(PULSE_RUST_FFI_LIB)
	$(CC) -std=c11 -Wall -Wextra -Werror $(MIGRATION_DIR)/rust/pulse_value_ffi_smoke.c \
	  $(PULSE_RUST_FFI_LIB) -lpthread -ldl -lm -o $(PULSE_RUST_FFI_SMOKE_BIN)
	$(PULSE_RUST_FFI_SMOKE_BIN)

ifeq ($(ISM_BACKEND),lowstar)
# 3. Extraction Stage
extract: everparse-verify verify
	@echo "Extracting to C in $(DIST_DIR)..."
	mkdir -p $(DIST_DIR)
	# Remove obsolete generated headers before extraction so an incremental build cannot reuse them.
	$(RM) $(DIST_DIR)/EverCrypt_AEAD.h $(DIST_DIR)/EverCrypt_Cipher.h
	$(KRML_HOME)/krml $(KRML_OPTS) $(EXTRACT_FST_FILES)
	python3 migration/check_retired_security.py --generated $(DIST_DIR)

c-compile-smoke: extract
	@echo "Syntax-checking generated C artifacts..."
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_COMPILE_SMOKE_CFLAGS) \
	  -I "$$KRML_INCLUDEDIR" \
	  -I "$$KRML_LIBDIR/dist/minimal" \
	  $(C_COMPILE_SMOKE_SOURCES)

c-link-smoke: extract
	@echo "Linking generated C boundary smoke binary..."
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) \
	  -I "$$KRML_INCLUDEDIR" \
	  -I "$$KRML_LIBDIR/dist/minimal" \
	  $(C_LINK_SMOKE_SOURCES) \
	  -o $(C_LINK_SMOKE) && \
	python3 migration/check_retired_security.py --binary $(C_LINK_SMOKE) && \
	$(C_LINK_SMOKE)

msquic-runtime-compile-smoke: extract
	@echo "Syntax-checking real MsQuic runtime callback wrappers..."
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_COMPILE_SMOKE_CFLAGS) $(MSQUIC_CFLAGS) \
	  -DISM_ENABLE_MSQUIC=1 \
	  -I "$$KRML_INCLUDEDIR" \
	  -I "$$KRML_LIBDIR/dist/minimal" \
	  shell/msquic_runtime.c \
	  shell/msquic_connection_runtime.c

endif

msquic-runtime-link-smoke: extract
	@echo "Linking real MsQuic runtime library smoke binary..."
	$(CC) -std=c11 $(MSQUIC_CFLAGS) \
	  shell/msquic_link_smoke.c \
	  $(MSQUIC_LDFLAGS) \
	  -o $(MSQUIC_LINK_SMOKE)
	$(MSQUIC_LINK_SMOKE)

msquic-runtime-lifecycle-smoke: extract
	@echo "Linking real MsQuic object lifecycle smoke binary..."
	$(CC) -std=c11 $(MSQUIC_CFLAGS) \
	  shell/msquic_lifecycle_smoke.c \
	  $(MSQUIC_LDFLAGS) \
	  -o $(MSQUIC_LIFECYCLE_SMOKE)
	$(MSQUIC_LIFECYCLE_SMOKE)

msquic-runtime-listener-smoke: extract
	@echo "Linking real MsQuic listener start smoke binary..."
	$(CC) -std=c11 $(MSQUIC_CFLAGS) \
	  shell/msquic_listener_smoke.c \
	  $(MSQUIC_LDFLAGS) \
	  -o $(MSQUIC_LISTENER_SMOKE)
	$(MSQUIC_LISTENER_SMOKE)

ifeq ($(ISM_BACKEND),lowstar)
msquic-runtime-connection-smoke: extract
	@echo "Linking real MsQuic connection callback smoke binary..."
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(MSQUIC_CFLAGS) \
	  -DISM_ENABLE_MSQUIC=1 \
	  -I "$$KRML_INCLUDEDIR" \
	  -I "$$KRML_LIBDIR/dist/minimal" \
	  shell/msquic_connection_smoke.c \
	  shell/msquic_connection_runtime.c \
	  shell/msquic_runtime.c \
	  shell/ism_event_queue.c \
	  shell/msquic_adapter.c \
	  $(SHELL_IMPL_SOURCE) \
	  $(C_COMPILE_SMOKE_SOURCES) \
	  $(SHELL_INGRESS_OBJECTS) \
	  -o $(MSQUIC_CONNECTION_SMOKE) && \
	python3 migration/check_retired_security.py --binary $(MSQUIC_CONNECTION_SMOKE) && \
	$(MSQUIC_CONNECTION_SMOKE)

msquic-runtime-stream-smoke: extract
	@echo "Linking real MsQuic loopback stream smoke binary..."
	KRML_INCLUDEDIR="$$($(KRML_HOME)/krml -locate-include)"; \
	KRML_LIBDIR="$$($(KRML_HOME)/krml -locate-krmllib)"; \
	$(CC) $(C_SMOKE_CFLAGS) $(MSQUIC_CFLAGS) \
	  -DISM_ENABLE_MSQUIC=1 \
	  -I "$$KRML_INCLUDEDIR" \
	  -I "$$KRML_LIBDIR/dist/minimal" \
	  shell/msquic_stream_smoke.c \
	  shell/msquic_connection_runtime.c \
	  shell/msquic_runtime.c \
	  shell/ism_event_queue.c \
	  shell/msquic_adapter.c \
	  $(SHELL_IMPL_SOURCE) \
	  $(C_COMPILE_SMOKE_SOURCES) \
	  $(SHELL_INGRESS_OBJECTS) \
	  $(MSQUIC_LDFLAGS) \
	  -pthread \
	  -o $(MSQUIC_STREAM_SMOKE) && \
	python3 migration/check_retired_security.py --binary $(MSQUIC_STREAM_SMOKE) && \
	$(MSQUIC_STREAM_SMOKE) $(MSQUIC_STREAM_CERT) $(MSQUIC_STREAM_KEY)

endif

# 4. EverParse generation scaffold
everparse-generate:
	@mkdir -p $(EVERPARSE_OUT_DIR)
	@command -v $(EVERPARSE_CMD) >/dev/null 2>&1 || { \
		echo "EverParse command '$(EVERPARSE_CMD)' was not found."; \
		echo "Set EVERPARSE_CMD to everparse.sh or bin/3d.exe from an EverParse release."; \
		exit 127; \
	}
	$(EVERPARSE_CMD) --odir $(EVERPARSE_OUT_DIR) --no_clang_format $(EVERPARSE_3D_FILES)

everparse-verify: everparse-generate
	@test -s $(EVERPARSE_OUT_DIR)/DNSProtocol.fst
	@test -s $(EVERPARSE_OUT_DIR)/DNSProtocol.fsti
	@test -s $(EVERPARSE_OUT_DIR)/DNSProtocol.c
	@test -s $(EVERPARSE_OUT_DIR)/DNSProtocol.h
	@test -s $(EVERPARSE_OUT_DIR)/DNSProtocolWrapper.c
	@test -s $(EVERPARSE_OUT_DIR)/DNSProtocolWrapper.h
	@for src in $(EVERPARSE_MODELS) $(EVERPARSE_PROOFS); do \
	  $(EVERPARSE_HOME)/bin/fstar.exe $(EVERPARSE_FSTAR_OPTS) \
	    --include src/protocol --include src/transport --include src/concurrency \
	    --cache_checked_modules $$src || exit $$?; \
	done
	@echo "EverParse DNSProtocol subset generated and verified."

# 4. Cleanup
clean:
	rm -rf $(OBJ_DIR) $(DIST_DIR) $(GENERATED_DIR) .depend

include migration/candidate.mk

.PHONY: check
check: verify everparse-verify extract c-compile-smoke c-link-smoke \
       msquic-runtime-compile-smoke msquic-runtime-link-smoke msquic-runtime-lifecycle-smoke \
       msquic-runtime-listener-smoke msquic-runtime-connection-smoke msquic-runtime-stream-smoke

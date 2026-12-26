# High-Assurance DNS-over-QUIC Server: Implementation Plan

This document outlines the design, architecture, and phased implementation of a mathematically verified DNS-over-QUIC (DoQ) server using F*, Low*, and the Project Everest ecosystem.

## Proof-audit scope (2026-09-12)

The end-to-end server is a goal, not a current guarantee. Implemented component
contracts and remaining gates are summarized in [THREAT_MODEL.md](THREAT_MODEL.md).
The current linked worker is a minimal question-echo/FORMERR responder, not the
authoritative/recursive worker described by the target architecture below.
The historical RFC matrix records partial features and examples, not universal
RFC correctness proofs or external-validator equivalence.

Audit remediation adds wire-order/case-insensitive names, contextual compression
targets, checked successful serialization round-trips, byte-exact buffer-parser
soundness, active/available stream-slot swapping, semantic sequential allocation
and cache contracts, aged TTLs, bailiwick-checked insertion, and explicit FIN and
zero-ID enforcement. Body-count fragmentation equivalence is proved; complete
callback traces, byte accumulation, and C failure handling also have executable
regressions but do not constitute a whole-runtime trace theorem.

Keep separate promotion gates for external EverParse success/failure semantics,
complete DNS/zone/RRset behavior, genuine concurrent ownership, and production
extraction/scheduler/multi-send integration. No mock interface may be relabeled
as a proof of these properties.

## 1. Project Objectives

- **Mathematically Proven Safety:** Eliminate buffer overflows, use-after-free errors, and data races through formal verification.
- **Modern Standards Compliance:** Implement DNS-over-QUIC (RFC 9250) using TLS 1.3 (RFC 8446).
- **Single-Binary Multi-threading:** High-performance execution using a task-based scheduler without relying on process isolation.
- **Parser-Rejecting Security:** Discard malformed or unauthorized packets at the verification boundary before they reach the logic core.
- **Post-Quantum Readiness:** Support for Hybrid Key Exchange (X25519 + ML-KEM) to protect against future quantum adversaries.

## 2. High-Level Architecture

The server follows a "Defensive Ring" architecture, separating the unverified I/O shell from the verified logic core. See [DECISIONS.md](DECISIONS.md) for the accepted architecture and trusted-boundary decisions, and [UNVERIFIED_SHELL.md](UNVERIFIED_SHELL.md) for the shell/core ownership and scheduling contract.

### Target Architectural Layers (not current guarantees)

1. **Unverified Shell (C):** Handles POSIX sockets, thread scheduling, maintained QUIC/TLS stack integration, authenticated stream delivery, and the documented buffer-ownership contract.
2. **DoQ Ingress Boundary:** Accepts authenticated QUIC stream bytes from the shell, enforces DoQ length framing, and hands complete DNS messages to parsing.
3. **The Gatekeeper (EverParse):** Validates the DNS wire format against the formal specification. Rejects any non-conforming input.
4. **Verified Core Logic (F*):** Implements Radix Tree lookups, Wildcard matching, and CNAME chasing.
5. **Concurrent Memory (Pulse target):** Eventually manages the shared recursive cache using separation logic; real concurrent invariants remain separate from the sequential migration.

---

## 3. Implementation Roadmap

Roadmap status is tracked in terms of maturity, not only feature names. The maturity levels are defined in [DECISIONS.md](DECISIONS.md).

### Phase Definition of Done
Phase completion gates are recorded in [DECISIONS.md](DECISIONS.md). Keep this roadmap aligned with those gates when updating phase status.

### Cross-cutting: Pulse migration and toolchain update

**Status:** M1 implemented (2026-09-19), M2 implemented (2026-09-20),
M3 implemented (2026-09-22); M4 in progress (table slice, 2026-10-01), M5 planned.
Accepted in DR-0017. Migrate the imperative
Low* implementation and proofs to **Pulse → KaRaMeL → C**, retaining the C shell,
MsQuic, and EverParse parser path. Rust extraction remains an independent
experiment, not a prerequisite or promotion gate for this migration.

The September 18 evaluation verified the existing pilots on F* `v2026.09.13`,
but they do not implement the real stream lifecycle or replace a linked
boundary. No blocking Pulse language feature gap has been identified; C-path
implementation and proof preservation were subsequently demonstrated for the
stream boundary in M2/M3; remaining imperative surfaces still need migration.
The reference pilot's Rust extraction failure is not evidence of a C blocker.

Execute these milestones in order, keeping the stable build available:

1. **M1 — Reproducible candidate lane and contract inventory.** Start from the
   evaluated F* `v2026.09.13` or explicitly select and evaluate a newer release;
   pin F*, its compatible KaRaMeL revision, and solver versions. Record the
   EverParse and C toolchain versions separately. Fix the current multi-file
   verification invocation for `fly_deps`, isolate each lane's caches/artifacts,
   and inventory every legacy Low*/HyperStack/Steel dependency with its current
   contracts, callers, extraction status, and migration disposition. Keep
   `v2026.03.24` as the stable baseline; do not change the mainline pin here.
   Exit: a reproducible candidate build and an explicit contract/ABI checklist.
   Implemented by `Containerfile.candidate`, `migration/toolchain.lock`,
   `make candidate-check`, and the checked
   [source inventory](PULSE_MIGRATION_INVENTORY.md). M1's original C smoke is
   value-only; M2/M3 expand the gate. See DR-0018 for original scope and limits.
2. **M2 — Shared semantics and a real Pulse ingress boundary.** Factor the
   stream transition model into Low*-independent F* definitions usable by both
   lanes. Port the actual `DNS.QUIC.StreamMapping` behavior, including split
   prefixes, declared lengths, `AwaitingFin`, zero ID, terminal states, and
   excess-byte rejection. Specify valid states and prove the Pulse operations
   implement the shared model while preserving the existing bounds, mutation,
   and ownership obligations for contexts and message buffers. Preserve the
   body-fragmentation lemma; add the evaluation's invalid/closed-state cases
   to the existing audit regressions. Exit: equivalent written contracts and
   a verified boundary, not merely the existing capacity-counter pilot.
   Implemented by `DNS.QUIC.StreamModel`, the ABI-preserving stable
   `StreamMapping` bridge, and `DNS.Migration.PulseStream`. Both lanes prove
   exact transitions and byte-copy footprints; Pulse uses real reference/array
   ownership and preserves valid phases. Shared and imperative regressions are
   required by `make candidate-stream-verify` / `make candidate-check`, with
   invalid/closed cases retained in the stable audit tests. See DR-0019 and the
   [contract correspondence](PULSE_MIGRATION_INVENTORY.md#m2-contract-correspondence)
   for assumptions and deliberately unchanged invalid-state behavior.
   Pulse C extraction and runtime substitution are covered by M3, not M2 alone.
3. **M3 — C extraction and shell integration.** Add dedicated Pulse-to-C
   extraction, compile, and link gates. Exercise real references and byte
   buffers; inspect generated C, erased proofs, integer behavior, runtime
   dependencies, and compiler warnings. Preserve the shell ABI or document and
   test a narrow adapter, including phase codes, layout, ownership, and lifetime
   rules. Route the actual MsQuic receive/FIN path through the replacement and
   run the existing audit and callback tests plus live loopback. A temporary
   mixed Low*/Pulse build may join independently built components only through
   an explicit C ABI, never by mixing incompatible checked/extraction artifacts.
   Exit: one integrated Pulse/C boundary with unchanged component guarantees.
   Implemented by checked real-port C extraction, a versioned neutral ABI and
   two explicit C marshalers. `candidate-check` tests the extracted references/
   arrays; `pulse-integration-check` checks artifact provenance/selection, 1071
   differential cases and all existing C/MsQuic smokes with Pulse ingress/FIN.
   See [DR-0020](DECISIONS.md#dr-0020-integrate-the-pulse-stream-port-through-a-versioned-c-only-boundary)
   and [PULSE_C_ABI.md](PULSE_C_ABI.md). Marshalers remain trusted C with explicit
   ownership/lifetime obligations, not a new ownership theorem. Stable defaults
   and tool pins are unchanged; M4/M5 remain open.
4. **M4 — Remaining imperative surfaces.** Port stream-table lookup/allocation/
   close, ingress/egress, send completion, minimal worker and shell/scheduler
   boundaries, then parser buffer adapters, full-worker buffers, and sequential
   cache operations. Reuse pure DNS/name/serializer/zone models where possible.
   Preserve byte-exact parser soundness, successful serializer round trips,
   stream preservation, and cache TTL/bailiwick contracts. For unused legacy
   security and compatibility modules, either port them or explicitly retire
   their interfaces/callers and record the effect on the trusted inventory.
   Do not obtain a passing build by silently excluding existing proofs or
   adding admissions. Exit: every inventoried module has a reviewed disposition
   and no required mainline module depends on removed Low* APIs.
   First slice: `DNS.Migration.PulseMultiplexer` proves real pointer-table
   lookup/allocation/close, exact slot permutation and preservation of other
   contexts. Shared permutation lemmas remain checked by both compilers;
   imperative proof regressions and standalone extracted C tests are required
   by `candidate-check`. See DR-0021 and the
   [table correspondence](PULSE_MIGRATION_INVENTORY.md#m4-table-contract-correspondence).
   Table lifecycle is now integrated in the separate `pulse-table-integration-check`
   lane through a bounded C-only snapshot ABI (DR-0022); it selects shell
   find/open/reset/completion alongside Pulse ingress/FIN. The M3-only lane and
   stable defaults remain available. The adapters remain trusted C.
   Only the earlier lanes and stable wrappers retain the Low* worker lookup. The first response slice
   (DR-0023) adds shared byte-exact framing semantics, a stronger stable wrapper
   postcondition without new preconditions, and real Pulse array framing proofs
   and regressions required by `candidate-check`. DR-0024 adds strict checked C
   extraction and the separate `pulse-response-integration-check` lane, selecting
   framing alongside ingress/FIN and table lifecycle through a reviewed C-only
   boundary. Its two response adapters remain trusted, and the stable descriptor
   handoff is retained. Default and older mixed lanes are unchanged. DR-0025 adds
   a proof-only sealed pending-send API: exact descriptor, mismatch retention,
   matching completion/drop close and ownership return. DR-0026 separates sealed
   response storage from a guarded connection resource, permitting unrelated
   lookup/open/close and tracking the reserved context through compaction.
   Completion removes that context even if a duplicate ID moves ahead of it;
   truthful transport release remains trusted. DR-0027 adds sealed, non-wrapping
   per-slot generations, same-ID replay rejection and idle-duplicate handling.
   DR-0028 adds strict send C extraction and a reviewed standalone persistent
   session ABI, with direct/neutral tests and checked allocation-failure paths.

   DR-0030 adds the separate `pulse-send-integration-check` lane.
   It retains original identities through callbacks and queues and selects generated guarded table operations while a send is pending.
   It tests replay, allocation failure, submission failure, table interleaving, teardown, and live MsQuic exchange.
   The persistent shadow mapping, truthful release, callback routing, serialization, and namespace draining remain trusted.
   See [PULSE_SEND_INTEGRATION.md](PULSE_SEND_INTEGRATION.md).

   DR-0031 adds a proof-only minimal-worker slice for FORMERR and empty-NOERROR headers.
   A shared byte model specifies exact output, result lengths, unchanged tails, and no-write rejection.
   The stable builders retain their preconditions and executable writes.
   Pulse requires separate owned arrays and preserves source bytes and compatible caller-framed resources.

   DR-0032 adds the question-echo selector and a Pulse-facing validator callback contract.
   The shared model covers exact question bytes, the bounded name scan, zero-ID rejection, and conditional NOERROR/FORMERR selection.
   The callback must preserve request bytes.
   No result-semantics axiom or generated-validator equivalence claim is part of this slice.

   The candidate gate requires the worker proofs and standalone C tests without runtime selection.
   The worker now has strict C extraction and a standalone neutral ABI.
   The stable bridge gate links the actual EverParse validator and compares the Pulse worker with the stable worker.
   DR-0034 adds the fifth opt-in lane for both question-selector shell entry points.
   It uses the actual EverParse bridge and retains response framing, send identities, and queued completion.
   The trusted shell adapter rejects all pending sends to protect the full borrowed allocation.
   DR-0035 extends the same lane to all four header-only shell helpers through worker ABI version 2.
   These helpers retain ID echo and exact header bytes without calling EverParse.
   The lane requires separate storage and rejects all pending sends.
   DR-0056 adds worker ABI version 3. Pulse selects the first active match and handles the stream phase for all six helpers.
   In the parser build, Pulse also selects the response from the parser result.
   See [the worker ABI contract](PULSE_WORKER_C_ABI.md) and [integration review](PULSE_WORKER_INTEGRATION.md).
   This does not complete M4 or promote the toolchain.

   DR-0057 adds a standalone Pulse dispatcher for the three shell events.
   The stable and Pulse contracts specify the phase and bytes after ingress, the ready response, and the table after completion.
   The candidate gate verifies the proofs and runs the generated C union. The runtime keeps its separate helpers.

   DR-0058 ports the full worker buffers and sequential loop to Pulse.
   Both compilers verify the shared zone, parser, serializer, and byte contracts.
   The full worker still needs extraction and runtime integration.
   See [the full worker proofs](PULSE_MIGRATION_INVENTORY.md#full-worker-proofs).

   DR-0059 ports the sequential cache to Pulse. Both compilers verify the same first-slot model.
   Pulse requires the caller to own the table and the entries of the first active shard.
   Extraction, concurrent access, and a complete resolver policy remain open.
   See [the sequential cache proofs](PULSE_MIGRATION_INVENTORY.md#sequential-cache-proofs).

   DR-0060 records the [M4 inventory review](PULSE_MIGRATION_INVENTORY.md#m4-inventory-review).
   DR-0061 retires [three empty interfaces](PULSE_MIGRATION_INVENTORY.md#empty-interfaces-and-rollback) and keeps the context type and cache permission.
   The candidate verifies 64 of 89 files. The stable build alone verifies 24 files.
   EverParse verifies the remaining adapter separately.
   Retire the unused gateway and handshake models with their abstract interfaces before the final M4 review.
   Keep the parser arithmetic helpers until the release parser has a replacement.

   DR-0036 removes the remaining legacy helper calls from the selected worker shell object.
   Response ABI version 2 supplies synchronous descriptor preparation with exact fields and unchanged owned bytes.
   The existing send operation remains separate.
   This does not remove stable generated types or complete M4.

   DR-0037 removes generated shell types from the selected worker runtime.
   A separate runtime build checks dependency files and linked symbols for legacy dependencies.
   Baseline comparisons retain the actual legacy shell through a test-only field bridge.
   Remaining M4 ports and M5 promotion stay open.

   DR-0038 adds the combined ingress proof.
   It proves exact data-then-FIN effects and preserves separate input ownership.
   DR-0039 adds checked C extraction, a neutral ABI, and standalone comparisons.
   The existing five lanes still call the individual data and FIN operations.

   DR-0040 adds a sixth lane with combined queued fragments and guarded receive storage.
   It retains duplicate-FIN handling and pending-send protection.
   See [the ingress integration review](PULSE_INGRESS_INTEGRATION.md).

   DR-0041 adds guarded ingress while a send is pending.
   The proof preserves the pending response, reserved context, send identity, and exact fragment effects.
   DR-0042 adds checked extraction and send ABI version 2 for this operation.
   DR-0043 selects guarded ingress in a seventh opt-in lane.
   Send ABI version 3 adds an input check before receive copies.
   The C adapters and live/session mapping remain trusted.
   See [the guarded ingress integration review](PULSE_GUARDED_INGRESS_INTEGRATION.md) for the pending-state compatibility exception.

5. **M5 — Promote the toolchain.** On a clean candidate build, pass `make verify`,
   `make everparse-verify`, `make extract`, `make c-compile-smoke`,
   `make c-link-smoke`, and all existing `msquic-runtime-*-smoke` gates with the
   replacement selected. Keep baseline checks and candidate checks for the
   migrated scope required during migration; retain non-blocking latest-release
   exploration separately.
   Review contract coverage, trusted boundaries, extraction warnings, and
   resource/performance regressions before updating the stable Containerfile,
   Makefile, CI, README, and toolchain decision together. Archive the baseline
   pins and rollback instructions before removing obsolete dependencies.

Tests supplement, but do not replace, preservation proofs. The migration must
not weaken existing specifications or silently widen the trusted boundary.
Sequential exclusive access remains the scheduling assumption. Real concurrency,
full DNS semantics, external-validator equivalence, and production worker
expansion remain separate work; migration alone does not close those audit gaps.
Track completion in [TODO.md](TODO.md#pulse-to-c-migration-and-toolchain-update).

### Phase 1: Formalized Wire Format & Verified Parsing
*Goal: Create a zero-copy, verified parser and serializer for modern DNS messages.*
- **Scope:** RFC 1034, RFC 1035, RFC 2181, RFC 3597, RFC 6891, RFC 6895, RFC 7830, RFC 8467, RFC 9267, RFC 9499.
- **Parser Strategy:** The handwritten parser is the bootstrap/reference parser; EverParse remains the production target. See [DECISIONS.md](DECISIONS.md).
- **Equivalence Contract:** The current boundary/reference equivalence contract
  and generated-subset limits are recorded in
  [PARSER_EQUIVALENCE.md](PARSER_EQUIVALENCE.md).
- **Tasks:**
  - Define `DNS_Packet`, `Header`, `Question`, and 43+ `Resource Record` types in F*.
  - Implement bidirectional mapping between F* sum types and IANA numeric constants.
  - Implement recursive `parse_qname` with fuel-based termination to mitigate pointer-loop attacks.
  - Stabilize the handwritten reference parser and tests.
  - Add the minimal response serializer boundary for header, uncompressed names, RR fields, and OPT/Padding responses.
  - Add full-packet serialization with explicit DNS section-count checks.
  - Generate or integrate the EverParse parser/serializer.
  - Compare or migrate away from the handwritten reference parser before declaring Phase 1 production-ready.
- **Verification:** Prove the parser is "total" and "parser-rejecting" for all malformed inputs.

### Phase 2: DoQ Transport and TLS Security
*Goal: Establish verified DoQ stream handling above a maintained QUIC/TLS shell stack.*
- **Scope:** RFC 8310, RFC 8446, RFC 8914, RFC 9000, RFC 9001, RFC 9002, RFC 9250.
- **Sub-phases:**
  - **2A: DNS-over-QUIC framing:** Implement the RFC 9250 two-octet DNS message length prefix, reject malformed frame boundaries, and prove bounds on frame accumulation.
  - **2B: Stream accumulation:** Implement `ReadingLength`, `ReadingLengthHigh`, `ReadingMessage`, `AwaitingFin`, `Processing`, and cleanup transitions without admitted state changes; require a zero ID and exact body length before peer FIN permits processing.
  - **2C: Stream multiplexing:** Implement stream lookup/allocation/close with explicit resource bounds and denial-of-service behavior.
  - **2D: Shell TLS/AEAD contract:** Replace the current trusted AEAD decrypt adapter path with an authenticated stream-byte contract exported by the MsQuic shell stack. Current work adds `DNS.QUIC.MsQuicIngress.handle_authenticated_stream_fragment` as the verified ingress boundary.
  - **2E: Transport lifecycle contract:** Document session teardown, key update, authentication, and forward-secrecy requirements as shell-stack obligations.
  - **2F: MsQuic shell integration:** Wire MsQuic as the preferred maintained QUIC/TLS implementation in the unverified shell, keeping its trust assumptions visible. Current work defines ingress and egress F* handoff boundaries, routes worker response bytes into a caller-provided Low* response buffer, wraps response bytes with the RFC 9250 two-octet DoQ length prefix before preparing a MsQuic send descriptor, exposes a send-completion/drop cleanup boundary that closes the stream, adds generated C ingress, minimal worker response, scheduler-helper, response handoff/completion, and stream-reset/drop ABIs, adds a verified shell-event dispatcher over those boundaries, adds a fixed-capacity C shell scaffold that owns connection/stream buffers over the generated ABIs, adds a MsQuic-shaped C adapter scaffold whose fake callback smoke coverage exercises validated question-echo and FORMERR responses plus single-send in-flight tracking and reset/drop cleanup, adds a fixed-capacity C shell event queue that services derived ready responses synchronously when ingress reaches `Processing`, adds a real-MsQuic stream callback seam that copies `QUIC_STREAM_EVENT` receive bytes into shell-owned ingress storage before queueing and maps send-completion/reset events into that queue/adapter path, adds a real-MsQuic connection callback seam that accepts listener `NEW_CONNECTION` events, sets connection configuration, maps peer-started streams into fixed shell-owned stream slots, and installs the stream callback, checks those callback seams against a pinned upstream `msquic.h` header in CI, adds a fake-API behavior smoke for listener new-connection handling, peer-started stream mapping, stream callback installation, shutdown cleanup, and rejected-stream closure, links/runs a no-network `MsQuicOpen2`/`MsQuicClose` smoke against the pinned MsQuic shared library, opens/closes no-network MsQuic registration, configuration, and listener handles, starts/stops a loopback listener on an ephemeral local port, and runs a live loopback stream smoke with test-only credentials through the receive and real `StreamSend` callback boundaries; production polling, timer handling, rich-dispatcher C ABI coverage, production event-loop integration, allocation, and multi-send support remain.
- **Tasks:**
  - Define `Connection_Context` to manage ephemeral keys and session state.
  - Implement the QUIC Stream state machine (Accumulator) for handling fragmented frames.
  - Implement the Stream ID Multiplexer to support concurrent queries without Head-of-Line blocking.
- **Verification:** Prove memory safety for buffer copies (`blit`) and ensure keys are zeroed out after session termination (Forward Secrecy).

### Phase 3: Verified Core Logic & Backend
*Goal: Functional correctness of lookup and response generation.*
- **Scope:** RFC 2308, RFC 4592, RFC 5452.
- **Tasks:**
  - Implement the **Authoritative Radix Tree** (Trie) for O(log n) lookups.
  - Implement **CNAME Chasing** with a verified hop-count limit to prevent exhaustion loops.
  - Implement **Bailiwick Validation** to prevent cache poisoning in recursive results.
  - Extend the **Verified Cache** beyond the first slot. DR-0059 covers sequential ownership and TTL contracts.
- **Verification:** Prove that lookup functions always terminate and never leak data between query contexts.

### Phase 4: Secure Concurrency & I/O Integration
*Goal: Thread-safe execution using Pulse, after the sequential migration.*
- **Tasks:**
  - Implement a **Sharded Concurrent Cache** using real Pulse invariants to prove the absence of data races.
  - Create the **Worker Thread Harness** to coordinate parsing, logic, and response generation.
  - Integrate with the documented [Unverified Shell](UNVERIFIED_SHELL.md) for UDP/QUIC socket I/O.
- **Verification:** Use F*'s separation logic to prove that threads cannot interfere with each other's memory regions.

### Phase 5: Hardening & Supply Chain Verification
*Goal: Final binary extraction and formal audit.*
- **Tasks:**
  - Extract verified F*/Pulse code to C using **KaRaMeL** after migration; retain the pinned Low* baseline until promotion.
  - Perform **Grammar-Based Fuzzing** using EverParse specs as a seed source.
  - Transition to **Post-Quantum Cryptography**:
    - Implement Hybrid ML-KEM + X25519 Key Exchange.
    - Implement ML-DSA (Dilithium) for identity verification.
- **Verification:** Compile using the **CompCert** verified compiler to ensure the final binary matches the formal model.

---

## 4. Technical Stack
The accepted stack decision is recorded in [DECISIONS.md](DECISIONS.md).

---

## 5. Verification, Extraction, and CI

Verification, extraction, C syntax checking, and C link smoke checking are separate gates. Current extraction, `make c-compile-smoke`, and `make c-link-smoke` are generated-artifact smoke tests until the remaining warning-15 debt is acceptable for CI and the shell is linkable. See [DECISIONS.md](DECISIONS.md).

The extraction gate verifies all scaffold modules and sends the current protocol/security/transport boundary plus `DNS.Worker.Minimal` and the shell-event dispatcher path to KaRaMeL. The clean emitted C/link surface covers the protocol/EverParse parser boundary, `DNS.ShellBoundary.dispatch_authenticated_stream_data`, `DNS.ShellBoundary.process_ready_stream_for_response`, `DNS.ShellBoundary.process_ready_stream_for_empty_response`, `DNS.ShellBoundary.process_ready_stream_for_validated_minimal_response`, `DNS.ShellBoundary.*_via_scheduler` C-shaped scheduler helpers, and `DNS.ShellResponseBoundary` response send handoff/completion plus DoQ egress framing. The full authoritative `DNS.Worker` parser/serializer/zone path, verification-only parser tests, and the broader Phase 3/4 cache/concurrency scaffolds stay out of extraction until they are rewritten into Low* or explicitly marked as trusted/specification-only boundaries.

The C compile smoke gate syntax-checks the current KaRaMeL bundle and the generated EverParse validator/wrapper with the ordinary C compiler. It does not link a runnable shell or claim runtime integration.

The C link smoke gate links and runs a tiny harness against the current extracted protocol bundle, generated EverParse wrapper, shell ingress boundary, minimal worker FORMERR, header-only empty NOERROR, validated question-echo response boundaries, DoQ egress response framing, C-shaped scheduler helpers, response send handoff/completion boundary, stream reset/drop boundary, fixed-capacity C shell scaffold, MsQuic-shaped adapter scaffold over fake callback data for validated question-echo, invalid FORMERR, busy-send rejection, mismatched-completion rejection, reset-before-response, reset-during-send, and repeated-reset cases, the fixed-capacity C shell event queue with synchronous ready-response service for completed ingress, and the dependency-free MsQuic runtime receive-copy/send-completion/reset seam with overflow rejection. It does not link the rich `DNS.ShellScheduler.dispatch_shell_event` union or a real MsQuic event-loop path yet; `make msquic-runtime-compile-smoke` syntax-checks the `QUIC_STREAM_EVENT`, `QUIC_CONNECTION_EVENT`, and `QUIC_LISTENER_EVENT` wrappers against the pinned upstream `msquic.h` header installed in the stable container, `make msquic-runtime-connection-smoke` links/runs a fake-API behavior check for the listener/connection/peer-stream callback seam, `make msquic-runtime-link-smoke` links/runs a no-network MsQuic API-table open/close smoke against the pinned shared library, `make msquic-runtime-lifecycle-smoke` opens/closes no-network registration, configuration, and listener handles, and `make msquic-runtime-listener-smoke` starts/stops a loopback listener on an ephemeral local port.

The remaining warning-15 debt is concentrated in the protocol model:
- DoQ stream accumulation, including the two-octet length-prefix byte widening,
  state transitions, body-length accounting, bounded copy lengths,
  stored-prefix state, and worker processing-length handoff, no longer appears
  as separate warning-15 entries;
- GC-backed list representations in `DNS.Name` and `DNS.Protocol`;
- `dns_packet`, `question`, and `resource_record` records that still carry list-backed fields;
- trusted-adapter boundaries that should stay visible until the generated EverParse or Low* replacement exists.

Response-handoff, scheduler send-completion, minimal worker error-response
construction, shell/scheduler minimal-worker dispatch, stream lookup/close,
stream accumulation state/copy helpers, and DoQ length-prefix byte widening now
use machine-integer-friendly code and no longer appear as separate warning-15
entries.

### F* Release Policy

The stable lane remains pinned to F* `v2026.03.24` until the Pulse-to-C
migration milestones above pass. DR-0017 accepts incremental migration and a
subsequent toolchain update; it does not change the current pin. The candidate
lane must use an explicit compatible F*/KaRaMeL/solver set and required checks
for its migrated scope. Keep the scheduled latest-F* exploration non-blocking
and separate from candidate promotion. EverParse-generated C and the C/MsQuic
shell remain the integration path; EverParse may retain a separately pinned
generator toolchain while its emitted C is checked with the candidate bundle.
Rust experiments neither block nor establish Pulse/C readiness. Update build
configuration and documentation together only after M5, preserving a reproducible
baseline rollback. See [DECISIONS.md](DECISIONS.md#dr-0017-migrate-to-pulse-with-c-extraction-before-updating-the-stable-toolchain).

## 6. Parser and Protocol Test Plan

Parser-test policy is recorded in [DECISIONS.md](DECISIONS.md). Initial tests should cover:
- valid single-question DNS query;
- valid single-label DNS query;
- valid two-label DNS query;
- valid three-label DNS query;
- truncated header;
- truncated QNAME;
- invalid label length;
- trailing bytes rejected;
- valid single-answer RR with bounded RDATA preservation;
- truncated RR header and RDATA rejected;
- invalid A/AAAA RDATA lengths rejected;
- valid CNAME RDATA accepted as one fully-consumed uncompressed name;
- truncated, trailing, or compressed name-bearing RDATA rejected;
- valid MX RDATA accepted as preference plus one fully-consumed uncompressed exchange name;
- malformed MX preference or exchange name rejected;
- valid SOA RDATA accepted as two fully-consumed names plus five 32-bit timer fields;
- malformed SOA names, timer tails, or compression pointers rejected;
- valid TXT RDATA accepted as one or more fully-consumed character strings;
- malformed TXT string lengths rejected;
- valid SRV RDATA accepted as priority, weight, port, and one fully-consumed uncompressed target name;
- malformed SRV fixed fields, target names, or compression pointers rejected;
- unknown QTYPE accepted as `UNKNOWN`;
- unknown RR TYPE accepted as `UNKNOWN`;
- valid EDNS0 OPT pseudo-RR accepted in the additional section;
- non-root OPT owner and unsupported EDNS version rejected;
- valid EDNS0 padding option accepted structurally;
- truncated EDNS0 option header and option data rejected;
- unknown EDNS0 option code accepted structurally;
- EDNS0 OPT option and padding bytes serialized and parsed back through the parser;
- DNS header, root question, RR field, and OPT/Padding response bytes serialized and parsed back through the parser;
- full DNS packet serialization rejects section-count mismatches, round-trips question-only packets, and constructs record-bearing packets;
- malformed compression pointers rejected, with RR owner-name pointers to prior names accepted.

These tests should eventually run against both the pure parser and the Low* buffer boundary.

### Future Specification-Validation Evaluation

Evaluate property-based specification validation as a complement to proofs and
parser fixtures before declaring Phase 1 production-ready. The candidate method
is to generate concrete input/output witnesses for pure specifications and test:

- **Admissibility:** the precondition accepts the intended input.
- **Soundness:** the postcondition accepts the intended output.
- **Uniqueness or equivalence:** the postcondition rejects mutated alternative
  outputs, or accepts only outputs related by an explicitly chosen equivalence.

This is intended to detect underspecified contracts, not to replace proofs. The
first evaluation targets should be deterministic, bounded relations where the
specification can be evaluated as a concrete Boolean:

- parser/reference-boundary equivalence for generated EverParse subsets;
- parser and serializer round-trip contracts with mutated parsed records or
  mutated wire bytes;
- zone lookup, wildcard, and CNAME result contracts;
- cache-entry validity for owner, class, TTL, and freshness constraints.

Use mutation-based output generation for likely near-miss witnesses, such as
wrong `rdlen`, wrong RR type, altered compressed pointer targets, extra records,
stale cache entries, or incorrect CNAME chains. Keep any adopted harness
bounded and reproducible so counterexamples can be promoted into ordinary parser
or logic fixtures.

## 7. RFC Compliance Matrix

Maintain a compliance matrix for each protocol area. See [DECISIONS.md](DECISIONS.md).

| RFC | Section | Requirement | Status | Proof/Test Coverage | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| [RFC 1034](https://datatracker.ietf.org/doc/html/rfc1034) | DNS concepts | Authoritative data, recursion, CNAME, and wildcard model | Partial | Exact radix lookup, literal `*` wildcard fallback, CNAME target chasing with hop exhaustion, a pure authoritative request-to-`dns_result` adapter, and pure request-to-response packet construction are implemented; CNAME target decoding accepts one fully-consumed uncompressed target name and rejects malformed target RDATA; request adapter tests cover exact answer, wildcard answer, NXDOMAIN, NODATA-style empty success, QCLASS mismatch, empty-question FormErr, first-question handling, and response-packet construction for exact/NODATA/NXDOMAIN/FormErr cases; the zone parser accepts one bootstrap binary zone-entry shape and rejects truncated, trailing, and invalid A/AAAA RDATA-length entries. | Full master-file text parsing, multi-entry zone loading, full RFC 4592 wildcard semantics, complete CNAME/RRset semantics, recursive behavior, and worker response byte dispatch are incomplete. |
| [RFC 1035](https://datatracker.ietf.org/doc/html/rfc1035) | Header format | 12-byte DNS header | Partial | Pure parser tests cover valid and truncated headers; serializer tests cover response header bytes, minimal empty-answer response packet construction, result-to-response packet construction for success/error results, question-only, single-label, two-label, and three-label packet parsing, question-only packet round-trips, and full-packet section-count checks; Low* buffer boundary reads the checked length; shared fixtures now exercise the EverParse production-target subset boundary; a checked-in 3D grammar seed, `make everparse-generate`/`make everparse-verify` targets, containerized EverParse/3D tooling, CI generation of the bounded uncompressed-QNAME question, single-answer RR packet, two-A-answer packet, compressed RR owner-name packets pointing to prior valid message-name offsets, A/AAAA fixed-RDLENGTH answer, NS/CNAME/PTR name-RDATA answer, compressed NS/CNAME/PTR name-RDATA answer pointers resolving to prior valid message-name offsets, MX preference/exchange-name answer, compressed MX exchange-name answer pointers resolving to prior valid message-name offsets, SOA two-name/timer answer, compressed SOA mname/rname answer pointers resolving to prior valid message-name offsets including both-compressed names, SRV priority/weight/port/target-name answer, compressed SRV target-name answer pointers resolving to prior valid message-name offsets, TXT character-string answer, and EDNS0 OPT additional-RR subsets, adapter verification of generated validator symbols, and an active Low* buffer gate through the generated C wrapper for question-only packets with bounded uncompressed QNAMEs plus one-question/one-answer packets with bounded uncompressed names or compressed owner names pointing to prior valid message-name offsets, one-question/two-A-answer packets with bounded uncompressed names, raw bounded RDATA, generated A/AAAA length checks, generated uncompressed and compressed NS/CNAME/PTR name-RDATA shape checks with compressed pointers resolving to prior valid message-name offsets, generated uncompressed and compressed MX exchange-name shape checks with compressed pointers resolving to prior valid message-name offsets, generated uncompressed and compressed SOA shape checks with compressed pointers resolving to prior valid message-name offsets, generated uncompressed and compressed SRV target-name shape checks with compressed pointers resolving to prior valid message-name offsets, generated TXT shape checks, and generated EDNS0 OPT shape checks define the first external-generation entry point. | External generated validators gate the covered question, single-answer RR, two-A-answer, compressed-owner, compressed name-RDATA, compressed MX exchange, compressed SOA name, compressed SRV target, and EDNS0 OPT subsets; packets outside the generated subset are rejected at the production boundary, and full packet construction for accepted packets still uses the handwritten reference parser. |
| [RFC 1035](https://datatracker.ietf.org/doc/html/rfc1035) | QNAME labels | Labels are length-prefixed | Partial | Tests cover valid root QNAMEs, truncated QNAMEs, invalid label length, trailing bytes, accepted compressed RR owner names, CNAME RDATA names, MX exchange names, SOA mname/rname names, and SRV target names pointing to prior question names, and rejected self-loop, forward, out-of-range, and question-name compression pointers. | Compression is accepted for RR owner names, NS/CNAME/PTR RDATA names, MX exchange names, SOA mname/rname names, and SRV target names; question names remain uncompressed for now. |
| [RFC 1035](https://datatracker.ietf.org/doc/html/rfc1035) | Resource records | RR NAME, TYPE, CLASS, TTL, RDLENGTH, and RDATA fields | Partial | Tests cover one answer RR, two A answers, compressed RR owner-name acceptance, compressed CNAME RDATA-name acceptance, compressed MX exchange-name acceptance, compressed SOA mname/rname acceptance, compressed SRV target-name acceptance, generated-boundary acceptance of the single-answer RR subset and two-A-answer subset, compressed-owner coverage for prior valid message-name offsets, compressed NS/CNAME/PTR RDATA coverage for prior valid message-name offsets, compressed MX exchange-name coverage for prior valid message-name offsets, compressed SOA mname/rname coverage for prior valid message-name offsets including both-compressed names, and compressed SRV target-name coverage for prior valid message-name offsets, generated A/AAAA fixed-RDLENGTH coverage for valid and invalid answer lengths, generated NS/CNAME/PTR uncompressed name-RDATA coverage for valid CNAME and malformed trailing name RDATA, generated MX uncompressed preference/exchange-name coverage for valid and malformed MX RDATA, generated SOA two-name/timer coverage for valid and malformed SOA RDATA, generated SRV uncompressed and compressed priority/weight/port/target-name coverage for valid and malformed SRV RDATA, generated TXT character-string coverage for valid and malformed TXT RDATA, truncated RR headers, truncated RDATA, invalid A/AAAA RDATA lengths, name-bearing CNAME RDATA shape, MX preference/exchange shape, SOA name/timer shape, TXT character-string shape, SRV target shape, minimal RR field serialization, and packet-level construction of record-bearing packets. | RDATA is preserved by RDLENGTH; A/AAAA length validation plus NS/CNAME/PTR/MX/SOA/TXT/SRV shape validation exist, while broader type-specific RDATA validation and generated serializer integration are incomplete. |
| [RFC 2181](https://datatracker.ietf.org/doc/html/rfc2181) | DNS clarifications | RRset, TTL, CNAME, and ranking clarifications | Partial | TTL validity, saturated expiry calculations, and hop-bounded CNAME target following exist. | RRset semantics, trust ranking, and full CNAME rules are incomplete. |
| [RFC 2308](https://datatracker.ietf.org/doc/html/rfc2308) | Negative caching | Cache NXDOMAIN/NODATA and TTL behavior correctly | Partial | Recursive cache lookup checks a conservative first slot for matching owner name and expiry, and insertion writes a saturated-expiry entry to the first slot when capacity is nonzero. | Full cache scanning, replacement/eviction, negative-entry modeling, and sharded concurrency integration are incomplete. |
| [RFC 3597](https://datatracker.ietf.org/doc/html/rfc3597) | Unknown RR types | Preserve unknown types | Partial | Executable parser tests map unknown QTYPE and RR TYPE values to `UNKNOWN`, and RR RDATA is preserved by RDLENGTH. | Presentation-format handling and full unknown-RR serialization are not implemented. |
| [RFC 4592](https://datatracker.ietf.org/doc/html/rfc4592) | Wildcards | Match wildcard records correctly | Partial | In-memory lookup tests cover exact-match precedence, literal `*` fallback, missing-wildcard rejection, no multi-level skipping, root-query behavior, and authoritative request resolution through wildcard answers. | Full closest-encloser semantics, wildcard synthesis rules, and integration with zone loading/worker response generation are incomplete. |
| [RFC 5452](https://datatracker.ietf.org/doc/html/rfc5452) | Forged-answer resilience | Harden recursive answers against poisoning | Partial | Bailiwick validation rejects answer owner names outside the authority-zone suffix, with exact-zone, child-zone, root-zone, sibling-zone, shorter-child, and different-TLD coverage. | Broader recursive resolver validation remains incomplete; source-port/ID entropy belongs to the unverified shell or QUIC stack. |
| [RFC 6891](https://datatracker.ietf.org/doc/html/rfc6891) | EDNS0 OPT | OPT pseudo-RR | Partial | Parser tests cover valid additional-section OPT, non-root OPT owner rejection, unsupported EDNS version rejection, truncated option rejection, unknown option acceptance, basic OPT option serialization round-trips, minimal OPT response serialization, and packet-level OPT construction; generated-boundary tests cover valid OPT, non-root owner rejection, unsupported version rejection, Padding option payloads, unknown option payloads, and truncated option header/data rejection. | Full DNS response generation integration is incomplete. |
| [RFC 6895](https://datatracker.ietf.org/doc/html/rfc6895) | DNS IANA considerations | RR TYPE, CLASS, OpCode, RCODE, and header-bit registry policy | Reference | `qtype` mappings cover assigned RR TYPE constants; `rcode` models assigned response codes; tests preserve unknown QTYPE/RR TYPE values. | BCP 42 registry policy, included to govern numeric constants and allocation ranges rather than runtime packet behavior. Track the 6895bis draft only if it becomes an RFC. |
| [RFC 7830](https://datatracker.ietf.org/doc/html/rfc7830) | EDNS0 Padding | Padding option for encrypted DNS traffic | Partial | Parser tests cover structurally valid Padding option data and truncation rejection; generated-boundary tests cover Padding option payload shape; padding length helper verifies; padding option serialization accounts for the option header and round-trips through the parser. | Response construction does not yet apply padding policy automatically. |
| [RFC 8310](https://datatracker.ietf.org/doc/html/rfc8310) | Authentication profiles | Strict/opportunistic authentication profile considerations | Trusted | ClientHello validation now branches on a trusted TLS adapter result instead of unconditional success. | DoQ uses QUIC/TLS, but identity validation and authentication profile policy are delegated to the MsQuic shell stack. |
| [RFC 8446](https://datatracker.ietf.org/doc/html/rfc8446) | TLS 1.3 | Authenticated transport | Trusted | AEAD decrypt and ClientHello validation now branch on trusted adapter results instead of unconditional success. | TLS handshake, key schedule, certificate policy, and AEAD authenticity are delegated to the MsQuic shell stack. |
| [RFC 8467](https://datatracker.ietf.org/doc/html/rfc8467) | EDNS0 padding policy | Block-length padding guidance | Partial | Block padding helper verifies zero block size and remainder behavior, and padding option serialization handles zero block size. | Policy selection and full response-side integration are incomplete. |
| [RFC 8914](https://datatracker.ietf.org/doc/html/rfc8914) | Extended DNS Errors | EDE responses such as Too Early for 0-RTT handling | Not implemented | None | No 0-RTT or EDE response handling exists yet. |
| [RFC 9000](https://datatracker.ietf.org/doc/html/rfc9000) | QUIC transport | Streams, connection lifecycle, and flow-control model | Trusted | None | Transport is delegated to the MsQuic shell stack. |
| [RFC 9001](https://datatracker.ietf.org/doc/html/rfc9001) | TLS for QUIC | QUIC handshake protection and key schedule | Trusted | None | TLS for QUIC is delegated to the MsQuic shell stack. |
| [RFC 9002](https://datatracker.ietf.org/doc/html/rfc9002) | QUIC recovery | Loss detection and congestion control | Trusted | None | Recovery behavior is delegated to the MsQuic shell stack. |
| [RFC 9250](https://datatracker.ietf.org/doc/html/rfc9250) | DoQ framing | Two-octet length prefix | Partial | Low* stream state verifies complete and split length-prefix parsing, bounded body copying, `ReadingMessage` progress to `Processing` with the completed DNS message length, conservative overlong-fragment rejection, bounded active stream lookup, capacity-bounded stream allocation, compacting active-stream close, worker dispatch through verified stream lookup, worker-side completed-buffer parsing into response bytes, capacity-checked response copy into a caller-provided Low* buffer, verified DoQ egress framing that writes the two-octet response length prefix into a caller-owned stream buffer, worker preparation of a MsQuic send descriptor for that buffer, send-completion/drop cleanup that closes the stream, a verified shell-event dispatcher over authenticated ingress, processing-ready, and send-completion/drop events, emitted `DNS.ShellBoundary.dispatch_authenticated_stream_data`, `DNS.ShellBoundary.process_ready_stream_for_response`, `DNS.ShellBoundary.process_ready_stream_for_empty_response`, `DNS.ShellBoundary.process_ready_stream_for_validated_minimal_response`, `DNS.ShellBoundary.dispatch_stream_reset_via_scheduler`, and `DNS.ShellBoundary.*_via_scheduler` C ABIs for authenticated ingress, minimal 12-byte FORMERR worker error-response, header-only empty NOERROR response construction, generated-validator-backed question-echo response selection, stream reset/drop cleanup, and scheduler-helper coverage, emitted `DNS.ShellResponseBoundary` C ABIs for response send handoff/completion and DoQ egress framing, a fixed-capacity C shell scaffold over those generated ABIs, a MsQuic-shaped adapter scaffold with fake callback smoke coverage for validated question-echo, invalid FORMERR, busy-send rejection, mismatched-completion rejection, reset-before-response, reset-during-send, and repeated-reset cases, a fixed-capacity C shell event queue with FIFO/overflow and synchronous ready-response/reset smoke coverage, a CI syntax gate that checks the real `QUIC_STREAM_EVENT`, `QUIC_CONNECTION_EVENT`, and `QUIC_LISTENER_EVENT` callback seams against pinned upstream `msquic.h`, a connection callback seam that attaches accepted connections and peer-started streams to fixed shell-owned slots, a fake-API behavior gate for listener new-connection handling, peer-started stream mapping, callback installation, shutdown cleanup, and rejected-stream closure, a CI link/load gate that opens and closes the pinned MsQuic shared library API table, a no-network lifecycle gate that opens/closes MsQuic registration, configuration, and listener handles, a listener-start gate that binds a loopback ephemeral UDP listener, and a live loopback stream gate that uses test-only credentials, permits one incoming bidirectional stream, sends a valid DoQ query, and asserts that the server callback boundary copies real MsQuic receive bytes into shell-owned storage before submitting the expected DoQ response through real `StreamSend`, validating the exact bytes received by the client, and observing send completion. | Rich-dispatcher C symbols, response-buffer lifetime/aliasing proofs beyond the single tracked shell send slot, real polling, C scheduler integration, production event-loop integration, timer handling, and resource-bound proofs remain incomplete. |
| [RFC 9267](https://datatracker.ietf.org/doc/html/rfc9267) | DNS RR processing anti-patterns | Parser hardening guidance for compression pointers, label/name lengths, RDLENGTH, and record counts | Reference | Parser and generated-boundary tests cover pointer loops, out-of-range pointers, label/name bounds, truncated RDATA, and section-count validation. | Informational Independent Submission; use as security review guidance rather than normative protocol behavior. |
| [RFC 9499](https://datatracker.ietf.org/doc/html/rfc9499) | DNS terminology | Current DNS terms for global DNS, QNAME, bailiwick, and roles | Reference | Documentation alignment only | Use for terminology; no executable behavior is directly required. |

Non-RFC standards dependencies to track separately:
- [draft-ietf-tls-ecdhe-mlkem](https://datatracker.ietf.org/doc/draft-ietf-tls-ecdhe-mlkem/) for hybrid ML-KEM + X25519 TLS 1.3 key agreement until an RFC is published.
- [draft-ietf-tls-mldsa](https://datatracker.ietf.org/doc/draft-ietf-tls-mldsa/) for ML-DSA in TLS 1.3 until an RFC is published.

Extraction status: containerized `make extract` is now a CI smoke gate. It verifies all F*/spec modules first, then sends the current protocol/security/transport boundary plus `DNS.Worker.Minimal`, `DNS.ShellScheduler`, `DNS.ShellBoundary`, and `DNS.ShellResponseBoundary` to KaRaMeL; the full `DNS.Worker`/`DNS.Zone.RadixTree` response path and broader Phase 3/4 cache/concurrency scaffolds remain verification-only. `make c-compile-smoke` syntax-checks the extracted C bundle and EverParse wrapper, `make c-link-smoke` links and runs the current emitted protocol/EverParse, shell-ingress, minimal 12-byte FORMERR worker error-response, header-only empty NOERROR response, generated-validator-backed question-echo response selector, DoQ egress response framing, scheduler-helper, response handoff/completion, fixed-capacity C shell scaffold, MsQuic-shaped adapter smoke path for validated question-echo and invalid FORMERR responses, and fixed-capacity C shell event queue without linking a final shell binary, `make msquic-runtime-compile-smoke` syntax-checks real MsQuic stream, connection, and listener callback wrappers, `make msquic-runtime-connection-smoke` links and runs the fake-API connection and `StreamSend` callback behavior harness, `make msquic-runtime-link-smoke` links and runs a no-network MsQuic API-table open/close check against the pinned shared library, `make msquic-runtime-lifecycle-smoke` opens/closes no-network registration, configuration, and listener handles, `make msquic-runtime-listener-smoke` starts/stops a loopback listener on an ephemeral local port, and `make msquic-runtime-stream-smoke` runs a live loopback client/server stream exchange through the real receive/send callback boundary using test-only credentials.

## 8. Threat Model Summary

TLS/QUIC security depends on MsQuic and configuration. Local parsing and buffer
contracts provide conditional component guarantees; bailiwick is only one part
of recursive validation. Fuel and fixed capacities do not prove global resource
bounds. Constant-time cache behavior, jitter, verified logging, automatic
padding policy, hybrid PQC, and Steel race-freedom/resource invariants are not
implemented mitigations. See the complete [trusted inventory](THREAT_MODEL.md).

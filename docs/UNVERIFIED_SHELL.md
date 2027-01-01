# Unverified Shell Boundary

## Pulse C integration

The default build uses [guarded ingress](PULSE_GUARDED_INGRESS_INTEGRATION.md) and [the minimal worker](PULSE_WORKER_INTEGRATION.md).
The C shell selects the adapter for each operation and owns the callback records.
The sender retains the original receipt until completion or drop. See the [send requirements](PULSE_SEND_INTEGRATION.md).
The Low* image retains the earlier generated shell types for comparison. Rebuild all shell objects when you switch toolchains.

Pulse input is fully owned, separate from message/context storage, and returned
unchanged; a read-only shared borrow is not sufficient. The runtime copies
receive bytes into its owned ingress buffer and dispatches synchronously, under
the same exclusive/serialized-callback assumption below. The C adapters cannot
prove truthful capacities, allocation liveness or race freedom. Their tests
supplement the conditional Pulse proofs; they do not verify the shell itself.

## Proof-audit contract update (2026-09-12)

This section supersedes older bootstrap descriptions below where they differ.
All calls touching a connection, stream table, cache shard, event queue, or
shared send buffer must be exclusive and serialized, including callbacks for
different streams. Unit-valued authentication/borrow/Steel tokens enforce no
concurrency ownership. Production synchronization remains a separate gate.

Ingress ABI phase codes are `0` reading prefix, `1` reading body, `4` complete
body awaiting FIN, `2` ready after FIN, and `3` terminal/rejected. Deliver bytes
in order through the data boundary, then deliver FIN explicitly through
`dispatch_authenticated_stream_fin`. Do not treat phase `4` as ready. The
MsQuic runtime propagates RECEIVE/FIN and PEER_SEND_SHUTDOWN, deduplicates the
same FIN notification, and reports fatal framing/ID errors to the owning
connection using DOQ_PROTOCOL_ERROR. The dependency-free API exposes
`ism_msquic_runtime_on_fin` separately from `on_receive`.

Message length must cover a DNS header, the payload must exactly match the
prefix, and DNS ID must be zero. Nonempty input after completion is rejected.
The runtime's connection handle must be set by its owning connection callback;
a standalone stream seam can report failure but cannot close an unknown owner.
These rules follow [RFC 9250 sections 4.2.1 and 4.3.3](https://www.rfc-editor.org/rfc/rfc9250.html#section-4.3.3).

The stream pointer table contains a distinct active prefix and available suffix.
Close swaps the removed pointer with the last active pointer; allocation takes
the first available pointer. Contexts, message buffers, connection storage, and
table storage must not alias improperly. C initialization establishes these
preconditions operationally, not with a verified C ownership proof.

The linked responder handles uncompressed questions with a zero DNS ID.
It returns a NOERROR response with the question or a FORMERR response.
DR-0058 verifies a separate full worker with the zone model. The runtime keeps the minimal worker.
A zero response length means no response. Do not send an empty two-byte DoQ frame.
The adapter tracks one send buffer in flight.
The shell must schedule a second ready stream after that slot becomes available.
The proofs exclude fairness, production polling, multiple sends, timers, global resource budgets, and concurrent scheduling.

This document defines the contract for the C shell that surrounds the verified
DNS-over-QUIC core. The shell is trusted code: it is allowed to perform OS,
QUIC, TLS, allocation, and scheduling work that is not yet verified, but it must
cross into the F*/Low* or selected Pulse core only through narrow, documented
entry points.

## Scope

The shell owns:

- POSIX socket setup, polling, reads, writes, and shutdown.
- QUIC/TLS stack integration, packet I/O, connection dispatch, stream event
  delivery, recovery, congestion control, and flow-control behavior.
- Thread creation, worker scheduling, timers, signal handling, and process
  lifecycle.
- Allocation and release of host buffers for calls to the verified core.
- FFI glue between generated C, MsQuic as the preferred maintained QUIC/TLS
  stack, and the OS.

The shell must not implement DNS parsing, cache policy, bailiwick validation,
zone lookup semantics, CNAME chasing, or response-policy decisions. Those
belong in verified modules or explicitly documented trusted adapters.

## Ingress Contract

For every received QUIC stream fragment, the shell must provide a live
`LowStar.Buffer.buffer FStar.UInt8.t` and a length satisfying the verified
callee precondition:

- `live h0 buffer`
- `FStar.UInt32.v len <= LowStar.Buffer.length buffer`
- any callee-specific disjointness and capacity requirements

The preferred C-facing MsQuic ingress call is:

- `DNS.ShellBoundary.dispatch_authenticated_stream_data`

The current C shell scaffold and MsQuic-shaped adapter are:

- `shell/ism_shell.c`
- `shell/msquic_adapter.c`
- `shell/ism_event_queue.c`

The preferred verified model-level dispatcher remains:

- `DNS.ShellScheduler.dispatch_shell_event`

The shell may call verified boundary functions only when their preconditions are
established by construction or checked before the call:

- `DNS.ShellScheduler.dispatch_shell_event`
- `DNS.ShellBoundary.dispatch_authenticated_stream_data`
- `DNS.ShellResponseBoundary.prepare_response_send_for_stream`
- `DNS.ShellResponseBoundary.prepare_doq_response_send_for_stream`
- `DNS.ShellResponseBoundary.complete_response_send_for_stream`
- `DNS.Worker.Minimal.prepare_worker_minimal_error_response_send`
- `DNS.Worker.Minimal.prepare_worker_empty_noerror_response_send`
- `DNS.Worker.Minimal.prepare_worker_validated_minimal_response_send`
- `DNS.QUIC.StreamMapping.handle_stream_data`
- `DNS.QUIC.Multiplexer.find_stream`
- `DNS.Worker.worker_loop`

`DNS.ShellBoundary.dispatch_authenticated_stream_data` is included in the
`make c-link-smoke` generated C boundary harness, and
`DNS.ShellBoundary.process_ready_stream_for_response` covers minimal worker
error-response construction for an already-processing stream through
`DNS.Worker.Minimal`. `DNS.ShellBoundary.process_ready_stream_for_empty_response`
covers the same already-processing stream shape for a header-only empty NOERROR
response that preserves the request ID and selected request flags. Both helpers
keep the linked shell ABI away from the full list-backed worker/parser/zone
path.
`DNS.ShellBoundary.process_ready_stream_for_validated_minimal_response` is the
preferred narrow production-facing helper: it validates an uncompressed
question-only request through the generated EverParse runtime boundary, returns
a zero-answer NOERROR response that echoes the validated question when
accepted, and returns the minimal FORMERR response when rejected.
`DNS.ShellBoundary` also exposes C-shaped scheduler helper wrappers for
authenticated ingress, minimal worker response construction, and
send-completion/drop cleanup without exposing the rich F* `shell_event` union.
It also exposes a narrow stream-reset wrapper for shell-observed resets when no
response buffer handoff is active.
`DNS.ShellResponseBoundary` covers generated C response send
handoff/completion, including a DoQ egress helper that writes the two-octet DNS
message length prefix into a caller-owned stream buffer before the shell sends
bytes through MsQuic. `shell/ism_shell.c` owns a fixed-capacity
connection/stream table over those generated ABIs for local scaffold testing.
`shell/msquic_adapter.c` is a MsQuic-shaped callback adapter over that scaffold:
it bridges fake callback-shaped authenticated stream bytes through the
scheduler helper wrappers, prepares generated-validator-backed ready responses
into a caller-owned buffer, wraps those DNS response bytes in a caller-owned DoQ
stream buffer, sends the framed bytes, tracks one in-flight send descriptor for
that buffer, and only clears the stream after a matching send-completion
callback. Stream reset/drop handling reuses that matching completion path when
a send is in flight and otherwise closes the stream through the reset wrapper.
It does not include MsQuic headers or own sockets, real
MsQuic callbacks, polling, timers, dynamic allocation, or production event-loop
integration. The separate `make msquic-runtime-stream-smoke` gate starts a live
loopback MsQuic client/server exchange with test-only credentials and asserts
that a valid DoQ query reaches the receive callback.
The test compares the bytes that the client receives after a real `StreamSend`.
The loopback test bypasses certificate validation and production polling.
`shell/ism_event_queue.c` adds a fixed-capacity ring for
shell-selected authenticated-ingress, ready-response, send-completion, and reset
events; when authenticated ingress reaches `Processing`, the queue dispatcher
services the ready response immediately instead of enqueueing a derived
ready-response event that could be lost on overflow. It is still unverified
shell code and currently dispatches to the scaffold/adapter entry points under
smoke coverage.

The stable extraction gate includes `DNS.ShellScheduler.dispatch_shell_event`.
The linked shell ABI uses separate `DNS.ShellBoundary` helpers.
DR-0057 adds a standalone Pulse version of the three-event dispatcher.
Its ready branch builds a minimal FORMERR response when the first matching stream and the output capacity permit it.
The C queue retains its existing routing and send reservations.

The shell must deliver authenticated stream bytes to the stable or Pulse ingress functions.
The stable tokens `msquic_authenticated` and `msquic_stream_borrow` have type `unit`.
They carry no evidence of authentication or ownership.
DR-0062 retired the unused [gateway and handshake models](PULSE_MIGRATION_INVENTORY.md#retired-security-models).

The shell relies on MsQuic and its TLS provider for handshake acceptance, certificate policy, packet protection, and key updates.
MsQuic also handles flow control, recovery, and the connection lifecycle.
See the [trusted boundaries](THREAT_MODEL.md).

## Pulse/Rust Migration ABI

The optional `make pulse-rust-smoke` test extracts two 32-bit capacity counters.
It compares the generated Rust value and reference functions with an independent capacity calculation.
It also links a C caller to the unverified Rust static library.
The build compiles both tests with the modules from the current build directory.

C passes the state by value and receives a new state by value.
The C interface uses these fields.

- `uint32_t buffered`
- `uint32_t capacity`
- `uint32_t phase`
- `uint8_t accepted` (0 or 1)

The phase codes are 0 for reading, 1 for processing, and 2 for closed.
The wrapper converts any other input code to closed. C never uses the Rust enum layout.

The generated reference function reads and writes `state[0]`. An empty slice would cause a panic.
The wrapper uses `std::slice::from_mut` to borrow one local record exclusively during dispatch.
No pointer crosses the C boundary. The generated modules use no external crates or heap storage.
The build forbids unsafe code in these modules. The generated capacity functions retain no ghost arguments or proof calls.

The counter accepts a length up to the remaining capacity, independent of the input phase.
Available space is zero when the counter exceeds capacity.
Acceptance adds the length and selects processing. Rejection preserves the counter and selects closed.
Both results preserve capacity. A zero length always succeeds, even after closure.
The F* proof covers the arithmetic and the state change, including the limits of the generated wrapping operations.
It excludes the compiler, the wrapper, and the C ABI.
This experiment has no stream buffer, FIN handling, DNS checks, or MsQuic callbacks. See DR-0065.

### Experimental Rust stream

The [experimental Rust library](../migration/rust/pulse_stream.rs) exposes `dispatch_data` and `dispatch_fin`.
The generated module stays private. The public functions borrow the buffers only during the call.
The caller authenticates the data and selects the matching stream. The library preserves the supplied stream ID.

Both functions return `Result<Dispatch, DispatchError>`. The library checks the arguments before calling the generated code.

| Condition | Error |
| --- | --- |
| The expected length in `ReadingMessage`, `AwaitingFin`, or `Processing` exceeds 65,535. | `ExpectedTooLarge` |
| The message has fewer than 65,535 bytes for data or fewer than two for FIN. | `MessageTooShort` |
| The declared length exceeds the input slice length. | `InputTooShort` |

An error leaves the message intact. Data calls use only the declared prefix of the input.
Rust enforces exclusive access to the message during a data call. FIN borrows the message for reading.
The current count can have any 32-bit value. The model handles counts at or above the expected length.
A protocol rejection returns `Ok` with phase `Done` and code 3. It can leave a bounded copy in the message.

F* proves the copy range, preservation of the input and untouched message bytes, phase transition, and shell code.
FIN leaves the message intact.
FIN checks both DNS ID bytes for zero before the stream can enter or remain in processing.
A separate FIN can differ from an empty fragment followed by FIN for an invalid initial phase.

The generated functions use slice indexing and wrapping integer operations.
The source proof establishes the bounds under the stated conditions.
The library forbids unsafe code and uses no heap storage or external crates.
The compiler, the handwritten Rust interface, and the test drivers remain outside the proof.

`make pulse-rust-stream-smoke` tests the public interface and its examples.
The compiler rejects direct access to the private module and overlapping borrows of the same buffer.
The tests also check that invalid arguments leave the message intact.

`make pulse-rust-stream-compare` runs the Rust tests and builds the pinned C stream implementation.
A separate process sends the C results through a pipe. The test compares phase fields, shell code, and all 65,535 message bytes.
The cases cover 17 initial states, five prefixes, 12 fragment lengths, and three DNS IDs for FIN.
The Rust tests also try every 16-bit DNS ID in the waiting and processing phases.
The two implementations share the framing model. Agreement cannot detect every error in that model.

### Rust stream calls from C

The [experimental adapter](../migration/rust/pulse_stream_ffi.rs) implements version 1 of [the stream ABI](../migration/c/ism_pulse_stream.h) on x86-64 Linux.
Only the test binaries link it. Each binary links one provider of the three symbols.

| Symbol | Contract |
| --- | --- |
| `ism_pulse_stream_abi_version` | Returns 1. |
| `ism_pulse_stream_data` | Takes the phase and stream ID by value. Borrows 65,535 writable message bytes and reads the declared input prefix. |
| `ism_pulse_stream_fin` | Takes the phase and stream ID by value. Reads two message bytes and leaves them intact. |

Use the [version 1 tags and fields](PULSE_C_ABI.md#abi-version-1). Set unused fields to zero.
The phase occupies 12 bytes. The result occupies 16 bytes, with the shell code at offset 12.
Both records require four-byte alignment. The ABI uses a 64-bit stream ID and 64-bit capacities.
The result omits the stream ID. The shell selects the context and checks the ID on data calls.

The C caller must meet these conditions.

- Authenticate the data and FIN. Serialize access to the connection.
- Supply live, initialized storage in one allocation per buffer. Give accurate capacities.
- Give the call exclusive access to the buffers. Keep the full input range separate from connection and send storage.
- Keep the message in its assigned slot. Keep all storage live until the call returns.
- For an empty fragment, use a zero length. The adapter ignores the input pointer and capacity in this case.

Before it constructs slices, the adapter checks the tag, expected length, null pointers, capacities, address overflow, and overlap.
It checks both full ranges for nonempty input. Adjacent ranges are valid.
Three unsafe operations convert raw pointers to slices. Numeric checks cannot prove allocation bounds, lifetime, or exclusive access.
The adapter retains no pointer and transfers no ownership.

An invalid descriptor, unknown tag, or oversized expected length returns `Done` and code 3 without a write to either buffer.
A protocol rejection can return the same result after a bounded copy.
The [shell adapter](../shell/pulse_stream_adapter.c) stores the returned phase. A data call with the wrong stream ID sets the context to `Done` before dispatch.
These checks do not roll back a slot that the shell already opened.

### Rust stream review under DR-0014

The review covers `dns/migration_pulsestreamrust_dns_migration_pulseingressrust.rs` from F* `v2026.09.13` and KaRaMeL `9abbb865` on x86-64 Linux.
DR-0069 adds combined dispatch, a reserved ID check, and functions for the shell code and empty FIN guard.
The new functions reuse the previous copy loop and FIN checks. They add no indexing, allocation, or raw pointer operations.
The shell test checks the SHA-256 digest in `PULSE_RUST_REVIEWED_SHA256` before it builds the adapter.
Review any change to the generated module before you update that digest.

| Review area | Finding |
| --- | --- |
| Ghost erasure | The output omits ghost sequences, ownership predicates, and proof calls. The copy loop uses a local one-element counter. |
| Integer operations | Two bytes form a 16-bit value. Prefix checks precede subtraction. The model adds the current and incoming counts only when their sum fits the expected length. |
| Indexing and panic | The declared input length guards the first two reads. The copy count fits both the remaining input and the available message space. Thus the wrapping index additions fit in 64 bits. FIN reads indices 0 and 1. A bounds panic would abort the process. |
| Dependencies | The generated module and safe library use no heap allocation or external crates. The adapter links the Rust standard library with `panic=abort`. The test binary also depends on the system C, math, and GCC runtime libraries. |
| Names and layout | Generated types stay private. The adapter maps named phase cases to integer tags. C and Rust check record sizes, alignments, and offsets at compile time. |
| Adapter scope | The adapter checks descriptors, converts phases, and calls the safe interface. The generated code handles framing, copying, and DNS ID checks. The C shell retains stream selection and send control. |

`make pulse-rust-stream-shell-smoke` runs the Rust tests and the pinned C comparison.
It then runs the existing C stream tests against the Rust library.
A second C caller sends the same 1,071 records through the Rust adapter.
The comparison checks all header fields and every message byte against Pulse C.

The [shell test](../migration/rust/pulse_stream_shell_smoke.c) links `ism_shell.c`, the stream, table, and send adapters, and the Pulse C table and send libraries.
It checks split frames, FIN, stream identity, reset, slot reuse, and two streams with a pending send.
The linker discards unused worker and response functions. The test uses no transport or validator.
The shell test trusts the caller to keep input separate from the pending response and other streams.
The Rust adapter sees only the target message and the input.

**Keep the experiment separate from the default runtime.**
The optional CI job includes the capacity pilot, the combined shell test, and the [live exchange](#live-msquic-callbacks-with-rust-ingress).
A failure does not block release. DR-0064 still selects guarded Pulse C for the runtime.

### Combined Rust ingress during a pending send

`make pulse-rust-ingress-shell-smoke` includes the separate stream tests.
The [Rust adapter](../migration/rust/pulse_stream_ffi.rs) implements combined dispatch under [ingress ABI version 2](PULSE_INGRESS_C_ABI.md#interface-and-representation).
The caller must meet the [buffer requirements](#rust-stream-calls-from-c) for data calls, even for empty FIN.
Supply the complete capacities, matching context and fragment IDs, and a FIN flag of 0 or 1.

- `dispatch_fragment` processes the declared prefix. If the caller sets FIN, the function then reads the DNS ID from the updated message.
- `dispatch_pending` also takes the reserved stream ID. For valid arguments, a matching ID returns `Ok(None)` and preserves the message.
- For another stream, `Ok(Some(dispatch))` includes the new phase and code. Even a protocol rejection can copy a bounded prefix.
- Invalid arguments return a library error before dispatch. The public C fragment function returns `Done` and code 3 for invalid descriptors.

The shell applies `reject_empty_fin` to an empty FIN before dispatch.
For a body with equal counters, the raw operation can enter processing. The shell returns code 3 instead.
The idle shell marks the stream as done. During a pending send, the shell preserves both phase copies on this rejection.

The [Pulse proof](../migration/DNS.Migration.PulseIngressRust.fst) uses the same `fragment_result` contract as the C extraction.
It covers message and input bytes, the supplied stream ID, the next phase, and the shell code.
The pending operation also proves rejection for the supplied reserved ID.
It takes no session pointer or response buffer. The proof does not establish that the caller supplied the real reservation.

The test builds a separate copy of `ism_pulse_send.c`. Only this copy redirects the call to `ingress_while_pending`.
The C session still checks the full input range against every message slot, the session, its control record, and the complete pending response.
It checks the output range and finds the first matching active stream.
The shell also checks connection storage and the correspondence between the session and the live table.

The [test adapter](../migration/rust/pulse_pending_adapter.c) reads the reservation through `inspect_pending`.
It passes the IDs, phase, message pointer, input prefix, and FIN to `ism_rust_pending_fragment`.
The private result contains a neutral phase and an `applied` byte at offset 12. It occupies 16 bytes.
The adapter updates the target phase only on acceptance. An undecodable accepted phase aborts the test.
C then updates the session snapshot and the live shell. These steps remain outside the combined Rust proof.

The tests compare Rust with the generated C functions for ordinary and pending calls.
The [shell test](../migration/rust/pulse_ingress_shell_smoke.c) runs with both implementations.
It checks all splits of a 14-byte frame, completion and drop, replay rejection, overlap, reset, and slot reuse.
A counter checks that accepted fragments reach the Rust adapter during a pending send.
The shell tests omit the worker, transport, validator, and concurrent callbacks.

### Live MsQuic callbacks with Rust ingress

Use `make pulse-rust-runtime-check` in the [Rust image with MsQuic](../README.md#optional-release-and-rust-experiments).
The [test build](../migration/rust_runtime.mk) uses the pinned F* bundle and the comparison rules.
It includes the capacity pilot, separate stream tests, and combined shell tests.
It checks the C manifests before it links the runtime tests.

The [loopback test](../shell/msquic_stream_smoke.c) uses test credentials and one bidirectional stream.
The server calls the same MsQuic runtime, event queue, and shell as the default build.
The test links the Rust adapter for combined ingress and the C adapter for pending sends.
Pulse C still supplies the table, send session, response framing, and minimal worker. EverParse checks the question.

A test wrapper observes ingress only during a receive or peer shutdown callback on the same thread.
It checks stream zero, the address of the shell input buffer, and each fragment against the 35-byte query.
It accepts different fragment boundaries. It requires one FIN and a transition to processing with a 33-byte message.
The client checks all 35 response bytes. The server must report send completion without cancellation.
The test also requires an empty queue and successful disposal.

The guarded runtime test simulates a second stream during a pending send.
It checks that each call through the send adapter reaches the Rust operation.
The live exchange does not test concurrent streams, callback races, or a second stream during a pending send.
The proof excludes the callbacks, the test wrapper, and the lifetime of the C buffers.

The optional CI job keeps the log, generated Rust, tool versions, C manifests, and runtime binaries for the tested commit.
Check the job steps and the log for failures. The workflow can succeed even if this job fails.
Before promotion, check the release and rollback results for the same commit against DR-0014.

### Rust promotion review

[DR-0014](DECISIONS.md#dr-0014-evaluate-recent-f-pulse-and-rust-as-the-long-term-path) and [DR-0070](DECISIONS.md#dr-0070-test-rust-ingress-with-live-msquic-callbacks) require hosted results and a review of the production boundary.
The [hosted check](../README.md#check-hosted-results-for-the-rust-experiment) covers the test results for one commit.
The default runtime still uses Pulse C.

| Criterion | Evidence and limits |
| --- | --- |
| Stable interface | [Stream ABI version 1](#rust-stream-calls-from-c) and [ingress ABI version 2](#combined-rust-ingress-during-a-pending-send) define the test interfaces on x86-64 Linux. The pending adapter uses a private interface. |
| Ownership and errors | The [caller obligations](#rust-stream-calls-from-c) and [trusted inventory](THREAT_MODEL.md#trusted-boundary-inventory) cover storage, aliasing, release, and error states. The proof excludes raw pointers and callback lifetime. |
| Hosted Rust tests | Check the capacity pilot, C caller, shell comparisons, and live callback in the pinned job. A successful workflow alone cannot establish that the optional job passed. |
| Generated Rust | The [source review](#rust-stream-review-under-dr-0014) covers the pinned stream module. The checker compares its digest with the value in the committed Makefile. Review any new output. |
| Adapter scope | The Rust adapter converts representations and checks descriptors. C retains stream selection, send state, and transport control. Review any change to these responsibilities. |
| Replacement or coexistence | [DR-0071](#rust-coexistence-and-rollback) limits coexistence to one test run with separate binaries and a clean C rebuild. Production rollout remains outside this trial. |
| Existing builds | Check the Pulse release, pinned candidate, and Low* results for the same commit. The tests include proof, extraction, C integration, and MsQuic checks. |

The checker reads the [job steps](https://docs.github.com/en/rest/actions/workflow-jobs) for the latest attempt of the selected run.
It checks the [Rust archive](https://docs.github.com/en/rest/actions/artifacts) against the digest from GitHub.
It checks the log, compiler report, toolchain identity, generated stream source, and checksums for seven runtime binaries.
It compares six C manifests with the toolchain report. The archive excludes the C libraries, so the checker cannot recalculate their digests.
It trusts GitHub, the workflow, and the build tools. It cannot prove the compiler correct or establish production readiness.

#### Hosted run on 2027-01-01

[Run 53163619316](https://github.com/dawud/ism/actions/runs/53163619316) used commit [`0e8d711`](https://github.com/dawud/ism/commit/0e8d711abaef899d7fc53a04d20a60b926a9ae47) on x86-64 Linux.
The [release and baseline job](https://github.com/dawud/ism/actions/runs/53163619316/job/164629569344) passed the Low* and Pulse builds, archive comparisons, and all seven C and MsQuic integration tests.
The [pinned candidate](https://github.com/dawud/ism/actions/runs/53163619316/job/164629569541) and [Rust callback tests](https://github.com/dawud/ism/actions/runs/53163619316/job/164629569827) passed on the first attempt.
Rust 1.100.1 compiled the generated code. The stream source matched the reviewed digest in the Makefile.
The checker matched all six C manifests to the pinned toolchain and checked all seven runtime binaries.

- Rust and Pulse C agreed on 1,020 data calls and 51 FIN calls.
- The combined ingress tests passed 6,208 cases. The pending send tests passed 1,475 checks.
- The guarded runtime passed 133 comparisons. Rust processed the live 35-byte query with one FIN.

The [Rust archive](https://github.com/dawud/ism/actions/runs/53163619316/artifacts/18412855050) matched the SHA-256 digest from GitHub, `e25ea4de7953fef61cebd507792d5232aeec42c47de09d204411f7aaf492c8d1`.
GitHub lists 2027-04-01 as the expiration date.

The [optional compatibility job](https://github.com/dawud/ism/actions/runs/53163619316/job/164629569700) tested F* `v2026.12.20` on the same commit.
The Pulse pilots passed. GitHub reported success because the workflow permits failures in the following three steps.

- Legacy verification could not find `FStar.HyperStack.ST` in `DNS.Protocol.Parser.fst`.
- Rust pilot extraction rejected `--codegen krml`.
- Stream verification could not resolve `stream_id` at line 45 of `DNS.Migration.PulseStreamRust.fst`.

These results apply to the optional release probe. The pinned Rust and Pulse jobs use F* `v2026.09.13`.

**Review outcome.** Keep Rust experimental under DR-0014. The tests cover the pinned build and the documented interfaces.
They do not establish that Rust can replace guarded Pulse C in production.
The live test covers one stream. The pending send test simulates the second stream.
The shell still controls buffer lifetime and callback order. The proof assumes that the shell supplies the correct reservation.
The [rollback procedure](#rust-coexistence-and-rollback) addresses temporary coexistence for testing only.

### Rust coexistence and rollback

[DR-0071](DECISIONS.md#dr-0071-limit-rust-coexistence-to-one-test-run) limits each local comparison to one Rust test run for one commit.
Use Rust only in test binaries. Limit live traffic to loopback. Keep guarded Pulse C as the release build.
Use the [rollback check](../README.md#rehearse-a-rollback-from-rust-to-guarded-pulse-c) on a trusted commit with the pinned tools.

| Boundary | Rust test | Default build after rollback |
| --- | --- | --- |
| Idle stream | The [shell adapter](../shell/pulse_stream_adapter.c) calls [Rust](../migration/rust/pulse_stream_ffi.rs) through ingress ABI version 2. | The same adapter calls [Pulse C](../migration/c/ism_pulse_ingress.c). |
| Pending send | The C session checks the target and storage. The [pending adapter](../migration/rust/pulse_pending_adapter.c) passes the reserved ID to Rust. | The C session calls `DNS_Migration_PulseSend_ingress_while_pending`. |
| Other operations | C controls the queue, table, send session, worker, validator, and MsQuic callbacks. | The same components use fresh connection state. |

The linker selects one ingress implementation for each binary. Never switch providers during a connection or reuse a send receipt across processes.
The live test uses test credentials. It must finish the exchange and release its resources before it can report success.
If the test fails or times out, discard the entire test process and its state.
Do not retry a fragment through the other provider.

1. Record the commit and the test log. Stop the experiment on any failure, including a provider mismatch.
2. Rebuild the default image's test targets from the same commit in a separate directory.
3. Require the default proofs, extraction, C tests, and MsQuic checks to pass.
4. Check for guarded Pulse C in each runtime binary. Reject Rust ingress symbols and separate data or FIN implementations.
5. If the rebuild fails, keep the last working Pulse C release. Investigate the failure before another trial.

A successful C rebuild cannot turn a failed Rust run into a pass. Discard the Rust build even after success.
Before changing the default, repeat the [hosted review](#rust-promotion-review) for the proposed commit and review any changes to the adapters.
The trial gives no evidence of live state transfer, concurrent safety, or production performance.

## Buffer Ownership

Each buffer crossing from the shell into verified code has a single writer for
the duration of the call.

- Input ciphertext and stream-fragment buffers are immutable while verified code
  is reading them.
- MsQuic stream fragments passed through
  `handle_authenticated_stream_fragment` must name the matching verified
  `stream_context.sc_id`.
- The shell must not free, reallocate, resize, or mutate a buffer until the
  verified call that received it has returned.
- Destination buffers passed to verified copy/update functions must be
  disjoint from source buffers whenever the callee requires `disjoint` or
  `loc_disjoint`.
- The shell must preserve any live `connection_context`, `stream_context`, and
  cache buffers across calls that rely on stored pointers.
- Connection contexts must set `cc_capacity` to a bound no larger than the
  allocated stream pointer table and keep `cc_num <= cc_capacity` before calling
  verified stream lookup or allocation routines.
- Connection buffers, stream pointer tables, and stream context buffers must be
  pairwise disjoint when calling verified stream close or worker routines that
  may compact the active stream table.
- Ownership transfer must be explicit at FFI boundaries. Borrowed buffers return
  to shell ownership after the call; persistent buffers remain owned by the
  connection, stream, or cache object named in the verified precondition.

## Scheduling Contract

The shell scheduler is responsible for choosing which verified function runs and
when. It must maintain the logical ownership expected by the verified model:

- Prefer `DNS.ShellBoundary.dispatch_authenticated_stream_data` for generated C
  authenticated ingress.
- Prefer `DNS.ShellBoundary.process_ready_stream_for_response` for generated C
  minimal worker error-response on streams already marked `Processing`.
- Prefer `DNS.ShellBoundary.process_ready_stream_for_empty_response` for
  generated C header-only empty NOERROR responses on streams already marked
  `Processing`.
- Prefer `DNS.ShellBoundary.process_ready_stream_for_validated_minimal_response`
  for generated C minimal worker responses that should choose between a
  question-echoing zero-answer NOERROR response and FORMERR based on the
  generated parser boundary.
- Keep `DNS.Worker.Minimal.prepare_worker_minimal_error_response_send` and
  `DNS.Worker.Minimal.prepare_worker_empty_noerror_response_send` as direct
  scaffold helpers, and keep
  `DNS.Worker.Minimal.prepare_worker_validated_minimal_response_send` as the
  current C-linked validated worker response helper until the production
  response path is rewritten into an extraction-friendly representation.
- Prefer `DNS.ShellResponseBoundary.prepare_response_send_for_stream` and
  `DNS.ShellResponseBoundary.complete_response_send_for_stream` for generated C
  response handoff and send-completion/drop cleanup.
- Prefer the `DNS.ShellBoundary.*_via_scheduler` wrappers when the C shell wants
  one scheduler-shaped ABI surface for ingress, minimal worker responses,
  and send-completion/drop cleanup.
- Use `DNS.ShellBoundary.dispatch_stream_reset_via_scheduler` for stream resets
  when no response send is in flight. If a send is in flight, the shell must
  first route the reset/drop through the matching send-completion/drop cleanup
  path so the send slot and stream close together.
- Keep `shell/ism_shell.c` as the fixed-capacity scaffold that owns generated C
  connection/stream buffers.
- Keep `shell/msquic_adapter.c` as the current MsQuic-shaped shell adapter; it
  routes authenticated stream bytes through scheduler helper wrappers, prepares
  ready responses through the generated-validator-backed selector, refuses to
  reuse the single send buffer while a send is in flight, and accepts only the
  matching send-completion or reset/drop callback.
- Keep `shell/ism_event_queue.c` as the current fixed-capacity shell event
  queue for staging authenticated-ingress, ready-response, and send-completion
  or reset events before dispatching them to the adapter/scaffold. Derived ready
  responses from completed ingress are serviced synchronously by the dispatcher
  rather than re-enqueued.
- The default build compiles `shell/msquic_runtime.c` with `ISM_ENABLE_MSQUIC=1`.
  It handles the receive, send completion, reset, and shutdown events from MsQuic.
- Keep `shell/msquic_connection_runtime.c` as the real-MsQuic connection
  callback seam. It accepts listener `NEW_CONNECTION` events, installs the
  connection callback, applies the selected configuration, maps
  `PEER_STREAM_STARTED` events into fixed shell-owned stream slots, reads the
  MsQuic stream ID, and installs the stream callback over the existing
  receive/send-completion/reset path. It closes the MsQuic stream handle when
  the stream shutdown callback completes.
- The Pulse and Low* images include the pinned upstream `msquic.h` header and MsQuic shared library.
  The `msquic-runtime-compile-smoke` test checks the stream and connection callback API types.
  `msquic-runtime-connection-smoke` links/runs a fake-API behavior check for
  listener new-connection handling, peer-started stream slot mapping, stream
  callback installation, shutdown cleanup, and rejected-stream closure,
  `msquic-runtime-link-smoke` links/runs a no-network MsQuic API-table
  open/close check, and
  `msquic-runtime-lifecycle-smoke` opens/closes no-network registration,
  configuration, and listener handles. `msquic-runtime-listener-smoke` starts
  and stops a loopback listener on an ephemeral local port without accepting
  connections or sending traffic. `msquic-runtime-stream-smoke` starts a live
  loopback client/server stream exchange with test-only credentials, permits one
  incoming bidirectional stream, sends a valid DoQ query, and checks that the
  server callback boundary copies real receive bytes into shell-owned ingress
  storage before preparing expected response bytes.
- MsQuic receive bytes must be copied into shell-owned ingress storage before
  verified ingress sees them. The current runtime seam rejects receive fragments
  larger than that fixed-capacity storage and only queues the copied bytes.
- Delayed queueing of receive bytes must keep using shell-owned storage; the
  shell must never retain pointers into callback-owned MsQuic buffers.
- Keep `DNS.ShellScheduler.dispatch_shell_event` as the verified model-level
  dispatch point for authenticated stream data, processing-ready streams, and
  send-completion/drop notifications.
- At most one worker mutates a given `stream_context` at a time until real Steel
  permissions replace the bootstrap adapter.
- A stream in `Processing` carries the complete DNS message length.
  The C shell calls the minimal worker helper.
  The verification build also covers `DNS.Worker.worker_loop` and `DNS.Migration.PulseWorker.worker_loop`.
  Both loops leave the output unchanged when the first matching stream has a different phase.
- Closed or reset streams must not be reused while any verified pointer still
  aliases their buffers.
- The shell must enforce connection, stream, and buffer-count limits before
  allocation. Verified code currently models only conservative first-slot
  lookup/allocation behavior.

## Egress Contract

The preferred MsQuic egress handoff is:

- `DNS.ShellResponseBoundary.prepare_doq_response_send_for_stream`
- `DNS.ShellResponseBoundary.prepare_response_send_for_stream`
- `DNS.ShellResponseBoundary.complete_response_send_for_stream`
- `DNS.QUIC.MsQuicEgress.prepare_response_send`
- `DNS.QUIC.MsQuicSendCompletion.complete_response_send`

Response construction and QUIC writes are not fully integrated. Until the C
shell calls the egress handoff and wires it to MsQuic sends:

- the shell may drop a request after verified processing;
- the shell must pass a caller-owned Low* response buffer and explicit capacity
  to the current minimal worker helper or a future extraction-friendly
  production worker boundary;
- the shell must pass a separate caller-owned stream buffer to
  `prepare_doq_response_send_for_stream`; verified code writes the RFC 9250
  two-octet response length prefix followed by the DNS response bytes into that
  buffer;
- DoQ-framed response bytes handed to `prepare_response_send` must be treated
  as immutable until encryption/write completion, or copied into shell-owned
  send storage before verified code can mutate or free the source bytes;
- the current `shell/msquic_adapter.c` scaffold has one shell-owned send buffer
  and refuses another ready response while that buffer is in flight;
- MsQuic response fragments passed through the handoff must name the matching
  verified `stream_context.sc_id`;
- send-completion callbacks must match the in-flight stream ID and response
  length before the shell clears the send slot or closes the verified stream;
- stream reset/drop events for an in-flight send must be handled as dropped
  send completions for the matching stream before the send buffer is reused;
- stream reset/drop events with no in-flight send must close the stream through
  the reset wrapper and may be repeated after close without reopening state;
- stream close/cleanup must be sequenced after send completion or after the
  shell decides to drop the response by calling `complete_response_send`;
- AEAD encryption, QUIC packetization, congestion control, retransmission, and
  path validation remain trusted responsibilities of the MsQuic shell stack.

## Audit and Test Requirements

The unverified shell must stay small and auditable.

- Keep socket, scheduler, FFI, and allocation code separate from DNS policy.
- Add fuzz tests for malformed packets, fragmented streams, overlong lengths,
  stream resets, allocation failures, and concurrent close/read races.
- Run sanitizers on shell builds when using an ordinary C compiler.
- Run `make c-compile-smoke` after extraction-sensitive changes to
  syntax-check the generated C bundle and EverParse wrapper.
- Run `make c-link-smoke` after generated C boundary changes to link and run
  the current protocol/EverParse generated-wrapper strict-subset checks,
  `DNS.ShellBoundary` ingress/minimal worker response, scheduler helper
  wrappers, and `DNS.ShellResponseBoundary` response handoff/completion harness
  plus the fixed-capacity C shell scaffold and MsQuic-shaped adapter smoke
  path plus the dependency-free MsQuic runtime seam, including reset/drop
  ordering. This does not yet cover the
  rich `DNS.ShellScheduler.dispatch_shell_event` union or a real linked MsQuic
  shell path.
- Run `make candidate-scheduler-c-smoke` in the candidate image to test the Pulse event union.
  The test supplies separate buffers and an unreserved connection.
- Run `make msquic-runtime-compile-smoke` after MsQuic runtime callback changes
  to syntax-check the `QUIC_STREAM_EVENT`, `QUIC_CONNECTION_EVENT`, and
  `QUIC_LISTENER_EVENT` wrappers against the pinned upstream `msquic.h` header
  in both runtime images. Override
  `MSQUIC_CFLAGS` only for non-container MsQuic header locations.
- Run `make msquic-runtime-connection-smoke` after listener, connection, or
  peer-stream callback behavior changes to link and run the fake-API behavior
  harness. This gate must not use a live MsQuic connection or network I/O.
- Run `make msquic-runtime-link-smoke` after MsQuic library, link flag, or
  container dependency changes to link and run the no-network
  `MsQuicOpen2`/`MsQuicClose` smoke against the pinned shared library. Override
  `MSQUIC_LDFLAGS` only for non-container MsQuic library locations.
- Run `make msquic-runtime-lifecycle-smoke` after MsQuic object-lifecycle or
  handle-ownership changes to open and close no-network API-table,
  registration, configuration, and listener handles. This gate must not call
  `ListenerStart` or bind sockets.
- Run `make msquic-runtime-listener-smoke` after MsQuic listener-start or
  socket-binding changes to start and stop a loopback listener on an ephemeral
  local port. This gate must not accept connections or send traffic.
- Run `make msquic-runtime-stream-smoke` after live stream receive-path, MsQuic
  credential/configuration, stream-limit, or callback ownership changes. This
  gate uses test-only loopback credentials and live local UDP, and it checks
  receive-to-response preparation without proving production polling, timer, or
  send-path behavior.
- Run `make pulse-rust-smoke` after a change to the Rust capacity interface.
- Run `make pulse-rust-ingress-shell-smoke` after a change to the Rust stream experiment.
- Keep generated EverParse wrapper symbols aligned with `make
  everparse-generate` and `make everparse-verify`.
- Update `docs/THREAT_MODEL.md` whenever the shell gains or loses trusted
  behavior, exported entry points, ownership assumptions, or adapter contracts.

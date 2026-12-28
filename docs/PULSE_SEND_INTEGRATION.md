# Pulse send runtime integration

DR-0030, reviewed 2026-10-09. This opt-in lane connects the [send ABI](PULSE_SEND_C_ABI.md) to the C/MsQuic runtime.
The default Pulse runtime also uses this ABI and checks pending ingress.
It is not an end-to-end ownership proof.

DR-0043 adds a seventh lane through `pulse-guarded-ingress-integration-check`.
That lane also routes pending ingress through the send session.
Its stronger state checks and compatibility limits appear in [the guarded ingress integration review](PULSE_GUARDED_INGRESS_INTEGRATION.md).

## Selection and build

First run `make candidate-check` in the pinned candidate image.
Then run `make pulse-send-integration-check` in the Low* image.
Use the same `CANDIDATE_LANE` value for both commands if you override it.

The lane enables `ISM_USE_PULSE_STREAM`, `ISM_USE_PULSE_TABLE`, `ISM_USE_PULSE_RESPONSE`, and `ISM_USE_PULSE_SEND`.
The send flag requires the other three flags.
All translation units that share shell records must use the same flags.
The opt-in flag extends shell, adapter, event, and runtime records.
The Low* baseline keeps its previous layout. The default build requires the extended records.

Outputs use `dist/pulse-send-integration-v2026.09.13/` and the matching `obj/` directory.
The gate checks four candidate archives and the selected symbols in compiled shell, adapter, runtime, and queue objects.
It rejects legacy completion calls in the selected send path.
Only C objects and neutral headers cross the toolchain boundary.
The gate does not mix checked F* files or KaRaMeL inputs from different compilers.

## Session and shell mapping

One connection retains one send session across sends and runtime-slot reuse.
The first send allocates session metadata and the generated control box.
Idle table reload preserves the generation.
Allocation failure prevents submission, and partial allocation failure frees the first allocation.
The adapter never owns or frees caller message or response bytes.

Before submission, the shell prepares descriptor metadata and then obtains a Pulse reservation descriptor.
The send-enabled lane retains the stable preparation helper.
The worker lane replaces that helper with synchronous Pulse preparation through response ABI version 2.
The latter records the original physical context, stream ID, generation, bytes, length, and FIN.
The whole send capacity must remain live and immutable until truthful release.
Only one send can remain pending per connection.

While a send is pending, shell lookup, open, and close use the generated guarded table operations.
The adapter checks shell correspondence before each operation and completion.
It compares table order, count, capacity, active IDs, message identities, capacities, and the reserved phase.
It blocks shell ingress, FIN, worker writes, and reset for the reserved ID.
This guard also blocks another context with that ID.

The persistent Pulse contexts are metadata shadows, not the live shell contexts.
Unrelated shell phases can change through existing ingress or worker operations.
Those phase changes do not update the pending shadow.
Completion imports table order and active flags, resets retired slots, and preserves unrelated live phases.
Thus, the proof governs the shadow heap, and the C mapping remains trusted.
No theorem connects arbitrary live-shell phase updates to Pulse ownership.

Direct C callers must preserve live storage, truthful capacities, separation, and serialized access.
They must not write through aliases, mutate reserved metadata, or reinitialize a live connection.
Numeric checks do not establish pointer liveness or exclusive ownership.
The first four mixed builds retain Low* worker calls.
The worker lane removes legacy helper calls and stable generated shell types.
Its independent runtime gate retains actual EverParse and the neutral Pulse ABIs.

## Notification identity

The adapter captures a receipt before submission.
The receipt contains the original session pointer, stream ID, generation, and length.
Queue events copy this receipt by value.
Completion never substitutes the identity of the current send for an old queued receipt.

The MsQuic callback cookie encodes the generation through `uintptr_t` as an opaque `void *` value.
The callback compares the cookie without dereferencing it.
A reused runtime record therefore does not turn an old cookie into the current generation.
The callback also checks the bound stream handle and pending state before using the retained receipt.

This representation requires the reviewed native 64-bit target.
Integer-to-pointer conversion is implementation-defined in C.
The build checks pointer width, and submission checks the numeric round trip.
These checks do not establish portability to capability pointers or another C implementation.
The final `UINT64_MAX` generation remains usable once.
The next begin rejects instead of wrapping or replacing the live session.

The adapter rejects wrong session, ID, generation, or length.
It also rejects duplicate completion while idle.
Legacy ID/length-only adapter and runtime completion APIs return false in this lane.
Shell completion APIs without a generation cannot retire a pending Pulse send.

Identity is unique only within the live session.
Correct stream routing and connection routing remain trusted.
Independent sessions can issue identical generations.
Neither identity nor a matching cookie authenticates a callback or proves transport release.

## Release and teardown

MsQuic retains submitted buffers until `SEND_COMPLETE`, which returns the application context.
The selected runtime relies on this contract.
See the pinned [StreamSend contract](https://raw.githubusercontent.com/microsoft/msquic/v2.5.9/docs/api/StreamSend.md)
and [stream events](https://raw.githubusercontent.com/microsoft/msquic/v2.5.9/docs/api/QUIC_STREAM_EVENT.md).

A successful callback retires the original receipt as completed or dropped.
Cancellation, or a preceding reset, selects dropped.
Submission failure also retires that receipt as dropped.
A sender that returns failure must retain no buffer ownership.

Reset, abort, and early stream shutdown do not release a pending send.
The runtime retains its buffer, receipt, and stream slot until a matching completion.
Invalid notifications leave the pending state intact.
This behavior can retain resources if the transport violates its contract.
It does not fabricate a release to restore availability.

An empty event queue carries the captured receipt through one dispatch.
If unrelated events fill the queue, the callback completes the receipt directly through the adapter.
It leaves those events in place.
This avoids losing release behind queued work or clearing runtime state before dispatch fails.

A stream slot closes only after shutdown and send release.
The connection shutdown path requires released stream slots and an empty queue before session disposal.
The live loopback fixture disposes metadata after its registration closes.
MsQuic requires shutdown before closing an active stream.
See the pinned [StreamClose contract](https://raw.githubusercontent.com/microsoft/msquic/v2.5.9/docs/api/StreamClose.md).

Manual users must drain callbacks and queued receipts before `ism_msquic_adapter_dispose`.
Disposal rejects pending sends and marks the connection retired.
It frees metadata only.
Initialization creates a new namespace, not a generation reset within a live namespace.
Callers must not recycle connection storage, handles, or session addresses while old callbacks can still arrive.

## Checks and limits

The new runtime fixture uses the actual selected shell, adapter, queue, and runtime with a fake MsQuic submission function.
It tests:

- All four completion/drop pairs with the same ID, context, and response storage.
- Old callbacks after runtime-record reuse and old receipts after queue dispatch.
- Wrong session, ID, length, cookie, and stream handle.
- Full-queue completion, duplicate notifications, and APIs without a generation.
- Unrelated table compaction, duplicate-ID order, and preservation of unrelated live phases.
- Reserved-phase or active-ID mismatch, with pending state retained.
- Failure at either allocation, submission failure, early shutdown, and pending disposal rejection.
- Final-generation use and repeated exhaustion without counter reset.

The connection fixture tests shutdown before completion and defers slot release.
The gate also runs existing differential tests, both C smoke gates, and all six MsQuic gates.
The last gate exchanges real query and response bytes with test-only credentials.

These checks supplement review of unverified C.
They do not prove callback authenticity, concurrent ownership, full DNS correctness, or production event-loop behavior.
No F* admission, ownership axiom, or proof weakening is necessary for this integration.
The [M4 review](PULSE_MIGRATION_INVENTORY.md#isolated-candidate-and-runtime) selects guarded ingress with the minimal worker. M5 covers stable promotion.

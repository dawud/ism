# Standalone Pulse send C boundary

DR-0028 records the standalone ABI review from 2026-10-07.
DR-0030 adds an [opt-in runtime lane](PULSE_SEND_INTEGRATION.md).
The ABI contract below still applies.
Neither slice establishes an end-to-end asynchronous ownership proof.

## Extraction and representation

`candidate-send-extract` checks the sealed interface, implementation, and all four proof-client modules before extraction.
F* warning 250 and KaRaMeL warnings 2/4/15 are fatal.
The build uses no `--lax` option or replacement ownership primitive.
The bundle includes send, table, stream, combined ingress, `Pulse.Lib.Pervasives`, `Pulse.Lib.Box`, and `FStar.Pervasives.Native`.
Ghost resources and snapshots erase.

The four send test modules remain outside extraction.
The inventory includes the interface and implementation as candidate inputs for verification and extraction.

The reviewed generated code contains native records, tagged options, uint64
identity comparisons, guarded increment, bounded table operations and native
allocation/free. KaRaMeL lowers Box primitives itself; no handwritten Box shim
is linked. F* reports that polymorphic Box declarations are not emitted as
standalone definitions; the downstream strict extraction and unresolved-symbol
guard establish that no such primitive is left unimplemented. Generated
pending-only functions have an abort path for an impossible idle option tag;
the C adapter checks the mode before calling them.

Only `migration/c/ism_pulse_send.h` crosses the neutral boundary. It uses
standard integers, byte pointers, an opaque session and the existing four-slot
neutral table format, not generated Pulse/Low* types. Layout assertions retain
the reviewed native x86_64 target. `libism_pulse_send.a` contains exactly the
generated send object and `ism_pulse_send.o`; table helpers are bundled/static,
so linking existing candidate archives does not duplicate their exported APIs.

DR-0042 adds the guarded ingress operation to send ABI version 2.
The archive guard requires its generated and neutral exports and rejects exports of ingress helpers.
DR-0043 selects guarded ingress through send ABI version 3 in a seventh lane.
The C mapping and input descriptor check remain trusted.

## Persistent ownership and borrowed storage

The session owns a persistent connection, four distinct context records, their
pointer permutation, a metadata mirror and one generated control box. The box
retains a descriptor pointing into those persistent contexts while pending.
Rebuilding temporary contexts for each call would leave that pointer dangling;
the standalone adapter never does that.

Creation copies the caller's table metadata. It does **not** retain the table
snapshot pointer, copy message bytes, or adopt/free message storage. All four
message allocations must be live, mutually separate and at least 65535 bytes,
with truthful capacities. They remain borrowed until successful idle replacement
or session destruction. Output descriptors/snapshots contain borrowed pointers,
not transferred ownership or writable references to internal context records.

| Operation | Effect / caller obligation |
| --- | --- |
| `create(table, floor)` | Validate/copy the four-slot snapshot, allocate session and control box. NULL means invalid metadata or allocation failure. Normal floor is zero; no live counter reset is exposed. |
| `load_table` | Idle-only validated metadata refresh into the same persistent contexts. Does not replace the control box or reset the generation. Busy rejection leaves everything unchanged. Caller may retire replaced message allocations only after success. |
| `snapshot` | Copy current metadata/permutation without transferring ownership or changing state. Caller supplies separate live aligned output storage. |
| `begin` | Require idle state, bounded response length, fin 0/1, and separate live response/output storage. Missing ID or exhausted generation rejects. Success retains the exact response pointer/length/FIN, physical context index and ID/generation pair. |
| `inspect` | Pending-only read of the descriptor; idle rejects. No response byte is read or modified. |
| `table_apply` | Pending-only guarded lookup/open/close. Preserves full/duplicate rejection and the reserved-ID guard, tracks compaction, and mirrors current IDs/phases/permutation. Idle or invalid operation is rejected. |
| `ingress` | Pending-only combined ingress uses the first active context for the ID. Success updates its phase and message bytes. The input, reserved context, and full pending response remain unchanged. See the guarded ingress contract below. |
| `finish` | Dispatch idle notifications to rejection; otherwise compare both ID and generation. Matching completed/dropped removes the exact reserved context. Caller must already know the transport released the response. |
| `destroy` | Reject while pending. Idle destruction frees only session/control metadata. Caller must first drain/retire the callback namespace; it must never use the freed handle again. |

Boolean-style results are ACCEPTED=1, REJECTED=0, INVALID=`UINT32_MAX`.
`table_apply` instead returns the existing table ABI's index/count/capacity or
close boolean; INVALID is distinct from all valid results. `begin` combines
busy/missing/exhausted into REJECTED.
Invalid descriptors and outcomes preserve state and outputs.
Successful operations preserve response bytes.
Only guarded ingress can change message bytes through this API.
The send interface rejects `ISM_PULSE_TABLE_DISPATCH_CLOSE` in both idle and pending states.
A pending reset uses the guarded close operation. Only `finish` can remove the reserved context.

The **entire supplied response capacity**, not just the sent prefix, remains
live and immutable until an accepted truthful completion/drop. This corresponds
to the sealed full-array resource, and forbids writes through retained caller
aliases. Response and output storage must be separate from session/control
storage, all message buffers and one another. Pending response storage is also
excluded from snapshot/inspection output. Zero capacity/length still requires a
nonnull live pointer; an empty byte range carries no bytes. Range/overflow,
alignment and alias checks do not establish actual allocation liveness or sizes.

## Guarded ingress in ABI version 2

DR-0042 extracts the operation proved in DR-0041.
`ism_pulse_send_ingress` accepts a session, stream ID, input descriptor, length, FIN, and phase output.
The session must be pending.
The adapter selects the first active context for the ID through the generated lookup.
It supplies that persistent context and its message array to the checked operation.
It never imports a temporary context or reloads pending metadata.

Generated code reads the active option and compares the reserved ID.
It returns None for that ID or calls private combined ingress for another ID.
The connection and explicit message parameters serve proof obligations and erase from executable use.
The adapter must establish first-match membership and message identity.

The adapter returns REJECTED for an idle session, a missing ID, or the reserved ID.
A NULL session or invalid descriptor returns INVALID.
Idle rejection precedes descriptor checks.
For pending sessions, descriptor checks precede ID lookup and reserved-ID rejection.
Rejection preserves the output, session state, and all bytes.

ACCEPTED returns a neutral phase and updates the same phase in the metadata mirror.
Protocol rejection returns ACCEPTED with Done and can include the model's bounded copy.
Only the selected phase and message bytes can change.

The input and output must be separate from each other and from all session resources.
The adapter checks their complete ranges against session storage, the control box, all four message arrays, and the complete response capacity.
Output storage must be aligned for `ism_pulse_phase`.
Input length must fit its capacity, and FIN must be zero or one.

For zero length, a separate local byte supplies the empty input resource.
The adapter ignores the caller's input pointer and capacity in that case.
It retains neither input nor output pointers.
Creation or idle reload establishes message capacity and phase representability.
Numeric checks cannot establish actual C ownership or allocation liveness.

The operation follows raw combined ingress semantics.
An empty FIN can advance a body state whose current length already equals its expected length.
The existing runtime rejects that inconsistent state through a separate compatibility check.
See [the guarded ingress integration review](PULSE_GUARDED_INGRESS_INTEGRATION.md) for the pending-state compatibility exception.
The seventh lane selects guarded ingress through its standalone C ABI.
The sixth lane retains its earlier path.

The send archive exports the guarded operation and its neutral adapter.
Its bundled ingress helpers remain private, and proof helpers remain absent.
The archive guard checks these conditions and the dependency allowlist.
The compiled selection check requires the guarded adapter, neutral ingress operation, and input check in the seventh lane.
The manifest's format version remains 1, separate from send ABI version 3.
Its hashes include the new regression source and changed extraction inputs.

The regression source compiles once with direct generated comparisons and once with only neutral headers.
It checks fragment splits, combined and empty FIN, duplicate FIN, malformed lengths, maximum lengths, and representable invalid phases.
It checks first-match selection, duplicate reserved IDs, compaction, reopen, completion/drop, stale identities, and same-ID reuse.
It checks full input preservation, response preservation, message tails, and guard bytes.
Invalid descriptor tests cover range overflow, capacity, alignment, FIN, and overlap with session, message, input, and response storage.

The direct comparisons check every context, table permutation, phase, and message byte.
These tests supplement the proofs and C review. They do not prove the C adapter.

## Input checks in ABI version 3

DR-0043 adds `ism_pulse_send_check_input(session, input, capacity)`.
It checks a proposed full input range without reading or writing its bytes.
The range must be separate from session metadata, control storage, all message arrays, and the full pending response.
A pending session returns ACCEPTED for a separate range or INVALID for an invalid descriptor.
A NULL session returns INVALID, and an idle session returns REJECTED.

The caller must supply a live session and truthful capacities.
Zero capacity still requires a nonnull pointer with a valid numeric range.
The new runtime lane calls this check before copying receive bytes.
The check is trusted C and supplies no Pulse resource or authentication evidence.
The runtime then calls the existing guarded ingress operation.
The runtime mapping requires matching phases for every active context.

See [the guarded ingress integration review](PULSE_GUARDED_INGRESS_INTEGRATION.md) for state correspondence and the empty-FIN exception.

## Allocation, failure and teardown review

The extracted Box allocator uses `KRML_HOST_MALLOC`, initializes only on a
nonnull result, and can return NULL. The generated F* success resource must not
be inferred for that failure branch. The adapter checks both its session
allocation and the returned box before any generated dereference. If the second
allocation fails, it frees the first and returns NULL without changing caller
metadata/bytes. Native optimization may combine malloc/initialization into
calloc; both are reviewed dependencies. Destruction calls the generated box
destructor then frees the session, never a caller byte buffer.

Link-only failure injection tests reject each allocation independently, check
cleanup of the partial allocation, reject destruction while pending, and check
balanced two-allocation/two-free teardown. These hooks are absent from the
production archive and forbidden by its dependency guard. The adapter and this
failure handling are trusted C, not new F* proofs or allocation axioms.

## Identity and integration limits

Identity is unique only within a live slot/session. Idle reload preserves its
counter; generations do not wrap, and `UINT64_MAX` is usable once. Context
compaction and same-ID/context/buffer reuse do not cause an old generation to
match a new send. These facts follow from the checked F* contracts; C tests
supplement the extraction and marshaling review.

The caller must retain the **original** notification and route it to the
**original live session**. A new session can issue identical numeric pairs.
The ABI does not reject cross-session misrouting, authenticate notifications,
drain callbacks, or make a dangling/recycled handle safe. Even matching identity
does not establish transport quiescence. Every operation touching a session and
its borrowed storage must be exclusive and serialized.
The API permits one pending send and uses no locks.
Guarded ingress and table operations are available while pending.
Arbitrary context writes and worker mutations remain outside this interface.

`ism_pulse_send.c` and the shared native phase/range helpers are unverified TCB.
Checking metadata and using actual persistent allocations supports review; it
does not prove that raw C pointers establish Pulse resources. No assumed
ownership bridge, crypto/authentication primitive or callback model is added.

`candidate-send-c-smoke`, required by `candidate-check`, runs direct generated
tests against integer-index expectations, neutral-ABI interleaving/replay/alias
tests and allocation-failure tests.
The source/product manifest covers contracts, tests, adapters, headers, and build inputs.
It detects stale or mixed artifacts, not malicious provenance.
The runtime selection mode checks five compiled objects for required Pulse operations and forbidden legacy completion calls.

Default, ingress-only, table-enabled, and response-enabled lanes retain their existing descriptor and completion paths.
They do not link the send archive.
The separate [send-enabled lane](PULSE_SEND_INTEGRATION.md) tests original callback identity, session mapping, allocation failure, and deferred teardown.
Those tests do not establish end-to-end buffer ownership or justify toolchain promotion.

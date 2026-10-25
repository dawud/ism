# Standalone Pulse send C boundary

DR-0028 records the standalone ABI review from 2026-10-07.
DR-0030 adds an [opt-in runtime lane](PULSE_SEND_INTEGRATION.md).
The ABI contract below still applies.
Neither slice establishes an end-to-end asynchronous ownership proof.

## Extraction and representation

`candidate-send-extract` verifies the sealed interface, its implementation and
all three proof-client modules before checked extraction. F* warning 250 and
KaRaMeL warnings 2/4/15 are fatal; no `--lax` or replacement ownership primitive
is used. The bundle includes the real send, table and stream modules,
`Pulse.Lib.Pervasives`, supported `Pulse.Lib.Box` and `FStar.Pervasives.Native`
for the option datatype. Ghost resources/snapshots erase. The three send test
modules remain verification-only; the interface and implementation are inventoried
as candidate verification/extraction inputs.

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

DR-0041 adds a proof-only guarded ingress operation to the sealed send module.
It does not enter this C ABI or change runtime selection.
The archive guard rejects exports of that operation and its specification helpers.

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
| `finish` | Dispatch idle notifications to rejection; otherwise compare both ID and generation. Matching completed/dropped removes the exact reserved context. Caller must already know the transport released the response. |
| `destroy` | Reject while pending. Idle destruction frees only session/control metadata. Caller must first drain/retire the callback namespace; it must never use the freed handle again. |

Boolean-style results are ACCEPTED=1, REJECTED=0, INVALID=`UINT32_MAX`.
`table_apply` instead returns the existing table ABI's index/count/capacity or
close boolean; INVALID is distinct from all valid results. `begin` combines
busy/missing/exhausted into REJECTED. Invalid descriptors/outcomes leave state and
outputs unchanged; successful operations preserve message and response bytes.

The **entire supplied response capacity**, not just the sent prefix, remains
live and immutable until an accepted truthful completion/drop. This corresponds
to the sealed full-array resource, and forbids writes through retained caller
aliases. Response and output storage must be separate from session/control
storage, all message buffers and one another. Pending response storage is also
excluded from snapshot/inspection output. Zero capacity/length still requires a
nonnull live pointer; an empty byte range carries no bytes. Range/overflow,
alignment and alias checks do not establish actual allocation liveness or sizes.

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
its borrowed storage must be exclusive and serialized. There are no locks or
multi-send semantics, and no new pending-state ingress/worker mutation API.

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

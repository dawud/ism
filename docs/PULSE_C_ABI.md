# Mixed Pulse/Low* stream C boundary (M3)

The M3 comparison selects the Pulse stream implementation for both shell data entry points and FIN.
The Low* image supplies the remaining operations. See [DR-0020](DECISIONS.md#dr-0020-integrate-the-pulse-stream-port-through-a-versioned-c-only-boundary).
[The default runtime](PULSE_MIGRATION_INVENTORY.md#m5-promotion) uses the combined ingress archive.

M4 adds a separate `pulse-table-integration-check` lane that also selects table
lifecycle through [PULSE_TABLE_C_ABI.md](PULSE_TABLE_C_ABI.md). The stream-only
scope described here remains available and separately tested.

## Artifact and call boundaries

The candidate bundle verifies the shared model and real Pulse implementation,
then extracts those modules with `Pulse.Lib.Pervasives` using F*'s checked
extraction pass and default cross-module inlining. The library helper is from
the pinned bundle, not a new assumed runtime primitive. `--no_cmi` cannot be
used here. Executable `SizeT.uint32_to_sizet` conversions replace the model-only
conversion; the same proven bounds justify them. No source contract is weakened.

The generated C and candidate marshaler compile with candidate headers into
`libism_pulse_stream.a`. The stable-side marshaler and shell compile with only
stable generated headers and the neutral `migration/c/ism_pulse_stream.h`.
Only the C archive and neutral ABI join the builds: no generated struct casts,
shared checked files, mixed `.krml` inputs or candidate-generated headers in
stable translation units.

The actual selected receive path is:

```text
MsQuic callback → copy into runtime-owned ingress_buffer → queue + synchronous dispatch
  → C shell → stable-layout marshaler → neutral C ABI → candidate-layout marshaler
  → dispatch_authenticated_stream_data → handle_stream_data
FIN event → queue + dispatch → same C boundary
  → dispatch_authenticated_stream_fin → handle_stream_fin
```

The queue must be empty before copying into the reusable ingress buffer. The
existing runtime checks this, bounds the copy and dispatches immediately.
Caller serialization remains required; this is not a proof that callbacks
cannot race. The direct shell data API likewise requires exclusively owned
input, not a merely shared read-only pointer.

## ABI version 1

This is a native Linux x86_64 C ABI, not a serialized/network format. The two
compilers must report the same C target. `ism_pulse_phase` contains `uint32_t`
`expected/current`, then `uint8_t` `tag/high`; its size is 12 bytes and tag
offset 8. `ism_pulse_result` contains that phase plus a `uint8_t` shell result
code (offset 12, total size 16). Both sides assert the layout. The stream ID is
`uint64_t`, fragment length is `uint32_t`, capacities are `size_t` (at least
32 bits). Unused fields are zero initialized; padding is not compared or sent.

| Neutral tag | Phase fields | Existing shell result code |
| --- | --- | --- |
| 0 | ReadingLength | 0 |
| 1 | ReadingLengthHigh: high | 0 |
| 2 | ReadingMessage: expected, current | 1 |
| 3 | AwaitingFin: expected | 4 |
| 4 | Processing: expected | 2 |
| 5 | Done | 3 |

The candidate's generated enum values differ from the stable ones. Both
marshalers switch on named constructors; neither casts raw generated unions
or assumes enum equivalence. The shell checks the runtime ABI version before
calling and updates only `sc_phase`. `sc_id` and `sc_buf` remain unchanged.

DR-0053 moves the code calculation into the Pulse dispatch wrappers.
Each wrapper returns the shared model code for the phase in the updated context.
The stable proof covers all six phase constructors. Both shell data entry points use the same Pulse wrapper.
The caller must supply a matching stream ID for data. C still compares the IDs and converts phase records.
The Pulse adapters for streams, ingress, and sends share the [encoder for generated types](../migration/c/pulse_phase_encode.h).

The shell converts its own phase type with the [inline encoder](../shell/pulse_stream_adapter.h).
The [stream adapter](../shell/pulse_stream_adapter.c) supplies the external definition under C11.
Both forms use the same named cases. An unknown tag produces `UINT8_MAX`, which the table decoder rejects.
The stream and table manifests include both files. Rebuild the archives and shell objects after a change to the encoder.

## Ownership, lifetime and rejection

The C adapters are reviewed and tested, **not verified**. The caller supplies
real, live, correctly aligned storage with truthful capacities and exclusive
access for the duration of each call. Context, message and input storage must
be disjoint. Pointer checks cannot establish allocation provenance, liveness,
authentication, or synchronization.

- Data requires at least 65535 message bytes and `len <= input_capacity`.
  The candidate marshaler checks nonnull/range overflow and message/input
  non-overlap using the supported flat-address representation. The stable
  marshaler supplies the shell's fixed message capacity and input length;
  it cannot validate that a caller's allocation is really that large.
- Zero-length input uses a distinct local byte and does not dereference the
  caller's input pointer. FIN requires two message bytes and leaves them intact.
- A stack-local candidate context supplies a separate reference. There is no
  allocation, free, escaped/retained pointer, delayed borrow or ownership transfer.
  Input bytes and message bytes outside the copy plan remain unchanged.
- Unknown raw tags, expected lengths above 65535, invalid descriptors and
  mismatched shell stream IDs reject to Done/code 3. Descriptor rejection occurs
  before message/input mutation. This is not a guarantee about forged pointers.
- Historically representable but invalid typed states retain their behavior:
  zero-ID FIN on `AwaitingFin 0` yields `Processing 0`; invalid body counts reject.
  A protocol-rejected fragment can copy a bounded body prefix before Done,
  exactly as specified in the shared model. Do not generalize the descriptor
  rejection rule to all protocol errors.

The Pulse postconditions and stable model-correspondence proofs apply under
their respective ownership/liveness preconditions. C review and tests support
the connection between them; no theorem currently verifies the C marshalers or
the complete callback ownership trace. MsQuic authentication, table lifecycle,
worker/send storage and serialized scheduling keep their existing trust limits.

## Extraction review and gates

Reviewed output uses native uint8/32/64 integers, pointers, a bounded `size_t`
copy loop and local context copies. Ghost arrays, ownership predicates and
validity lemmas erase; no heap allocator, GC, missing Pulse runtime primitive or
proof evaluator is linked. Each copy is at most 65535 bytes; local adapter
storage is constant size. This is a structural review, not a throughput or
whole-server resource benchmark. F* extraction warning 250 and KaRaMeL warnings
2/4/15 are fatal for this real-port extraction; new C translation units compile
with `-Wall -Wextra -Werror`. Existing stable extraction/C warning debt remains.

`candidate-check` requires proof tests, standalone C tests, and the inventory.
The standalone C test covers every split of a minimal framed message, early and
repeated FIN, excess bytes, short/max lengths, ID bytes, copied/input/guard bytes,
terminal/invalid states and rejected buffer descriptors. It is separate from
the original value pilot.

`check_stream_artifacts.py` hashes candidate source/build inputs and C products,
records the toolchain lock/provenance/target, rejects stale artifacts and checks
archive membership and unresolved runtime symbols. It detects accidental build
drift, not malicious artifacts or an untrusted manifest generator. It also
checks the actual compiled shell object references Pulse data/FIN and no legacy
ingress/FIN entry points; that same object is used by the mixed runtime tests.

`pulse-integration-check` requires stable verification/extraction and EverParse,
then runs 1071 differential state/byte/FIN comparisons and the existing C audit
and all MsQuic smoke gates, including callback and live loopback exchange.
Generated-header ABI assertions and explicit conversions preserve the existing
public shell types. Both toolchain lanes remain required in CI; hosted CI and
branch-protection configuration are distinct from locally executed evidence.

## Reproduce and roll back

Use the [two comparison images](../README.md#low-rollback-and-mixed-comparisons) on the same checkout.
Run `make candidate-check` in the candidate image. Then run `make pulse-integration-check` in the Low* image.
Rebuild the archives if the manifest rejects a source change. Use `make check` in the Low* image for rollback.

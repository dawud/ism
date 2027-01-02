# Pulse worker C ABI

## Scope

The standalone archive contains the extracted Pulse minimal worker and a neutral C adapter.
The standalone gate does not select a runtime implementation.
The separate fifth lane selects this ABI through [the worker runtime adapter](PULSE_WORKER_INTEGRATION.md).
The [default runtime](PULSE_MIGRATION_INVENTORY.md#m5-promotion) selects this ABI with guarded ingress.

The question selector handles the existing zero-ID, uncompressed question-only subset.
It returns exact question-echo NOERROR bytes, FORMERR bytes, or no response.
Separate header-only builders return FORMERR or empty NOERROR without applying question eligibility or the zero-ID rule.
It does not implement an authoritative or recursive DNS server.

## Caller contract

The public header is `migration/c/ism_pulse_worker.h`.
Worker ABI version 3 uses the neutral table from [table ABI version 2](PULSE_TABLE_C_ABI.md).
It retains the three single-buffer functions from version 2.
The shell rejects an ABI version mismatch.
Archive checks require the new exports and current source/product hashes.

### Table dispatch

`ism_pulse_worker_dispatch` accepts a table snapshot, stream ID, mode byte, optional parser callback, destination, storage size, and writable capacity.

1. Supply a live, aligned table with four separate message buffers of at least 65,535 bytes each.
2. Supply a nonnull destination separate from the table and all four buffers.
3. Give the call exclusive access to this storage until it returns.
4. Use truthful sizes and a writable capacity within the destination size.

The adapter rejects invalid table descriptors, slot orders, phase tags, lengths, and buffer ranges before it calls Pulse.
Pulse searches the active prefix for the first matching ID. It tests only that stream for `Processing`.
A miss, another phase, or an unknown mode returns zero without writes or callbacks.

| Mode | Action on a ready stream |
| --- | --- |
| `ISM_PULSE_WORKER_VALIDATED` (0) | Apply the question selector. |
| `ISM_PULSE_WORKER_FORMERR` (1) | Build the FORMERR header. |
| `ISM_PULSE_WORKER_EMPTY_NOERROR` (2) | Build the empty NOERROR header. |
| `ISM_PULSE_WORKER_PARSED` (3) | Call the parser before selecting a response. |

The parser callback receives the selected message pointer and logical length.
It must preserve caller storage, read only within that length, and retain no pointer.
Acceptance (1) selects the question worker. Rejection (2) selects FORMERR only for a complete header with a zero ID.
A null callback or any other code returns zero without writes.
The dispatcher preserves the table and the message buffers. A zero result preserves the entire destination.

### Single-buffer functions

Apply these requirements to `ism_pulse_worker_prepare`.

1. Supply live request and destination storage.
2. Supply truthful storage sizes.
3. Keep the request length within the request storage size.
4. Keep the writable capacity within the destination storage size.
5. Keep the full declared storage ranges separate.
6. Give the call exclusive access to both ranges.
7. Preserve both allocations until the synchronous call returns.

The adapter checks numeric bounds, address wrap, and range overlap.
These checks assume the reviewed native flat-address target.
They do not establish allocation provenance, actual allocation sizes, or exclusive ownership.

The adapter accepts null pointers only for empty storage.
It substitutes separate local bytes for empty arrays.
The function does not retain pointers, allocate storage, create descriptors, or send packets.

## Question-selector results

| Condition | Result |
|---|---|
| Invalid descriptors, overlapping ranges, or wrapped ranges | Zero, without writes or a validator call |
| Request shorter than 12 bytes or nonzero ID | Zero, without writes or a validator call |
| Local eligibility failure or zero validator result | A 12-byte FORMERR response if capacity permits |
| Eligible request and nonzero validator result | A question-echo NOERROR response if capacity permits |
| Insufficient capacity for the selected response | Zero, without writes |

Question eligibility requires a request length from 17 through 271.
It requires QDCOUNT one, zero other counts, and an exact bounded uncompressed name followed by four question bytes.
A valid question with insufficient capacity does not fall back to FORMERR.

The function preserves the request.
It preserves destination bytes after the returned length.
A zero result preserves all destination bytes.
The validator can run even when destination capacity is insufficient.

## Header-only results

The header functions are `ism_pulse_worker_prepare_error` and `ism_pulse_worker_prepare_empty_noerror`.
They use the same storage, size, and separation contract as `ism_pulse_worker_prepare`.
They require at least 12 request bytes and 12 writable destination bytes for success.
They do not inspect the question, enforce zero ID, or call the validator.

Both functions echo the two request ID bytes and clear all four counts.
FORMERR writes flag bytes `0x81` and `0x01`.
Empty NOERROR writes `0x80 | (request[2] & 0x79)` and `request[3] & 0x10`.
Success returns 12 and preserves the destination tail and source.
Descriptor rejection or insufficient length/capacity returns zero without writes.

The stable header builders permit aliases that the Pulse API rejects.
The Pulse contracts and differential comparison require separate storage.
This restriction does not change the stable contracts or earlier runtime lanes.

## Validator bridge

The generated Pulse selector accepts a callback.
Its proof requires a bounded question window and unchanged request bytes.
The contract describes final bytes, not a trace of memory operations.
Its result relation does not establish DNS validity.

The [separate F* proof](PARSER_EQUIVALENCE.md#generated-question-correspondence) covers every question that passes the worker eligibility test.
The generated parser agrees with the reference parser on that slice.
The generated validator consumes the slice on success. Its contract also permits an action error.
These results do not specify the return value of the C callback.

The candidate adapter passes `ism_pulse_worker_validate_question` as this callback.
The neutral callback header is `migration/c/ism_pulse_worker_validator.h`.
The arguments contain the request base, name length, offset 12, and question length.
The name length is from 1 through 255.
The question length is the name length plus four.

The stable build compiles `migration/c/ism_pulse_worker_everparse.c`.
This adapter passes `request + offset` to `DnsprotocolCheckDnsUncompressedQuestion`.
It converts the generated BOOLEAN result to zero or one.

The bridge requires the callback preconditions.
It does not independently establish pointer bounds.
The generated validator and its error hook must preserve caller storage.
The test error hook only counts errors.

The candidate archive contains no validator implementation.
Standalone candidate tests supply fixed-result callbacks for zero, one, and 255.
The stable bridge gate links the actual generated EverParse implementation.
Its test wrapper records calls and then invokes the real validator.
Neither test callback enters a runtime archive.

The C adapters remain trusted.
No new F* admission, assumed implementation, or ownership axiom supports them.
C tests supplement review but do not prove that raw pointers establish Pulse resources.
Shared response correspondence still requires the same validator decision.
The bridge does not prove runtime-validator equivalence or full DNS semantics.

## Build and evidence

Run `make candidate-check` in the pinned candidate image.
The focused target is `make candidate-worker-c-smoke`.
It requires worker proofs, strict extraction, direct C tests, and neutral ABI tests.
KaRaMeL uses `-fparentheses` to satisfy strict C warnings without warning suppression.

Run `make pulse-worker-everparse-check` in the pinned Low* image.
Use the same checkout and candidate lane.
This gate requires stable extraction, which includes verification and separate EverParse generation.
Only the candidate archive and neutral headers cross the compiler boundary.
No candidate generated header, checked module, or KaRaMeL input enters the stable build.

The worker manifest records source and product hashes, candidate pins, and the C target.
It includes the bridge, schema, three container recipes, shell adapter, and runtime tests as source inputs.
Archive checks reject unexpected members, dependencies, and exports.
The bridge check requires the actual generated wrapper symbol.
The archive contains generated objects for headers, questions, and dispatch, plus the neutral adapter.
The dispatcher includes its own private copy of the Pulse table lookup.
The archive tests require the adapter to reference the extracted dispatcher.
The header bundle contains the shared Pulse helper to avoid a dependency cycle between generated objects.
Hashes detect accidental changes, not malicious provenance.

Tests cover exact output, source and tail preservation, all flag bytes, name limits, malformed input, capacity failures, and invalid descriptors.
The stable gate compares Pulse results with the extracted stable worker.
It checks callback offsets, lengths, invocation counts, and actual validator rejection.
Header tests additionally check nonzero IDs, exact header masks, and zero validator calls.
Dispatch tests cover each mode byte across all six phases, every parser code, duplicate IDs, and invalid descriptors.

The fifth lane tests runtime selection and response handoff.
End-to-end asynchronous lifetime proofs remain open.

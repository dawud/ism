# Pulse worker runtime integration

DR-0034 through DR-0037 define this opt-in lane.
DR-0055 strengthens the Low* contracts without changing their caller requirements.
The default runtime selects these worker operations with guarded ingress.

## Ready stream contract

The stable dispatcher and all six stable shell helpers use the first matching ID in the active table.
If the ID is absent or the first match is outside `Processing`, the worker writes nothing.
A later match cannot change this result. The shell helpers return zero on rejection.

The `ProcessingReady` event prepares a 12-byte FORMERR header if the request length and response capacity are both at least 12 bytes.
The event returns unit. Its contract specifies the same bytes and unchanged tail as the helper that returns the length.
The empty NOERROR helper uses its own header model.
The question selector specifies the possible lengths and preserves the response on a zero result.
Its exact bytes depend on separate request and response storage and the validator decision.

DR-0056 puts lookup, the phase test, and builder selection in [the extracted dispatcher](../migration/DNS.Migration.PulseWorkerReady.fst).
Pulse uses the same result model for the three builders. The proof requires separate arrays.
It preserves the table, contexts, and request. The result depends on the validator and parser decisions.
The proof clients cover a miss, an earlier duplicate outside `Processing`, a successful second slot, and an unavailable parser.
The negative test requires Pulse to reject a parser that changes the request.

## Selection and build

First run `make candidate-check` in the pinned candidate image.
Then run `make pulse-worker-integration-check` in the Low* image.
Use the same `CANDIDATE_LANE` value for both commands if you override it.

The fifth lane enables `ISM_USE_PULSE_WORKER` with all four earlier Pulse selections.
The worker flag requires the send flag, which requires stream, table, and response selection.
All translation units that share shell records must use the same flags.
The worker flag selects independent shell records with a distinct phase layout and tags 16 through 21.
The Low* build and the first four mixed builds retain the generated types through aliases.
These shell layouts are not interchangeable.
The worker requires ABI version 3. The other four interfaces retain their versions.

Outputs use `dist/pulse-worker-integration-v2026.09.13/` and the matching `obj/` directory.
The gate checks all five archives and their manifests.
Only neutral headers and candidate C archives cross the toolchain boundary.
Stable compilation supplies the actual EverParse bridge.

All six minimal-response entry points select the adapter:

- `ism_shell_process_ready_stream_validated_minimal_response`
- `ism_shell_dispatch_ready_stream_validated_minimal_response`
- `ism_shell_process_ready_stream`
- `ism_shell_dispatch_ready_stream`
- `ism_shell_process_ready_stream_empty_response`
- `ism_shell_dispatch_ready_stream_empty_response`

The queue retains its existing transport call.
The transport retains its dispatch, framing, preparation, and send sequence.
Synchronous preparation now selects Pulse and does not reserve a send.
The existing send adapter alone starts the reservation and advances notification identity.
The header-only helpers select the Pulse FORMERR and empty-NOERROR builders.
They echo the request ID without invoking EverParse.
The runtime transport still uses the question selector and its zero-ID rule.
DR-0057 tests the Pulse event union separately. The runtime still dispatches through the six helpers.
DR-0058 verifies the full worker separately. It adds no full worker C entry point.
The remaining parser buffers, cache, and legacy compatibility still need review.

## Independent runtime build

The worker integration gate also invokes `make pulse-worker-runtime-check`.
This target requires current candidate manifests and the actual pinned EverParse generator.
It does not require stable extraction.
Its compiler include paths exclude legacy shell headers and KaRaMeL headers.
Its binaries exclude legacy shell, protocol, security, and compatibility objects.
Compiler dependency files and linked symbols enforce this separation before execution.

The target runs shell regressions, send failures and replay, worker queue tests, callback tests, and a live MsQuic exchange.
Its outputs use `dist/pulse-worker-runtime-v2026.09.13/` and the matching `obj/` directory.
The earlier mixed gate remains available for generated-boundary tests and baseline comparisons.

The comparison bridge calls the independently compiled Low* shell.
It copies fields and message bytes between distinct records and maps table pointers by physical slot.
It requires valid embedded storage and separate response buffers.
It does not replace a production algorithm or prove equivalence for arbitrary aliases.

## Storage and state mapping

The trusted `shell/pulse_worker_adapter.c` checks numeric ranges, connection alignment, retirement, and pending sends before lookup.
It requires the entire connection and declared response range to be separate.
The shell adapter makes a snapshot of all four slots and their order.
The [shared decoder](../migration/c/pulse_table_decode.h) rejects duplicate slots, invalid phase representations, short buffers, and overlapping ranges.
The neutral worker adapter also rejects a destination that overlaps the table or any message buffer.
Pulse reads the selected context and calls a builder only for `Processing`.

The selected context must retain its embedded message pointer.
The logical request length must fit the 65535-byte message buffer.
The dispatcher obtains the request length from the phase. It preserves connection metadata and message bytes.
The dispatcher allocates no heap storage and retains no pointer.
The [optional parser](PULSE_PARSER_RESOURCES.md#live-msquic-loopback) reserves its own workspace during the callback.

Direct callers must supply live storage, truthful capacities, and exclusive access.
They must serialize worker calls with receive, reset, send, and completion.
Numeric checks do not establish pointer provenance, actual allocation size, or Pulse ownership.

## Pending sends and response handoff

The worker adapter rejects every pending send, including requests for unrelated stream IDs.
This protects the full borrowed send allocation.
The public send descriptor exposes its length but not its allocation capacity.
A range check against descriptor length alone would leave the unused tail unprotected.

This restriction narrows the direct shell-call domain compared with the earlier send lane.
It applies to all six response entry points, including the header-only helpers.
The header helpers also reject aliases into the connection that their stable counterparts can accept.
It is not a claim of equivalence for arbitrary calls during a pending send.
The transport already rejects response preparation while a send remains in flight.
Thus, the new guard preserves the supported runtime sequence.
The earlier four lanes retain their existing behavior.

After worker return, the existing response adapter adds the DoQ prefix.
The existing send adapter captures the original identity and protects the send buffer.
Matching completion or drop releases that buffer and closes the reserved stream.
Queued ready events do not establish a general scheduling or fairness guarantee.
Truthful release, callback routing, serialization, and namespace draining remain external obligations.
See [the send integration review](PULSE_SEND_INTEGRATION.md).

## Checks and limits

Tests on compiled objects require a table snapshot, the neutral dispatcher, the extracted dispatcher, the queue handoff, and the actual EverParse dependency.
The shell adapter cannot call table lookup or a single-buffer builder directly.
The differential tests require one dispatch for a valid snapshot, even on a miss or an inactive phase.
Compiled-object checks reject all six legacy worker helpers and both remaining legacy shell helpers.
The response adapter must call the neutral descriptor API in this lane.
The earlier four lanes retain their previous selection.
Differential tests compare all six response entry points with an independent baseline shell.
These comparisons use separate storage and no pending send.
They check exact bytes, untouched tails, source preservation, phases, missing IDs, duplicate IDs, and compaction.

Adapter tests check invalid tables, capacities, aliases, ABI mismatch, retirement, and pending sends.
Queued runtime tests cover fragmented input, FIN, FORMERR, question echo, capacity failure, submission failure, reset, replay, and completion/drop.
They also reject writes into the pending send buffer and its unused tail.
After matching completion, they check that all four header helpers can prepare responses for another ready stream.
The lane retains all earlier differential tests and C/MsQuic gates, including live loopback.

The shell adapter, neutral adapter, and EverParse bridge remain trusted C.
No new F* admission, assumption, or ownership axiom supports this integration.
Tests do not prove C-to-Pulse ownership correspondence, external-validator equivalence, asynchronous lifetime safety, or full DNS semantics.
The [M4 review](PULSE_MIGRATION_INVENTORY.md#isolated-candidate-and-runtime) selects guarded ingress with the minimal worker. M5 covers stable promotion.

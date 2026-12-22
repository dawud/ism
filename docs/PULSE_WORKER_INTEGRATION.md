# Pulse worker runtime integration

DR-0034 through DR-0037 define this opt-in lane.
Stable defaults and toolchain pins remain unchanged. DR-0055 strengthens the stable contracts without changing their caller requirements.

## Ready stream contract

The stable dispatcher and all six stable shell helpers use the first matching ID in the active table.
If the ID is absent or the first match is outside `Processing`, the worker writes nothing.
A later match cannot change this result. The shell helpers return zero on rejection.

The `ProcessingReady` event prepares a 12-byte FORMERR header if the request length and response capacity are both at least 12 bytes.
The event returns unit. Its contract specifies the same bytes and unchanged tail as the helper that returns the length.
The empty NOERROR helper uses its own header model.
The question selector specifies the possible lengths and preserves the response on a zero result.
Its exact bytes depend on separate request and response storage and the validator decision.

The Pulse proof client applies the same model to the three builders with separate arrays.
It also uses the Pulse table to prove rejection when the first matching ID has another phase.
The runtime still uses C to inspect the phase and select the request storage.
The proof does not cover that mapping, the optional parser hook, or the timing of callbacks.

## Selection and build

First run `make candidate-check` in the pinned candidate image.
Then run `make pulse-worker-integration-check` in the stable image.
Use the same `CANDIDATE_LANE` value for both commands if you override it.

The fifth lane enables `ISM_USE_PULSE_WORKER` with all four earlier Pulse selections.
The worker flag requires the send flag, which requires stream, table, and response selection.
All translation units that share shell records must use the same flags.
The worker flag selects independent shell records with a distinct phase layout and tags 16 through 21.
The default and earlier four lanes retain their generated types through aliases.
These shell layouts are not interchangeable.
The five neutral Pulse ABIs remain unchanged.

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
Full-worker, rich scheduler, parser-buffer, cache, and legacy compatibility ports remain open.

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

The baseline comparison bridge calls the independently compiled default shell.
It copies fields and message bytes between distinct records and maps table pointers by physical slot.
It requires valid embedded storage and separate response buffers.
It does not replace a production algorithm or prove equivalence for arbitrary aliases.

## Storage and state mapping

The trusted `shell/pulse_worker_adapter.c` checks numeric ranges, connection alignment, retirement, and pending sends before lookup.
It requires the entire connection and declared response range to be separate.
The table adapter checks the bounded table and uses generated first-match lookup.
The worker adapter accepts only a matching active embedded context in `Processing`.

The selected context must retain its embedded message pointer.
The logical request length must fit the 65535-byte message buffer.
The worker receives that full storage capacity, the logical request length, and the declared response capacity.
It preserves connection metadata and message bytes.
It neither allocates storage nor retains a pointer.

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

Compiled-object checks require the worker ABI, generated table lookup, queue handoff, and actual EverParse dependency.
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
M4 and M5 remain open.

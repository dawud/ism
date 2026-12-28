# Guarded Pulse ingress runtime integration

DR-0043 adds a seventh opt-in lane through `pulse-guarded-ingress-integration-check`.
The lane extends combined ingress with `ISM_USE_PULSE_GUARDED_INGRESS=1`.
It requires the existing worker, send, response, table, stream, and combined-ingress selections.

## Selected path

Idle connections retain the combined ingress adapter.
While a send is pending, shell data, FIN, and combined-fragment dispatch use `ism_pulse_shell_send_ingress`.
The adapter selects `ism_pulse_send_ingress` after checking live/session correspondence and input separation.
The send session selects the first active context for the fragment ID.
Successful ingress updates that persistent context and returns its phase.
The shell copies only that phase into the corresponding live context.

The runtime retains synchronous fragment queue dispatch and FIN ordering from the combined lane.
The shell rejects reserved IDs before opening a stream or calling ingress.
The existing guarded table operations handle unrelated open/close and reservation compaction.
Worker response creation remains deferred while another response is pending.
Matching completion preserves unrelated ingress updates and removes the original reserved context.

## State correspondence

The new lane requires matching phases for every active context.
It also checks table count, capacity, order, active IDs, message pointers, and capacities.
The six earlier lanes retain their existing correspondence rules.
Inactive shell slots can differ from inactive session metadata after reset.
An open operation initializes the selected slot in both representations.

The adapter rejects an active mismatch without repairing or overwriting either representation.
Direct external mutation of an active context violates this contract.
A mismatch can also block completion until the caller restores valid state.
These checks remain trusted C and do not prove a memory relation between the two representations.

## Input storage

Send ABI version 3 adds `ism_pulse_send_check_input`.
It checks the full proposed input range against session metadata, control storage, all message arrays, and the full pending response.
The check reads metadata without accessing input bytes.
It returns ACCEPTED for a valid separate range, REJECTED for an idle session, and INVALID for an invalid descriptor.
It establishes no ownership resource.

The runtime calls this check before copying nonempty receive data into reusable input storage.
The shell also checks input before opening a stream for pending ingress.
The existing source, runtime, adapter, queue, response, and send-buffer checks still apply.
Thus an input pointer into opaque session storage rejects before `memcpy`.
Zero-length fragments use the existing local empty-input treatment and perform no receive copy.

## Compatibility and failure

Raw combined ingress can advance an inconsistent body state when its current count equals its expected count.
The runtime continues to reject an empty FIN for that state.
DR-0053 requires ingress ABI version 2 and send ABI version 3.
The shell requires both versions before it copies pending input or calls guarded ingress.
It uses the shared F* guard for empty FIN. After guarded ingress succeeds, the shell returns the code for the updated phase.
When the guard rejects an empty FIN during a pending send, the shell returns code 3 before it calls guarded ingress.
Both phase copies and all bytes stay unchanged.
The idle path retains the earlier transition to Done.
This is an explicit state difference for inconsistent inputs, while the error result and byte effects agree.
No full phase-equivalence claim covers that case.

The MsQuic callback reports a protocol error and requests connection shutdown after rejected ingress.
Protocol rejection from accepted ABI execution can still copy the bounded prefix and return Done.
Invalid input descriptors, reserved IDs, and state mismatches reject before ingress.
Later callbacks still require the original session and notification identity.

## Checks and trust

The compiled selection check requires the guarded shell adapter, neutral ingress ABI, and input check.
It rejects direct runtime calls to the generated guarded entry point.
The independent runtime requires both the idle combined wrapper and the guarded send wrapper.
It excludes legacy generated shell dependencies and retains the actual EverParse validator.

The dedicated test observes real ABI calls with linker wrappers.
It uses a fake send callback and injects ABI-version and input-check failures.
It checks fragmented input, deferred responses, completion/drop, replay, compaction, reopen, descriptor rejection, and phase mismatches.
It compares phase and message bytes with standalone combined ingress on separate storage.
Its 133 comparisons include the inconsistent empty FIN case and rejection of ingress ABI version 1 during a pending send.
The earlier callback fixture also observes guarded ingress in this lane.

CI requires all seven lanes, including differential, callback, dependency, and live MsQuic checks.
Tests do not prove C ownership, callback synchronization, authentication, allocation liveness, or transport quiescence.
The proof covers the model code and guard. C still selects the guard and converts the phase records.
The adapters, descriptor validation, truthful capacities, and external callback obligations remain trusted.
DR-0053 strengthens the F* contracts without new admissions or assumptions.

## Commands

Run `make candidate-check` in the pinned candidate image first.
Use the same `CANDIDATE_LANE` value for both images.
Run either command in the pinned Low* image on the same checkout.

```bash
make pulse-guarded-ingress-integration-check
make pulse-guarded-ingress-runtime-check
```

The integration command includes the independent runtime tests.
The runtime command omits baseline comparisons.
Outputs use `dist/pulse-guarded-ingress-integration-v2026.09.13/` and `dist/pulse-guarded-ingress-runtime-v2026.09.13/`, with matching `obj/` directories.
Use `pulse-ingress-integration-check` to select the earlier combined path.
[M5](PULSE_MIGRATION_INVENTORY.md#m5-promotion) selects guarded ingress and the minimal worker for the default build.
Run `make check` in the default image to test the independent runtime.

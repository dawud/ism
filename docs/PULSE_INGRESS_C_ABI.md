# Standalone combined Pulse ingress ABI

DR-0039 adds C extraction for the combined fragment/FIN wrapper from DR-0038.
This standalone archive also supports the sixth runtime lane from DR-0040.
The five earlier lanes still use separate data and FIN calls.
See [the integration review](PULSE_INGRESS_INTEGRATION.md) for the selected runtime path.

## Interface and representation

DR-0053 requires ingress ABI version 2. The header `migration/c/ism_pulse_ingress.h` declares `ism_pulse_ingress_fragment`.
The function accepts a neutral phase, context ID, fragment ID, message array, input array, capacities, fragment length, and FIN.
It returns the neutral phase and shell result code by value.
It reuses the phase and result records from stream ABI version 1.
The Pulse wrapper `dispatch_authenticated_stream_fragment` returns the shared model code for the updated phase.

Version 2 adds two functions that read a neutral phase by value.

- `ism_pulse_ingress_phase_code` returns the shell code. A decoding failure returns code 3.
- `ism_pulse_ingress_reject_empty_fin` returns 1 for a body phase with equal counters or a decoding failure. Otherwise it returns 0.

The shell applies the guard only to empty FIN. The raw fragment function still processes data first.
Rebuild the combined and guarded lanes with the version 2 archive.

The reviewed target is native Linux x86_64.
Capacities use `size_t`, IDs use `uint64_t`, and fragment length uses `uint32_t`.
FIN uses `uint8_t` and must equal zero or one.
Static assertions check the neutral record layouts and address widths.
Generated enum values differ between toolchains.
The adapter maps named constructors and never casts generated records.

## Ownership and rejection

The caller must supply live arrays with truthful capacities and exclusive access for the complete synchronous call.
The message array must contain at least 65535 bytes, including for an empty FIN.
Nonempty input must have sufficient capacity.
The complete declared message and input ranges must be separate.
The local context is separate from both arrays.

A zero-length fragment ignores the input descriptor and substitutes a local empty array.
It does not read or write the caller's input.
The adapter retains no pointer and allocates no heap storage.
It returns the new phase without changing a caller-owned context record.

The adapter rejects these descriptors before it calls Pulse:

- Different context and fragment IDs.
- FIN values other than zero or one.
- Unknown phase tags or expected lengths above 65535.
- Insufficient message capacity or fragment length beyond input capacity.
- Null message pointers, null nonempty input, or address-range overflow.
- Overlap between the complete declared arrays for nonempty input.

Descriptor rejection returns canonical Done/code 3 without changing either array.
These checks use the supported flat-address representation.
They do not prove allocation provenance, liveness, authentication, or synchronization.

Protocol rejection differs from descriptor rejection.
The generated wrapper processes data first and then applies optional FIN.
Rejected data can still copy the bounded prefix specified by the shared model.
FIN reads the message after that copy, including the DNS transaction ID.
The complete input and message bytes outside the copy plan remain unchanged under the proof preconditions.

Representable invalid phases retain the existing behavior.
For example, empty FIN on `AwaitingFin 0` with zero ID bytes yields `Processing 0`.
The adapter does not impose a new blanket phase-validity rule.

## Extraction and trusted code

Checked extraction selects the wrapper, stream implementation, shared stream model, and pinned Pulse library helper.
Proof clients and `fragment_result` do not enter C.
F* warning 250 and KaRaMeL warnings 2, 4, and 15 are fatal.
The build permits neither lax extraction nor disabled cross-module inlining.

The generated bundle uses native integers, local records, pointers, and one bounded copy loop.
Each copy writes at most 65535 bytes.
The wrapper calls data before optional FIN.
It links no allocator, ghost evaluator, or replacement Pulse runtime primitive.
This review is not a throughput measurement or a whole-server resource bound.

`ism_pulse_ingress.c` remains a trusted, unverified adapter.
Its descriptor checks and field conversions do not prove correspondence between C pointers and Pulse ownership.
This task adds no F* admission, assumption, or transport authentication token.
The existing TLS, callback serialization, and asynchronous lifetime obligations remain external.

## Tests and artifact checks

`candidate-ingress-c-smoke` requires the existing positive and expected-failure proof clients.
It builds separate direct-generated and neutral-header test binaries.
The direct test compares the actual generated wrapper with the neutral interface.
The neutral test needs no generated header.

`pulse-ingress-differential-check` runs with the stable toolchain after stable verification and extraction.
Its test-only translation unit includes the generated stable bundle to access the actual private combined wrapper.
It does not rewrite the stable algorithm.
The stable comparison links the EverParse error callback. It excludes the parser arithmetic helpers.
The candidate archive contains neither the stable wrapper nor the error callback.
Only the neutral header and candidate archive cross the toolchain boundary.
No candidate generated header or checked module enters the stable compilation.

The tests cover split prefixes, combined and empty FIN, copied DNS IDs, malformed lengths, excess input, terminal phases, and maximum-size messages.
They compare full message arrays, untouched tails, guard bytes, complete input, and returned phases.
The direct and stable tests also check context ID and message-pointer preservation.
Invalid descriptors never reach either oracle.
The comparison domain excludes aliases permitted by the older contract but forbidden by Pulse.

The manifest checks source/product hashes, locked tool provenance, the C target, archive members, exports, and unresolved symbols.
It rejects stale artifacts, missing wrapper exports, and unexpected runtime dependencies.
It detects accidental drift, not malicious artifacts or a compromised manifest generator.
CI requires the candidate tests and the separate stable comparison.

## Commands

Run these commands in the pinned candidate image:

```bash
make candidate-ingress-c-smoke
make candidate-check
```

Run this command in the pinned stable image on the same checkout:

```bash
make pulse-ingress-differential-check
```

Candidate files use `dist/<candidate-lane>/pulse-ingress/`.
Stable comparison files use `dist/pulse-ingress-differential-v2026.09.13/`.
The toolchain pins remain unchanged.
The [M4 review](PULSE_MIGRATION_INVENTORY.md#isolated-candidate-and-runtime) selects guarded ingress with the minimal worker. M5 covers stable promotion.

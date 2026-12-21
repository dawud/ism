# Combined Pulse ingress runtime integration

DR-0040 adds a sixth opt-in lane through `pulse-ingress-integration-check`.
It extends the worker lane with `ISM_USE_PULSE_INGRESS=1`.
The default lane still uses Low*. The first five Pulse lanes use separate data and FIN calls. The toolchain pins remain unchanged.

## Selected path

The MsQuic callback copies each nonempty receive buffer into runtime-owned input storage.
It marks only the final nonempty buffer with the callback's FIN flag.
Trailing empty buffers do not consume FIN.
A FIN callback without data uses an empty combined fragment.
The separate peer-shutdown notification uses the same empty-fragment path.

The queue stores the fragment length, full input capacity, and FIN flag.
The runtime requires an empty queue before each copy and dispatches the new event synchronously.
The shell opens or finds the stream through the existing guarded table operations.
The adapter maps phase fields and calls `ism_pulse_ingress_fragment`.
That ABI calls the extracted combined wrapper.

The selected shell data and FIN entry points also use the combined adapter.
The phase-conversion helper remains shared with the table adapter.
The new lane links the ingress archive instead of the separate stream archive.
DR-0053 gives both archives the same F* rule for shell result codes.

## Ownership and pending sends

The caller still supplies live storage, truthful capacities, valid object layouts, and serialized callbacks.
Pointer comparisons do not prove these obligations.
The runtime checks receive storage before copying bytes.

For nonempty input, the complete reusable input array must be separate from:

- The current callback source range.
- The runtime record and adapter, including all embedded stream storage.
- The queue record and event storage.
- The complete response and send arrays.

These checks protect the full send allocation, including unused tail bytes.
They apply before `memcpy`, including when another stream has a pending send.
A full or nonempty queue rejects the receive before copying.
A receive for the reserved stream also rejects before copying.

The combined queue event rejects input that overlaps the adapter, response array, or send array.
The shell rejects input that overlaps the connection before opening a stream.
Direct shell callers must still supply exclusive input that is separate from all other borrowed storage.
The shell cannot infer every external borrow from raw pointers.

Unrelated streams can accumulate data and reach Processing while a send is pending.
Their responses remain deferred until the caller services them after completion.
The existing generation, notification, replay, and teardown rules remain unchanged.

## FIN and rejection behavior

The combined wrapper processes data before optional FIN.
Protocol rejection can still copy a bounded prefix.
An invalid later receive buffer does not roll back earlier fragments.

The runtime records FIN only after successful event dispatch.
Duplicate FIN notifications then return success without reopening the stream or repeating the response.
Nonempty data after FIN rejects.
As before, a failed response submission can still follow an accepted FIN.
The existing send path handles that submission failure and releases its reservation.

One compatibility check is necessary for an inconsistent body state.
Separate FIN rejects ReadingMessage even when its current count equals its expected count.
The raw combined wrapper first processes empty data, which can advance that state.
The C adapter calls the guard from ingress ABI version 2 before an empty FIN.
If the counters are equal, the idle adapter sets Done and returns code 3.
The shared model proves agreement with separate FIN for every representable phase and both DNS ID bytes.
The guard never rejects a valid phase. Pulse proves that empty FIN preserves all message bytes.
The C adapter still controls when to apply the guard and how to store the phase. See DR-0053.

## Required checks

The candidate gate retains the combined proof clients and standalone C tests.
The integration gate checks artifact manifests and actual compiled references.
It requires the combined shell adapter, neutral ABI, runtime enqueue function, and queue dispatcher.
It rejects references to the separate stream data/FIN ABI in those selected objects.

The independent runtime gate compiles without legacy generated shell headers or compatibility stubs.
It checks dependency files and linked symbols.
It requires the extracted combined wrapper and rejects the separate stream implementation.
The actual EverParse validator remains linked.

The dedicated runtime test observes the real ingress ABI through test-only linker wrappers.
It uses a fake MsQuic API to check fragment ordering, input preservation, duplicate FIN, protocol errors, submission failure, and completion replay.
It also checks queue limits, ABI mismatch, storage overlap, pending sends, and the inconsistent-state compatibility rule.
The wrappers do not replace the production ingress algorithm.

The integration gate retains baseline state/byte comparisons and the existing C and MsQuic smoke gates.
The independent build also runs a live loopback exchange with test-only credentials.
CI requires all seven lanes.
These tests do not prove callback synchronization, authentication, or complete C-to-Pulse ownership correspondence.

## Commands

DR-0043 adds a seventh lane that routes pending ingress through the send session.
The existing sixth lane retains the behavior described above.
The new lane checks opaque session storage before receive copies and checks all active phases.
Its pending empty-FIN guard preserves both phase copies on inconsistent input.
The earlier path changes that invalid phase to Done.
Both paths return error code 3 without changing bytes.

See [the guarded ingress integration review](PULSE_GUARDED_INGRESS_INTEGRATION.md) for the exact scope and required gates.

Run `make candidate-check` in the pinned candidate image first.
Run these commands in the pinned stable image on the same checkout:

```bash
make pulse-ingress-integration-check
make pulse-ingress-runtime-check
```

The second command runs the independent runtime checks without repeating the baseline comparisons.
Outputs use `dist/pulse-ingress-integration-v2026.09.13/` and `dist/pulse-ingress-runtime-v2026.09.13/`, with matching `obj/` directories.
Use an earlier lane to restore separate data and FIN calls.
Remaining imperative ports and M5 toolchain promotion remain open.

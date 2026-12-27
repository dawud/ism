# Verified DNS-over-QUIC Server in F*

This project uses F*, Low*, Pulse, and EverParse to verify parts of a DNS server. MsQuic and its TLS provider handle transport security.

## Documentation

- **[Architecture](docs/ARCHITECTURE.md)**: Runtime flow, verified components, and trust boundaries.
- **[Implementation Plan](docs/PLAN.md)**: High-level strategy and RFC roadmap.
- **[Threat Model](docs/THREAT_MODEL.md)**: STRIDE analysis and Post-Quantum assessment.
- **[Development Roadmap](docs/TODO.md)**: Active task tracking and progress.
- **[Proof-audit actions](docs/PROOF_AUDIT_ACTIONS.md)**: Implemented repairs, verification evidence, and open proof gates.

## Key Features

- **Verified components:** Sequential Low* memory-safety obligations and selected functional contracts, under explicit caller assumptions.
- **DoQ prototype:** Length/FIN framing and a minimal question-echo responder, with trusted MsQuic transport and TLS.
- **DNS models:** Bounded parsing, checked serialization, authoritative lookup and cache scaffolds; not complete RFC semantics.
- **Explicit limits:** No end-to-end server correctness, race-freedom, constant-time, or local cryptographic proof. See the [trusted-boundary inventory](docs/THREAT_MODEL.md).

## Project Structure

- `src/protocol`: DNS wire format and protocol definitions.
- `src/security` contains the session context type. See the [security model retirement](docs/PULSE_MIGRATION_INVENTORY.md#retired-security-models) for the removed interfaces.
- `src/transport`: QUIC stream mapping and framing.
- `src/logic`: Core DNS lookup logic (Authoritative & Recursive).
- `src/concurrency` contains sequential workers, the cache, and the shell boundary. Only the stable cache imports `Steel.Memory`.
- `spec`: Trusted local compatibility and external-library interfaces.
- `shell`: C adapters and executable smoke tests; F* regressions live with the sources.

## Building & Running
The project uses F* for verification and KaRaMel for extraction to C.

### Toolchain Version Policy
This repository is currently pinned to F* `v2026.03.24`, the last project
baseline before the removal of the old Low* sublanguage in F* `v2026.04.17`.
The accepted [migration plan](docs/PLAN.md#cross-cutting-pulse-migration-and-toolchain-update)
ports imperative code and proofs to Pulse, keeps KaRaMeL C extraction and the
C/MsQuic shell, and promotes a newer pinned toolchain only after verification
and integration gates pass. Rust extraction remains a separate experiment.

Routine development should use the pinned container image. Upgrading the main
toolchain past `v2026.03.24` is a migration task, not a routine dependency
refresh.

Stable KaRaMeL is pinned to `11bb8e1ac2f720fb7144b9b768c7251526caa149`.
Base-image and transitive package inputs are not fully locked, so this is not
a claim of fully reproducible builds.

The pinned candidate lane uses `Containerfile.candidate` and [the toolchain lock](migration/toolchain.lock).
It pins F* `v2026.09.13`, bundled KaRaMeL, and Z3 4.13.3.
Its blocking CI job checks shared models, real Pulse ports, proof regressions, and both original pilots.
The C tests cover ingress, tables, response framing, send ownership, the minimal worker, the scheduler, and the value pilot.
The stable `ProcessingReady` event and six worker helpers use the first active stream with the requested ID.
The opt-in worker passes a table snapshot to Pulse. Pulse finds the first match, tests its phase, and selects the response builder.
The [worker review](docs/PULSE_WORKER_INTEGRATION.md#ready-stream-contract) describes the byte guarantees and the remaining C responsibilities.

The candidate checks a combined data/FIN wrapper through `candidate-ingress-verify`.
DR-0039 adds standalone C extraction and a neutral interface.
DR-0040 selects that interface in a sixth opt-in runtime lane.
See [the ingress ABI review](docs/PULSE_INGRESS_C_ABI.md) for ownership requirements and test scope.
See [the ingress integration review](docs/PULSE_INGRESS_INTEGRATION.md) for ownership requirements and test scope.

DR-0041 adds guarded ingress while a send is pending.
The proof preserves the pending response, reserved context, send identity, and exact fragment effects.
DR-0042 adds checked extraction and send ABI version 2 for this operation.
DR-0043 selects guarded ingress in a seventh opt-in lane.
Send ABI version 3 adds an input check before receive copies.
DR-0053 moves shell result codes and the empty FIN guard into the shared F* model.
The combined and guarded lanes require [ingress ABI version 2](docs/PULSE_INGRESS_C_ABI.md).
The C adapters and live/session mapping remain trusted.
See [the guarded ingress integration review](docs/PULSE_GUARDED_INGRESS_INTEGRATION.md) for the pending-state compatibility exception.

The stable CI job tests seven opt-in lanes with differential, audit, callback, and live MsQuic tests.
They select ingress, then table operations, response framing, send ownership, and all minimal-response worker helpers.
The sixth lane adds combined data/FIN dispatch while retaining the worker lane's other features.
The seventh lane routes pending ingress through the send session and checks all active phases.
These mixed C lanes leave the default Low* implementation and toolchain pins unchanged.
See the [stream ABI](docs/PULSE_C_ABI.md), [table ABI](docs/PULSE_TABLE_C_ABI.md), and [response ABI](docs/PULSE_RESPONSE_C_ABI.md).
The [send ABI](docs/PULSE_SEND_C_ABI.md), [send integration review](docs/PULSE_SEND_INTEGRATION.md), and [contract inventory](docs/PULSE_MIGRATION_INVENTORY.md) state the send scope.

The separate `Containerfile.migration` remains an optional latest-release/Rust
exploration lane; neither replaces the stable development lane.

### Using Podman/Docker (Recommended)
The development toolchain is provided by the local container image
`localhost/verified-dns-server:latest`. Mount this repository at `/workspace`;
the image's default command runs `make verify`.

```bash
# Run formal verification with the prebuilt local image
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:latest
```

If the local image is missing, build it from the checked-in `Containerfile`:

```bash
podman build -t localhost/verified-dns-server:latest -f Containerfile .
```

Run the pinned candidate tests for M1 through M4.

```bash
podman build -t localhost/verified-dns-server:pulse-candidate -f Containerfile.candidate .

podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:pulse-candidate
```

The default command is `make candidate-check`.
It checks tool identities, the source inventory, shared models, Pulse implementations, proof clients, and both pilots.
It extracts the stream, combined ingress, table, response, send, minimal worker, scheduler, and value pilot to C.
It compiles and runs their smoke tests.
It records checked C archives and source/product manifests for the mixed gates.
The minimal worker has strict C extraction and a standalone neutral ABI.
The [full worker](docs/PULSE_MIGRATION_INVENTORY.md#full-worker-proofs) uses the zone model and serializer.
Both compilers verify its buffer contracts. The runtime still uses the minimal worker.
Both compilers also verify the [sequential cache](docs/PULSE_MIGRATION_INVENTORY.md#sequential-cache-proofs).
The cache uses the first slot of the first active shard. The C build excludes the cache.
The [M4 inventory review](docs/PULSE_MIGRATION_INVENTORY.md#m4-inventory-review) lists the remaining stable files and full worker extraction limits.

To reproduce the [isolated build](docs/PULSE_MIGRATION_INVENTORY.md#isolated-candidate-and-runtime), use the same checkout for both commands.

1. Run `make candidate-isolated-check` in the candidate image.
2. Run `make FSTAR_HOME=/missing KRML_HOME=/missing pulse-guarded-ingress-runtime-check` in the stable image.

The first command builds the Pulse archives from a clean directory with only the candidate F* sources.
The manifests still record hashes for the stable comparisons.
The second command tests guarded ingress, the minimal worker, and live MsQuic with those archives.
EverParse uses its own pinned tools. The stable build remains the default.

The response and send APIs have ownership proofs, standalone C/ABI checks, and separate opt-in runtime lanes.
The send API permits unrelated guarded table operations while protecting the pending response and reserved context.
Sealed generations reject same-session replay, including same-ID reuse, and never wrap.
The send-enabled lane retains those identities through callbacks and queues.
Truthful release, routing, serialization, and namespace draining remain external obligations.
See the [send integration review](docs/PULSE_SEND_INTEGRATION.md).

The minimal-worker proof slice covers FORMERR and empty-NOERROR construction against a shared byte model.
The stable and Pulse builders prove exact headers, result lengths, destination tails, and no-write rejection.
Pulse requires separate owned arrays and preserves the source.
The stable builders retain their existing aliasing domain.
The fifth opt-in lane selects the Pulse question worker and header-only helpers through a reviewed C adapter.
Worker ABI version 3 adds `ism_pulse_worker_dispatch`. It retains the header functions from version 2.
FORMERR and empty NOERROR echo the request ID without invoking EverParse.
The parser callback supplies a decision. Pulse applies the response policy, including rejection without writes when resources are unavailable.

The question-worker proof slice adds exact question echo and conditional response selection.
Both implementations use a shared model for the bounded name scan and response bytes.
The stable copy contract retains overlapping buffers.
Its exact-copy and source-preservation guarantees require disjoint buffers.
Pulse requires separate owned arrays.

The Pulse selector takes a source-preserving validator callback with an explicit question window.
Proof clients supply fixed results without claiming DNS validity.
The stable bridge gate links the actual EverParse validator and compares the Pulse worker with the stable worker.
Validator semantics and runtime-validator equivalence remain open.
See [the worker ABI contract](docs/PULSE_WORKER_C_ABI.md).
See [worker contract correspondence](docs/PULSE_MIGRATION_INVENTORY.md#m4-minimal-worker-contract-correspondence).

The candidate gate does not invoke Rust or tolerate failed candidate checks. Artifacts and
provenance are isolated under `obj/candidate-v2026.09.13/` and
`dist/candidate-v2026.09.13/`; stable output paths remain unchanged. Use the
shared SELinux label `:z` when running multiple lanes on the same checkout.

Run the standalone worker bridge gate in the pinned stable image:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:latest make pulse-worker-everparse-check
```

Run the standalone parser comparison with both pinned images and the same checkout.
The stable command also checks the bounded workspace against the stable parser and tests recovery after allocation failure.
On the reviewed x86-64 Linux build, 2 MiB covers accepted packets through the 65,535-byte input limit.
A smaller workspace can return `ISM_PARSER_EXHAUSTED`. See [workspace coverage](docs/PULSE_PARSER_RESOURCES.md#workspace-coverage-on-x86-64-linux).

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:pulse-candidate make candidate-parser-extract
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:latest make pulse-parser-everparse-check
```

Use the same images for the parser stack checks on x86-64 Linux. See [the parser resource contract](docs/PULSE_PARSER_RESOURCES.md).

1. Run `make candidate-parser-stack-frames` in the candidate image.
2. Run `make pulse-parser-release-check` in the stable image.
3. For the optional assessment at `-O1`, run `make pulse-parser-stack-assess` in the stable image.

The release check uses the Pulse runtime compiler flags at `-O2`, the shared shell hook, and the reviewed glibc build.
A different library build requires a new review of stack use during recovery.

To check the Pulse parser in the live MsQuic loopback server, use the same checkout for both commands.

1. Run `make candidate-parser-stack-frames candidate-check` in the candidate image.
2. Run `make pulse-parser-runtime-check` in the stable image.

This optional check links the measured parser into the guarded ingress path.
It checks the library builds and the available stack on the server thread.
The worker still sends minimal responses. See [the loopback limits and results](docs/PULSE_PARSER_RESOURCES.md#live-msquic-loopback).

Run the standalone ingress comparison in the pinned stable image:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:latest make pulse-ingress-differential-check
```

Then run the integrated lane in the **stable** image, on the same checkout:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:latest make pulse-integration-check
```

This runs stable extraction (including verification and EverParse), checks the
candidate archive manifest, compiles the narrow C adapter, and selects Pulse
for actual shell receive/FIN calls. It compares the implementations and runs
the existing C and all MsQuic smoke gates. Integrated binaries/objects are under
`dist/pulse-integration-v2026.09.13/` and `obj/pulse-integration-v2026.09.13/`.
No candidate generated headers, checked files or `.krml` inputs are consumed by
the stable compiler. Re-run `candidate-check` after changing its sources or build
recipe; a stale manifest fails closed. Ordinary stable targets remain Low*.

To additionally select Pulse for shell table lookup/open and reset/completion
cleanup, run the separate M4 lane in the stable image:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:latest make pulse-table-integration-check
```

This checks both archives and actual table selection, compares against an
independent compilation of the baseline shell, and runs the same C/MsQuic gates.
Outputs use `dist/pulse-table-integration-v2026.09.13/` and the matching `obj/`
directory. Table ABI version 2 preserves the four embedded contexts and their message storage.
When no send is pending, Pulse returns 1 for reset or completion even if the stream ID is absent.
A pending send still requires its original notification for completion.
The two C adapters remain trusted. See the [ownership and lifetime review](docs/PULSE_TABLE_C_ABI.md).

To additionally select Pulse response framing, run the separate response-enabled
lane in the stable image:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:latest make pulse-response-integration-check
```

This selects Pulse ingress/FIN, table lifecycle and response byte framing, checks
all three archives and actual compiled selection, compares to the baseline shell,
and runs all C/MsQuic gates. It retains the stable descriptor handoff and the
existing runtime's send/completion lifetime responsibilities. Its new adapters
remain trusted; see the [response ABI review](docs/PULSE_RESPONSE_C_ABI.md).
Outputs use `dist/pulse-response-integration-v2026.09.13/` and matching `obj/`.

To select Pulse send ownership as well, run the separate send-enabled lane:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:latest make pulse-send-integration-check
```

Run the candidate checks first, as described above.
This lane selects all four Pulse archives and retains original send identities through callbacks and queued events.
It rejects same-session replay and preserves the pending buffer until a truthful matching completion.
It also tests allocation failure, table interleaving, teardown, and live MsQuic exchange.
Outputs use `dist/pulse-send-integration-v2026.09.13/` and the matching `obj/` directory.

The [send integration review](docs/PULSE_SEND_INTEGRATION.md) states the C mapping and namespace obligations.
The stable descriptor handoff remains, and the new adapters remain trusted.
This is not an end-to-end ownership proof or a stable toolchain update.

To select all Pulse minimal-response worker helpers, run the fifth lane:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:latest make pulse-worker-integration-check
```

Run the candidate checks first, using the same checkout and candidate lane.
This lane selects all six minimal-response entry points and the actual EverParse bridge for the question selector.
The worker lane also selects synchronous Pulse descriptor preparation through response ABI version 2.
It uses the neutral Done code for failed stream allocation.
It no longer calls the legacy phase-code or descriptor helpers.
The worker lane now uses independent shell-owned records.
Trusted C adapters remain.
The worker gate also runs `pulse-worker-runtime-check` without legacy shell headers or objects.
Its outputs use `dist/pulse-worker-runtime-v2026.09.13/` and the matching `obj/` directory.
This independent build still uses the actual EverParse wrapper and all five checked candidate archives.

It rejects every pending send, including direct shell calls for unrelated streams.
This narrower shell-call domain protects the full borrowed send allocation.
The transport already rejects response preparation while a send remains in flight.
Outputs use `dist/pulse-worker-integration-v2026.09.13/` and the matching `obj/` directory.
See [the worker integration review](docs/PULSE_WORKER_INTEGRATION.md) for storage, dispatch, and trust limits.

Run the combined ingress lane in the pinned stable image:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:latest make pulse-ingress-integration-check
```

Run the candidate checks first, using the same checkout and candidate lane.
This lane checks the combined call path and retains the full C/MsQuic gates.
Its independent runtime build links the ingress archive instead of the separate stream archive.
Earlier lanes keep their separate data and FIN calls.
See [the ingress integration review](docs/PULSE_INGRESS_INTEGRATION.md) for ownership requirements and test scope.

For a native installation of the locked bundle:

```bash
make candidate-check FSTAR_HOME=/path/to/fstar
# Focused M2 proof gate (no C extraction):
make candidate-stream-verify FSTAR_HOME=/path/to/fstar
make candidate-ingress-verify FSTAR_HOME=/path/to/fstar
make candidate-ingress-c-smoke FSTAR_HOME=/path/to/fstar
# Focused M3 candidate C gate (includes verification):
make candidate-stream-c-smoke FSTAR_HOME=/path/to/fstar
# Focused M4 direct-table and ABI gates (includes stream/table verification):
make candidate-multiplexer-c-smoke FSTAR_HOME=/path/to/fstar
# Focused M4 response-framing proofs (includes stream proofs; no C extraction):
make candidate-response-verify FSTAR_HOME=/path/to/fstar
# Focused M4 sealed send/completion ownership proofs (no extraction):
make candidate-send-verify FSTAR_HOME=/path/to/fstar
# Minimal-worker header proofs without extraction:
make candidate-worker-verify FSTAR_HOME=/path/to/fstar
# Verify the full worker and its proof clients without extraction.
make candidate-full-worker-verify FSTAR_HOME=/path/to/fstar
# Verify the sequential cache and its ownership tests without extraction.
make candidate-cache-verify FSTAR_HOME=/path/to/fstar
# Verify the binary zone parser and shared audit cases.
make candidate-audit-verify FSTAR_HOME=/path/to/fstar
# Verify the three shell events and test the standalone C dispatcher.
make candidate-scheduler-c-smoke FSTAR_HOME=/path/to/fstar
# Strict send extraction, direct/neutral C tests and allocation-failure checks:
make candidate-send-c-smoke FSTAR_HOME=/path/to/fstar
# Focused M4 response extraction, direct generated-C and neutral ABI tests:
make candidate-response-c-smoke FSTAR_HOME=/path/to/fstar
python3 -m unittest discover -s migration/tests -v
```

Full legacy verification on the new compiler is still expected to fail on APIs
that need migration; the scoped candidate gate does not establish whole-project
compatibility. The M3 mixed lane selects ingress/FIN only; the M4 table lane
also selects shell table lifecycle. The port proves lookup/allocation/close over
owned pointer arrays and contexts. Its index/sentinel API and uniform ownership
requirements are documented in the
[table correspondence](docs/PULSE_MIGRATION_INVENTORY.md#m4-table-contract-correspondence).
Response framing now has a shared byte-exact specification, checked by both the
stable wrapper and the real Pulse array implementation. The explicit response
lane uses extracted Pulse framing; default and older mixed lanes retain stable
framing. The standalone send API checks exact descriptors, unrelated table
interleavings, retained ownership on ID/generation mismatch, same-slot replay
rejection, exhaustion and reserved-context completion/drop cleanup.

The send-enabled runtime retains original receipts and selects the generated send operations.
Its C mapping remains trusted.
It does not prove cross-session routing, safe callback draining, truthful transport release, or runtime synchronization.
The earlier send lane retains the stable descriptor handoff and unit tokens.
The worker lane selects Pulse descriptors and all six minimal-response helpers.
Other imperative ports and stable promotion remain open.

Base-image/system packages are not fully locked; `toolchain.json` records the
actual C compiler, target, OS, compiler/extractor identities and solver versions.
EverParse remains the separately pinned baseline generator.

To run optional release/Rust experiments, build the exploration image (defaults
to the same evaluated release). For a different release, override **both**
`FSTAR_VERSION` and `FSTAR_SHA256` using the official release archive digest:

```bash
podman build \
  -t localhost/verified-dns-server:fstar-migration \
  -f Containerfile.migration .

podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:fstar-migration
```

The exploration image isolates its output under `obj/exploration-<version>/`,
`dist/exploration-<version>/`, and `generated/exploration-<version>/`. Its default
command verifies only the Pulse pilots. Probe legacy compatibility independently:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:fstar-migration \
  make verify
```

To compile and run the generated Rust smoke check for the value-state Pulse
pilot, run:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:fstar-migration \
  bash -lc 'make pulse-rust-smoke'
```

To run a specific build target, override the default command:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:latest \
  bash -lc 'eval $(opam env) && make extract'
```

To syntax-check the generated C bundle and EverParse wrapper without linking a
final shell binary, run:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:latest \
  bash -lc 'make c-compile-smoke'
```

To link and run the current generated parser and shell-boundary smoke binary,
including ingress, response handoff, and the fixed-capacity C shell scaffold,
run:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:latest \
  bash -lc 'make c-link-smoke'
```

To syntax-check the wrappers that consume real MsQuic stream, connection, and
listener callback types, use the pinned MsQuic header installed in the
container:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:latest \
  bash -lc 'make msquic-runtime-compile-smoke'
```

To link and run the no-network MsQuic connection callback behavior smoke check,
using a fake MsQuic API table and the pinned upstream callback types, run:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:latest \
  bash -lc 'make msquic-runtime-connection-smoke'
```

To link and run the no-network MsQuic runtime smoke check, use the pinned
MsQuic headers and shared library installed in the container:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:latest \
  bash -lc 'make msquic-runtime-link-smoke'
```

To check the no-network MsQuic object lifecycle boundary, including API table,
registration, configuration, and listener handle ownership, run:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:latest \
  bash -lc 'make msquic-runtime-lifecycle-smoke'
```

To start and stop a real loopback MsQuic listener on an ephemeral local port,
without accepting connections or sending traffic, run:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:latest \
  bash -lc 'make msquic-runtime-listener-smoke'
```

To run a live loopback MsQuic stream exchange through the current stream
receive and send callback boundaries, using test-only loopback credentials
under `shell/`, run:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:latest \
  bash -lc 'make msquic-runtime-stream-smoke'
```

The gate sends a valid DoQ query from the client, submits the generated response
through the real MsQuic `StreamSend` API, and checks the exact response bytes at
the client before accepting server-side send completion.

For a non-container MsQuic installation, override `MSQUIC_CFLAGS` and
`MSQUIC_LDFLAGS` with the needed include and link flags.

The image also includes EverParse/3D tooling. To regenerate the current
EverParse parser scaffold and verify/extract the generated subset, run:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:latest \
  bash -lc 'make everparse-verify'
```

With Docker, run the container as your host UID/GID so generated `obj/`,
`dist/`, or `generated/` files are writable on the bind mount. Omit the SELinux
`:Z` suffix if your Docker setup does not support it:

```bash
docker run --rm \
  --user "$(id -u):$(id -g)" \
  -e HOME=/tmp \
  -v "$(pwd):/workspace" \
  localhost/verified-dns-server:latest \
  bash -lc 'make verify'
```

### Manual Build
See the [Makefile](Makefile) for the stable F* v2026.03.24, KaRaMeL, and EverParse settings.
Extraction also uses Python 3 to inspect the generated C files and headers.
The shell link tests use `nm` from binutils to detect retired security symbols.

# Verified DNS-over-QUIC Server in F*

This project uses F*, Low*, Pulse, and EverParse to verify parts of a DNS server. MsQuic and its TLS provider handle transport security.

## Documentation

- **[Architecture](docs/ARCHITECTURE.md)**: Runtime flow, verified components, and trust boundaries.
- **[Implementation Plan](docs/PLAN.md)**: High-level strategy and RFC roadmap.
- **[Threat Model](docs/THREAT_MODEL.md)**: STRIDE analysis and Post-Quantum assessment.
- **[Development Roadmap](docs/TODO.md)**: Active task tracking and progress.
- **[Proof-audit actions](docs/PROOF_AUDIT_ACTIONS.md)**: Implemented repairs, verification evidence, and open proof gates.

## Key Features

- **Verified components** include sequential Pulse and Low* implementations with explicit ownership and caller obligations.
- **DoQ prototype:** Length/FIN framing and a minimal question-echo responder, with trusted MsQuic transport and TLS.
- **DNS models:** Bounded parsing, checked serialization, authoritative lookup and cache scaffolds; not complete RFC semantics.
- **Explicit limits:** No end-to-end server correctness, race-freedom, constant-time, or local cryptographic proof. See the [trusted-boundary inventory](docs/THREAT_MODEL.md).

## Project Structure

- `src/protocol`: DNS wire format and protocol definitions.
- `src/security` contains the session context type. See the [security model retirement](docs/PULSE_MIGRATION_INVENTORY.md#retired-security-models) for the removed interfaces.
- `src/transport`: QUIC stream mapping and framing.
- `src/logic`: Core DNS lookup logic (Authoritative & Recursive).
- `src/concurrency` contains sequential workers, the cache, and the shell boundary. Only the Low* cache imports `Steel.Memory`.
- `migration` contains the Pulse implementations, proof clients, C interfaces, and build tests.
- `spec`: Trusted local compatibility and external-library interfaces.
- `shell`: C adapters and executable smoke tests; F* regressions live with the sources.

## Building & Running

### Default toolchain

The default build uses Pulse, F* `v2026.09.13`, bundled KaRaMeL `9abbb865b10a0cd5c557da81c024c3965cb6ff53`, and Z3 `4.13.3`.
The [toolchain lock](migration/toolchain.lock) records the release digest and compiler identities.
EverParse `v2026.03.21` uses its own tools. The C shell uses MsQuic `v2.5.9`.
The base image and system packages can change. The file `toolchain.json` records the compiler, target, OS, extractor, and solver versions.
See [the M5 review](docs/PULSE_MIGRATION_INVENTORY.md#m5-promotion) for limits and rollback.

Guarded ingress selects Pulse for data and FIN, table operations, response framing, send ownership, and the minimal worker.
The worker uses the first active stream with the requested ID.
The shell calls the generated EverParse validator through a trusted C adapter.
The full worker and cache have sequential proofs. The default runtime excludes both components and the optional full parser.
See the [worker contracts](docs/PULSE_WORKER_INTEGRATION.md#ready-stream-contract) and [guarded ingress review](docs/PULSE_GUARDED_INGRESS_INTEGRATION.md) for caller obligations.

### Build and test

Build all three local images in this order on x86-64 Linux.
The final image copies EverParse and MsQuic from the Low* image and uses the Pulse compiler bundle.

```bash
podman build -t localhost/verified-dns-server:lowstar -f Containerfile.lowstar .
podman build -t localhost/verified-dns-server:pulse-candidate -f Containerfile.candidate .
podman build -t localhost/verified-dns-server:latest -f Containerfile .
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:latest make -j2 check
```

With Docker, use `docker build` and `docker run`. Replace `--userns=keep-id` with `--user "$(id -u):$(id -g)" -e HOME=/tmp`.
Omit `:z` if the host does not support SELinux labels.

The default command in the final image is `make verify`.
It verifies the Pulse inventory, including interfaces, proof clients, and shared models.
Use `make everparse-verify` for the generated validators and the [header](docs/PARSER_EQUIVALENCE.md#generated-header-correspondence) and [question](docs/PARSER_EQUIVALENCE.md#generated-question-correspondence) proofs.
Use `make extract` for the C products and standalone tests.
Use `make c-link-smoke` to test the generated C validators and wrappers for headers and questions.
Use `make check` for all these steps, the shell, and all six [MsQuic tests](docs/PLAN.md#5-verification-extraction-and-ci).
The stream test uses test credentials on loopback.
Outputs use the `pulse-v2026.09.13/` subdirectory of `obj/`, `dist/`, and `generated/`.
The runtime binaries use `dist/pulse-v2026.09.13/runtime/`.
Run `make -f migration/measure.mk measure-runtime` in both runtime images to compare CPU time and record sizes.
The [measurements](docs/PULSE_MIGRATION_INVENTORY.md#warnings-and-resource-use) show a higher cost for the Pulse shell on short requests.
The [CPU profile](docs/PULSE_MIGRATION_INVENTORY.md#runtime-cpu-profile) shows the original cost of phase conversion and range checks.
The [inline encoder](docs/PULSE_MIGRATION_INVENTORY.md#inline-phase-encoding) reduced median CPU cycles by about 21% to 23% in these two tests.

### Low* rollback and mixed comparisons

Use the Low* image to restore the previous build with F* `v2026.03.24` and KaRaMeL `11bb8e1ac2f720fb7144b9b768c7251526caa149`.
The image sets `ISM_BACKEND=lowstar`. It keeps the original output paths.
The seven mixed comparisons use that image and the standalone Pulse archives on the same checkout.

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:lowstar make check
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:pulse-candidate
```

### Standalone Pulse tests

The standalone image runs `make candidate-check`.
It checks tool identities, the source inventory, shared models, Pulse implementations, proof clients, and both pilots.
It extracts the stream, combined ingress, table, response, send, minimal worker, scheduler, and value pilot to C.
It compiles and runs their smoke tests.
It records checked C archives and source/product manifests for the mixed gates.
The minimal worker has strict C extraction and a standalone neutral ABI.
The [full worker](docs/PULSE_MIGRATION_INVENTORY.md#full-worker-proofs) uses the zone model and serializer.
Both compilers verify its buffer contracts. The runtime still uses the minimal worker.
Both compilers also verify the [sequential cache](docs/PULSE_MIGRATION_INVENTORY.md#sequential-cache-proofs).
The cache uses the first slot of the first active shard. The C build excludes the cache.
The [M4 inventory review](docs/PULSE_MIGRATION_INVENTORY.md#m4-inventory-review) lists the remaining Low* files and full worker extraction limits.

To reproduce the [isolated build](docs/PULSE_MIGRATION_INVENTORY.md#isolated-candidate-and-runtime), use the same checkout for both commands.

1. Run `make candidate-isolated-check` in the candidate image.
2. Run `make FSTAR_HOME=/missing KRML_HOME=/missing pulse-guarded-ingress-runtime-check` in the Low* image.

The first command builds the Pulse archives from a clean directory with only the candidate F* sources.
The manifests still record hashes for the Low* comparisons.
The second command tests guarded ingress, the minimal worker, and live MsQuic with those archives.
EverParse uses its own pinned tools.

The response and send APIs have ownership proofs, standalone C/ABI checks, and separate opt-in runtime lanes.
The send API permits unrelated guarded table operations while protecting the pending response and reserved context.
Sealed generations reject same-session replay, including same-ID reuse, and never wrap.
The send-enabled lane retains those identities through callbacks and queues.
Truthful release, routing, serialization, and namespace draining remain external obligations.
See the [send integration review](docs/PULSE_SEND_INTEGRATION.md).

The minimal-worker proof slice covers FORMERR and empty-NOERROR construction against a shared byte model.
The Low* and Pulse builders prove exact headers, result lengths, destination tails, and no-write rejection.
Pulse requires separate owned arrays and preserves the source.
The Low* builders retain their existing aliasing domain.
The fifth opt-in lane selects the Pulse question worker and header-only helpers through a reviewed C adapter.
Worker ABI version 3 adds `ism_pulse_worker_dispatch`. It retains the header functions from version 2.
FORMERR and empty NOERROR echo the request ID without invoking EverParse.
The parser callback supplies a decision. Pulse applies the response policy, including rejection without writes when resources are unavailable.

The question-worker proof slice adds exact question echo and conditional response selection.
Both implementations use a shared model for the bounded name scan and response bytes.
The Low* copy contract retains overlapping buffers.
Its exact-copy and source-preservation guarantees require disjoint buffers.
Pulse requires separate owned arrays.

The Pulse selector takes a source-preserving validator callback with an explicit question window.
Proof clients supply fixed results without claiming DNS validity.
The Low* bridge gate links the actual EverParse validator and compares the Pulse worker with the Low* worker.
Validator semantics and runtime-validator equivalence remain open.
See [the worker ABI contract](docs/PULSE_WORKER_C_ABI.md).
See [worker contract correspondence](docs/PULSE_MIGRATION_INVENTORY.md#m4-minimal-worker-contract-correspondence).

The standalone image writes to `obj/candidate-v2026.09.13/` and `dist/candidate-v2026.09.13/`.
Use the shared SELinux label `:z` when you run multiple builds on the same checkout.

Run the standalone worker bridge gate in the pinned Low* image:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:lowstar make pulse-worker-everparse-check
```

Run the standalone parser comparison with both pinned images and the same checkout.
The Low* command also checks the bounded workspace against the Low* parser and tests recovery after allocation failure.
On the reviewed x86-64 Linux build, 2 MiB covers accepted packets through the 65,535-byte input limit.
A smaller workspace can return `ISM_PARSER_EXHAUSTED`. See [workspace coverage](docs/PULSE_PARSER_RESOURCES.md#workspace-coverage-on-x86-64-linux).

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:pulse-candidate make candidate-parser-extract
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:lowstar make pulse-parser-everparse-check
```

For optional parser stack tests, use a Low* image with the [reviewed library build](docs/PULSE_PARSER_RESOURCES.md#library-calls-and-assumptions).
The standard release tests do not require that library build.
An older image without a backend setting requires `ISM_BACKEND=lowstar` on each Make command.

1. Run `make candidate-parser-stack-frames` in the candidate image.
2. Run `make pulse-parser-release-check` in the Low* image.
3. For the optional assessment at `-O1`, run `make pulse-parser-stack-assess` in the Low* image.

The release check uses the Pulse runtime compiler flags at `-O2`, the shared shell hook, and the reviewed glibc build.
A different library build requires a new review of stack use during recovery.

To check the Pulse parser in the live MsQuic loopback server, use the same checkout for both commands.

1. Run `make candidate-parser-stack-frames candidate-check` in the candidate image.
2. Run `make pulse-parser-runtime-check` in the Low* image.

This optional check links the measured parser into the guarded ingress path.
It checks the library builds and the available stack on the server thread.
Use `PARSER_MEASURE_RUNS=3` for three runs. The test writes `dist/pulse-parser-runtime-v2026.09.13/stack.json`.
Repeat the [measurements for each executable](docs/PULSE_PARSER_RESOURCES.md#measurements-for-each-executable) before deployment.
The worker still sends minimal responses. See [the loopback limits and results](docs/PULSE_PARSER_RESOURCES.md#live-msquic-loopback).

Run the standalone ingress comparison in the pinned Low* image:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:lowstar make pulse-ingress-differential-check
```

Then run the integrated lane in the Low* image, on the same checkout:

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:lowstar make pulse-integration-check
```

This runs Low* extraction (including verification and EverParse), checks the
candidate archive manifest, compiles the narrow C adapter, and selects Pulse
for actual shell receive/FIN calls. It compares the implementations and runs
the existing C and all MsQuic smoke gates. Integrated binaries/objects are under
`dist/pulse-integration-v2026.09.13/` and `obj/pulse-integration-v2026.09.13/`.
The Low* compiler uses the Pulse archives through their C interfaces.
Run `candidate-check` again after a source or build change. The comparison rejects stale manifests.

To additionally select Pulse for shell table lookup/open and reset/completion
cleanup, run the separate M4 lane in the Low* image:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:lowstar make pulse-table-integration-check
```

This checks both archives and actual table selection, compares against an
independent compilation of the baseline shell, and runs the same C/MsQuic gates.
Outputs use `dist/pulse-table-integration-v2026.09.13/` and the matching `obj/`
directory. Table ABI version 2 preserves the four embedded contexts and their message storage.
When no send is pending, Pulse returns 1 for reset or completion even if the stream ID is absent.
A pending send still requires its original notification for completion.
The two C adapters remain trusted. See the [ownership and lifetime review](docs/PULSE_TABLE_C_ABI.md).

To additionally select Pulse response framing, run the separate response-enabled
lane in the Low* image:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:lowstar make pulse-response-integration-check
```

This selects Pulse ingress/FIN, table lifecycle and response byte framing, checks
all three archives and actual compiled selection, compares to the baseline shell,
and runs all C/MsQuic gates. It retains the Low* descriptor handoff and the
existing runtime's send/completion lifetime responsibilities. Its new adapters
remain trusted; see the [response ABI review](docs/PULSE_RESPONSE_C_ABI.md).
Outputs use `dist/pulse-response-integration-v2026.09.13/` and matching `obj/`.

To select Pulse send ownership as well, run the separate send-enabled lane:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:lowstar make pulse-send-integration-check
```

Run the candidate checks first, as described above.
This lane selects all four Pulse archives and retains original send identities through callbacks and queued events.
It rejects same-session replay and preserves the pending buffer until a truthful matching completion.
It also tests allocation failure, table interleaving, teardown, and live MsQuic exchange.
Outputs use `dist/pulse-send-integration-v2026.09.13/` and the matching `obj/` directory.

The [send integration review](docs/PULSE_SEND_INTEGRATION.md) states the C mapping and namespace obligations.
The Low* descriptor handoff remains, and the new adapters remain trusted.
The proof excludes the end-to-end C ownership transfer.

To select all Pulse minimal-response worker helpers, run the fifth lane:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:lowstar make pulse-worker-integration-check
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

Run the combined ingress lane in the pinned Low* image:

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:lowstar make pulse-ingress-integration-check
```

Run the candidate checks first, using the same checkout and candidate lane.
This lane checks the combined call path and retains the full C/MsQuic gates.
Its independent runtime build links the ingress archive instead of the separate stream archive.
Earlier lanes keep their separate data and FIN calls.
See [the ingress integration review](docs/PULSE_INGRESS_INTEGRATION.md) for ownership requirements and test scope.

Run the guarded ingress comparison after the combined ingress test.

```bash
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:lowstar make pulse-guarded-ingress-integration-check
```

For a native installation, use the [locked bundle](migration/toolchain.lock) and set `BUILD_LANE=candidate-v2026.09.13` for standalone comparisons.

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

The [stream](docs/PULSE_C_ABI.md), [ingress](docs/PULSE_INGRESS_C_ABI.md), [table](docs/PULSE_TABLE_C_ABI.md), [response](docs/PULSE_RESPONSE_C_ABI.md), and [send](docs/PULSE_SEND_C_ABI.md) interfaces specify the ownership conditions.
The send runtime retains original receipts. C maps them to the live connection.
Callers must serialize access, route callbacks, report release accurately, and drain old notifications.

### Optional release and Rust experiments

Build the exploration image to run the optional tests.
For a different release, set `FSTAR_VERSION` and `FSTAR_SHA256` to the release tag and archive digest.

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

Use the following command to test the [experimental Rust interface](docs/UNVERIFIED_SHELL.md#pulserust-migration-abi).
It compares the value and reference updates and runs a C caller.
The test covers a capacity counter. The default C runtime has separate stream tests.

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:fstar-migration \
  bash -lc 'make pulse-rust-smoke'
```

Run the following command with the default exploration image to compare the [experimental Rust stream](docs/UNVERIFIED_SHELL.md#experimental-rust-stream) with Pulse C.
The comparison requires the pinned F* bundle. It runs the Rust tests first.

```bash
podman run --rm \
  --userns=keep-id \
  -v "$(pwd):/workspace:Z" \
  localhost/verified-dns-server:fstar-migration \
  make pulse-rust-stream-compare
```

For a different F* release, use `make pulse-rust-stream-smoke` in the exploration image to test Rust independently.
The scheduled job uses this optional test.

Use `make pulse-rust-stream-shell-smoke` in the pinned exploration image to test the [Rust adapter with the C shell](docs/UNVERIFIED_SHELL.md#rust-stream-calls-from-c).
This target includes `pulse-rust-stream-compare`. It checks the generated source against the reviewed digest and links the Rust adapter to the shell.
It tests separate data and FIN calls. The default runtime still uses guarded Pulse C ingress.

Use `make pulse-rust-ingress-shell-smoke` in the same image to compare [combined data and FIN calls](docs/UNVERIFIED_SHELL.md#combined-rust-ingress-during-a-pending-send).
This target includes the separate stream tests. It checks the Rust and Pulse C paths with and without a pending send.

Use the pinned exploration image and the Low* image to run the [live callback test](docs/UNVERIFIED_SHELL.md#live-msquic-callbacks-with-rust-ingress).
The build copies MsQuic and EverParse from the Low* image.
It keeps the pinned F* bundle and Rust compiler from the exploration image.

```bash
podman build --build-arg PULSE_IMAGE=localhost/verified-dns-server:fstar-migration \
  -t localhost/verified-dns-server:rust-runtime -f Containerfile .
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:rust-runtime make -j2 pulse-rust-runtime-check
```

This optional target includes the capacity pilot and both shell tests.
It checks the Rust ingress calls during a live DoQ exchange with test credentials.
The optional `pinned-rust-stream` job runs on the schedule and on manual requests.
It saves the log, generated Rust, tool versions, manifests, and runtime binaries in `rust-runtime-<commit>`.

The [Rust library](migration/rust/pulse_stream.rs) checks the message size, declared input length, and expected length before dispatch.
Use `make pulse-rust-stream-library` in the exploration image to build only the library.
The build writes `libpulse_stream.rlib` under `dist/exploration-<version>/pulse-rust-stream/`.

### Rehearse a rollback from Rust to guarded Pulse C

Use this optional [rollback check](migration/check_rust_rollback.py) for the [bounded Rust experiment](docs/UNVERIFIED_SHELL.md#rust-coexistence-and-rollback).
Build the [default image](#build-and-test) and the [Rust runtime image](#optional-release-and-rust-experiments) first.
Use x86-64 Linux with Git, Python 3.11 or later, GNU `nm`, and Podman.
Select the commit under review as `HEAD`. The check excludes all uncommitted changes.

```bash
python3 migration/check_rust_rollback.py
```

The check runs `make -j2 pulse-rust-runtime-check` once. It then runs `make -j2 check` in the default image.
Each container uses a separate copy of the same Git archive, a private loopback interface, and a one-hour time limit.
The check inspects the defined symbols and test commands for all seven runtime binaries in each build.
It discards the temporary builds. It leaves local build products and the default runtime unchanged.

If Rust fails, the check still attempts the C rebuild. Either failure gives a nonzero exit.
After an interruption, stop any remaining test container. Run the following command at the same commit.

```bash
python3 migration/check_rust_rollback.py --pulse-only
```

Check the log for `Pulse C rollback passed.`
This check does not switch a running server or replace the hosted review.

### Check hosted results for the Rust experiment

Use Python 3.11 or later and the GitHub CLI with read access to Actions in `dawud/ism`.
Run the [checker](migration/check_rust_ci.py) at the commit under review.

```bash
python3 migration/check_rust_ci.py
```

By default, the checker selects the latest scheduled or manual run for `HEAD`.
Use `--run-id RUN_ID` to select a specific run for the same commit.
The checker reads GitHub data and downloads the Rust archive to a temporary file.
It never starts a workflow or executes the archived binaries.

The JSON report identifies the commit, run, attempt, jobs, archive, and digest.
A missing run, a failed or skipped required step, or incomplete Rust evidence causes a nonzero exit.
Check the [remaining DR-0014 criteria](docs/UNVERIFIED_SHELL.md#rust-promotion-review) before any change to the default runtime.

### Manual build

Use the [Makefile](Makefile) and the [toolchain lock](migration/toolchain.lock) for the default build.
Set `FSTAR_HOME`, `EVERPARSE_HOME`, and `MSQUIC_HOME` to the corresponding installation directories.
Put `everparse.sh` on `PATH`. Use Python 3 and GNU binutils for the manifest and symbol tests.
If necessary, set `MSQUIC_CFLAGS` and `MSQUIC_LDFLAGS` for a local installation.
For the previous compiler, set `ISM_BACKEND=lowstar` and use the paths in [Containerfile.lowstar](Containerfile.lowstar).

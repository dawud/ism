# Project Decision Records

This document records durable architectural and process decisions for the
verified DNS-over-QUIC server. Consult it before changing architecture,
toolchain policy, parser strategy, verification gates, or trusted boundaries.

## DR-0001: Use a Defensive-Ring Architecture

**Status:** Accepted

**Context:** The server handles untrusted network input and needs a clear
boundary between unverified I/O code and verified protocol logic.

**Decision:** Structure the server as defensive layers: an unverified C shell
for sockets and scheduling, an EverCrypt security gateway, an EverParse parser
gatekeeper, verified F* core logic, and Steel-managed concurrent memory.

**Consequences:** Data must cross explicit validation and authentication
boundaries before reaching core logic. Trusted shell and adapter boundaries must
remain visible in the threat model.

## DR-0002: Track Roadmap Maturity Explicitly

**Status:** Accepted

**Context:** F* models can verify while still relying on `admit()`, `assume`,
local mocks, placeholders, or incomplete executable behavior.

**Decision:** Track maturity as `Modeled`, `Verified scaffold`, `Implemented
with caveats`, `Extracted`, `Integrated`, and `Production-ready`.

**Consequences:** A verified module is not automatically production-ready.
Roadmap updates must distinguish proof success from extraction, integration,
and trusted-boundary closure.

## DR-0003: Define Phase Completion Gates

**Status:** Accepted

**Context:** Phase labels can overstate maturity unless completion criteria are
explicit.

**Decision:** A phase is complete only when no phase-critical `admit()` or
`assume` remains, trusted dependencies are documented, containerized
verification succeeds, extraction succeeds or non-extractable code is marked
specification-only, representative tests exist, and the RFC compliance matrix is
updated.

**Consequences:** Partial implementations remain marked with caveats until
proof debt, extraction, tests, and documentation are aligned.

## DR-0004: Use the Project Everest Stack

**Status:** Accepted

**Amendment:** DR-0017 selects Pulse as the planned imperative/proof target
while retaining KaRaMeL C extraction; the Low* stable lane remains until promotion.

**Context:** The project needs high-assurance parsing, concurrency,
extraction, compilation, and a clear boundary for transport security.

**Decision:** Use F*/Low* for verified implementation, EverParse for parser
generation, HACL*/EverCrypt where directly integrated, Steel for concurrency
proofs, KaRaMeL for C extraction, and CompCert as the intended high-assurance C
compiler. QUIC/TLS ownership is recorded separately in DR-0011.

**Consequences:** Local mocks under `spec/` are temporary bootstrap shims. The
implementation must eventually use real Project Everest / Low* / Steel
interfaces or document narrow trusted adapters.

## DR-0005: Treat the Handwritten Parser as the Bootstrap Reference

**Status:** Accepted

**Context:** The repository currently has a handwritten F*/Low* DNS parser with
tests and a verified Low* buffer boundary, but EverParse remains the production
parser target.

**Decision:** Use `DNS.Protocol.Parser` as the bootstrap/reference parser for
closing DNS semantics, developing tests, and validating the Low* buffer
boundary. EverParse remains the long-term production parser/serializer target.
Before Phase 1 is production-ready, the project must either replace the
handwritten parser with an EverParse-generated parser or prove/document
behavioral equivalence.

**Consequences:** The handwritten parser must not silently become a permanent
second parser architecture. Parser tests should be reusable against the
generated parser or equivalence layer.

## DR-0006: Use Verification and Extraction as Separate Gates

**Status:** Accepted

**Context:** F* verification and KaRaMeL extraction answer different questions:
whether obligations verify, and whether verified code can be emitted as C.

**Decision:** Run `make verify` as the verification gate and `make extract` as a
separate extraction gate. CI should run containerized verification on every
change and add extraction once blockers are isolated or resolved.

**Consequences:** A verification pass with `admit()`, `assume`, or mocks is
acceptable for scaffolding only when the corresponding proof debt stays visible
in `docs/TODO.md` and the threat model.

## DR-0007: Treat Current Extraction as a Smoke Test

**Status:** Accepted

**Context:** Containerized `make extract` completes and emits C/H files under
`dist/`, `make c-compile-smoke` syntax-checks the generated artifacts, and
`make c-link-smoke` links and runs a tiny generated-boundary harness covering
the protocol/EverParse parser boundary, `DNS.ShellBoundary` ingress and minimal
worker error-response ABIs, C-shaped scheduler helper ABIs for ingress,
minimal worker error-response, and send completion, and
`DNS.ShellResponseBoundary` response send handoff/completion ABI, plus the
fixed-capacity C shell scaffold over those generated boundaries.
KaRaMeL still reports warning-15 diagnostics for GC-backed lists,
mathematical integers, and specification-oriented definitions. Response-handoff,
scheduler send-completion, minimal worker error-response construction,
shell/scheduler minimal-worker dispatch, and stream lookup/close use
machine-integer-friendly code, but stream accumulation and the protocol model
still carry warning debt. The current extraction gate verifies all scaffold
modules but only emits a clean parser, authenticated-ingress, minimal 12-byte
FORMERR worker error-response construction, response send handoff/completion,
C-shaped scheduler helper, and fixed-capacity shell-scaffold link surface.

**Decision:** Treat current extraction as a generated-artifact smoke test, not
proof that generated output is production C. Classify warning-15 debt as
specification-only code, executable code needing Low* rewrites, compatibility
header use, or generated/trusted adapter boundary work.

**Consequences:** Extraction warning debt must be reduced or explicitly
classified before extraction becomes a production gate. Full worker
response-construction and the rich `DNS.ShellScheduler.dispatch_shell_event`
union remain verification-only follow-up work until those paths are rewritten or
emitted in a stable shell-facing form without pulling non-Low* globals into the
linked C surface.

## DR-0008: Pin the Stable F* Lane to v2026.03.24

**Status:** Accepted

**Context:** F* `v2026.04.17` removed the old Low* sublanguage, while this
repository still depends on legacy Low*/KaRaMeL compatibility.

**Decision:** Keep the stable development lane pinned to F* `v2026.03.24` while
old Low* APIs remain in use. Track newer F* releases in a non-blocking migration
lane.

**Consequences:** Upgrading the stable lane is a migration project, not routine
dependency refresh. Promotion requires verification, extraction strategy, mock
and trusted-adapter review, threat-model updates, and parser-strategy alignment.

## DR-0009: Keep Parser Tests Executable Across Boundaries

**Status:** Accepted

**Context:** Parser tests are needed while extraction and EverParse integration
are still in progress.

**Decision:** Keep executable parser tests for valid packets, malformed
headers/QNAMEs, invalid labels, trailing bytes, nonzero RR-section counts,
unknown QTYPEs, and rejected compression pointers. These tests should
eventually run against both the pure parser and the Low* buffer boundary.

**Consequences:** Parser behavior changes should update the shared tests first,
then the pure parser, Low* boundary, and generated-parser path as applicable.

## DR-0010: Maintain the RFC Compliance Matrix

**Status:** Accepted

**Context:** DNS-over-QUIC spans multiple RFCs, and partial implementation can
make compliance unclear.

**Decision:** Maintain the RFC compliance matrix in `docs/PLAN.md` as parser,
transport, EDNS0, TLS, and related protocol work changes status.

**Consequences:** Protocol changes must update implementation, tests/proofs,
and the matrix together when compliance status changes.

## DR-0011: Delegate QUIC/TLS to the Unverified Shell

**Status:** Accepted

**Context:** The public miTLS and EverQuic artifacts are research-oriented and
not a maintained drop-in production QUIC/TLS stack for this repository. Using
`everquic-crypto` alone would only cover QUIC packet/header protection, not TLS
handshake policy, QUIC transport state, recovery, flow control, stream
scheduling, socket I/O, or event-loop integration.

**Decision:** Delegate TLS 1.3, QUIC transport, packet protection, recovery,
flow control, key updates, connection lifecycle, and socket/event-loop behavior
to the unverified shell using a well-maintained QUIC/TLS implementation. The
verified core owns DNS parsing, DoQ stream-message framing above authenticated
QUIC streams, request handling, response construction, cache/zone logic, and
resource invariants at the shell/core boundary.

**Consequences:** TLS authenticity, certificate/authentication policy, AEAD
integrity, QUIC recovery, flow control, congestion control, and path validation
remain trusted properties of the selected shell stack. This project should not
implement QUIC/TLS crypto or mark QUIC/TLS as verified unless a future decision
selects a maintained verified dependency and updates the threat model. The shell
contract must define the authenticated stream-byte interface and keep transport
policy out of verified DNS logic.

## DR-0012: Prefer MsQuic for the Shell QUIC/TLS Stack

**Status:** Accepted

**Context:** The unverified shell needs a maintained QUIC/TLS implementation
with a strong security posture and a narrow integration surface for passing
authenticated stream bytes into the verified core. Candidate stacks include
MsQuic, quiche, ngtcp2, and LSQUIC.

**Decision:** Prefer MsQuic for the shell QUIC/TLS stack. MsQuic provides a C
API, mature object boundaries for listener/connection/stream ownership, active
maintenance, documented API stability expectations, and a security posture that
includes a published threat model and automated stress, fuzzing, sanitizer, and
static-analysis coverage. Keep quiche as the fallback if a Rust shell becomes
desirable, and ngtcp2 as the fallback if maximum C-level control is more
important than integration simplicity.

**Consequences:** Shell integration work should target MsQuic first and shape
the shell/core boundary around MsQuic stream callbacks: authenticated bytes from
MsQuic into verified DoQ handling, and serialized response bytes from verified
code back to MsQuic. The stable container pins upstream MsQuic `v2.5.9` headers
and shared library artifacts, checks the source commit before building, uses
`make msquic-runtime-compile-smoke` to check the stream, listener, and
connection callback wrappers against the real API shape,
`make msquic-runtime-connection-smoke` to link and run a fake-API behavioral
check for listener new-connection handling, peer-started stream slot mapping,
stream callback installation, shutdown cleanup, and rejected-stream closure,
`make msquic-runtime-link-smoke` to link and run a no-network
`MsQuicOpen2`/`MsQuicClose` load check, and
`make msquic-runtime-lifecycle-smoke` to open and close a registration,
configuration, and listener without starting socket I/O.
`make msquic-runtime-listener-smoke` starts a loopback listener on an ephemeral
local port and then stops it without accepting connections or sending traffic.
`make msquic-runtime-stream-smoke` runs a live loopback client/server stream
exchange with test-only credentials, permits one incoming bidirectional stream,
sends a valid DoQ query, asserts that the server receive callback boundary copies
real MsQuic stream bytes into shell-owned storage, submits the generated response
through `StreamSend`, checks the exact bytes received by the client, and observes
server-side send completion.
The current connection wrapper accepts listener `NEW_CONNECTION` events, applies
configuration, maps peer-started streams into fixed shell-owned slots, and
installs the existing stream callback. The stream runtime retains its MsQuic
buffer descriptor and completion context until `SEND_COMPLETE`, and the adapter
rolls verified send ownership back on submission failure. Production polling,
timer, event-loop, allocation, and multi-send integration remain future shell
work. Revisit this decision if
MsQuic's API, maintenance, platform support, or security process no longer fits
the project.

## DR-0013: Evaluate Pulse Before Any Low* Migration

**Status:** Accepted

**Amendment:** DR-0017 advances from evaluation to a planned incremental
Pulse-to-C migration, retaining this decision's no-regression promotion gates.

**Context:** The stable repository lane is pinned to F* `v2026.03.24` because
F* `v2026.04.17` removed the old Low* sublanguage. The project still relies on
legacy Low*/KaRaMeL APIs for executable verified boundaries, while the parser
strategy already points toward EverParse-generated production C.

**Decision:** Treat Pulse as a migration evaluation track, not as an accepted
broad rewrite. Keep the stable lane on F* `v2026.03.24` until a migration lane
proves that the replacement strategy preserves verification, extraction, and
shell-integration behavior. Evaluate three post-Low* options in that lane:
Pulse for verified mutable/stateful code, EverParse-generated C boundaries for
parser-heavy surfaces, and a pinned legacy Low*/KaRaMeL toolchain for code that
cannot be migrated safely yet.

**Consequences:** Do not start a broad Low* to Pulse conversion on mainline.
Use a small transport or shell-boundary module as the first Pulse pilot, because
the parser production path is EverParse rather than Pulse. Promotion of Pulse
requires successful verification on a current F* release, a clear extraction or
integration story, updated trusted-boundary documentation, and no regression in
the existing containerized `make verify`, `make extract`, `make
c-compile-smoke`, and `make c-link-smoke` gates.

## DR-0014: Evaluate Recent F*, Pulse, and Rust as the Long-Term Path

**Status:** Accepted

**Amendment:** DR-0017 separates Pulse/toolchain migration from Rust. The active
migration target is C; the Rust evaluation and Rust-specific gates below remain
experimental and are not prerequisites for Pulse/C promotion.

**Context:** Recent F* releases have moved the ecosystem away from the old Low*
sublanguage and toward Pulse for verified mutable and concurrent programming.
Pulse can extract to Rust, and Rust would reduce the shell and integration
attack surface compared with handwritten C. The repository still has a working
stable lane based on F* `v2026.03.24`, Low*/KaRaMeL extraction, EverParse C
parser generation, and C smoke gates. Pulse-to-Rust extraction is promising but
must be validated against this project's boundary, performance, dependency, and
FFI requirements before it replaces the current path.

**Decision:** Treat recent F*, Pulse, and safe Rust extraction as the preferred
long-term migration direction, but keep it behind the non-blocking migration
lane until proven by an end-to-end pilot. The first pilot should be a small
transport or shell-boundary module that verifies on a current F* release,
extracts to safe Rust, and can be called from the selected QUIC/TLS shell
without widening the trusted boundary. EverParse remains the production parser
path during this evaluation, and the stable Low*/KaRaMeL lane remains the
mainline build until the Pulse/Rust path preserves verification, extraction,
and shell integration.

**Consequences:** Do not start a broad rewrite to Pulse or Rust on mainline.
Use the migration lane to compare generated Rust quality, ghost erasure,
borrow/reference shape, FFI ergonomics, dependency surface, and CI cost. Promote
Pulse/Rust only after the pilot proves that the generated code is safe,
maintainable, and compatible with the threat model. If the pilot fails, keep
Pulse as a proof-track option and continue reducing Low*/KaRaMeL warning debt or
using narrow trusted Rust/C shell adapters.

**Promotion Gates:** A Pulse/Rust wrapper may move from migration evidence to a
checked production boundary only when all of the following are true:

- the extern ABI is stable, documented, and limited to C-friendly value types or
  explicitly owned buffers;
- ownership, aliasing, lifetime, and error-state rules are documented in
  `docs/UNVERIFIED_SHELL.md` and reflected in `docs/THREAT_MODEL.md`;
- the generated Rust still verifies, extracts, compiles, links from C, and runs
  through `make pulse-rust-smoke` in CI;
- generated Rust has been reviewed for ghost erasure, panic behavior, integer
  semantics, dependency surface, symbol naming, and layout assumptions;
- any unverified Rust adapter remains small, auditable, and free of DNS policy,
  QUIC/TLS behavior, allocation policy, and scheduling logic;
- the wrapper can either replace a current C/Low* boundary with no loss of
  coverage, or coexist with it behind a documented shell adapter during a
  bounded migration period;
- stable-lane gates still pass: `make verify`, `make extract`, and the relevant
  C smoke gates.

**Original pilot result** (see DR-0065 for the new assessment)

The first reference pilot passed F* verification on `v2026.05.10`.
The original Rust extraction reported a missing `Pulse.Lib.Reference.op_Bang` implementation.
The value pilot used 32-bit fields and omitted the unused C support module.
Its generated Rust and the C caller passed the original smoke test.

## DR-0015: Defer Aeneas Until a Concrete Rust Audit Use Case Exists

**Status:** Accepted

**Context:** Aeneas verifies Rust programs by translating Rust, through Charon
LLBC, into functional representations for proof assistants including F*. This
direction is useful for Rust-first code, while this project's main verification
direction remains F*/Pulse to extracted Rust. Running Aeneas over generated Rust
would not replace the source F* proof or prove the extraction pipeline itself.

**Decision:** Do not add Aeneas to the active toolset, CI, or build gates yet.
Keep it as a possible future audit tool for small, Rust-first boundary code
only, such as handwritten extern wrappers, status/result mapping, buffer
capacity checks, and panic-free adapter logic around extracted Rust. Revisit
Aeneas only when there is a clear, realistic, and practical use case with a
small target module and concrete properties worth proving.

**Consequences:** Aeneas work should not appear as an active TODO, and the
project should not spend toolchain or CI budget on it speculatively. If a future
Rust shell adapter or Pulse/Rust wrapper introduces enough handwritten safe Rust
to justify additional proof effort, evaluate Aeneas in the migration lane first
and keep the trusted-boundary inventory current if the evaluation adds any new
adapter assumptions.

## DR-0016: Scope proofs explicitly and reject unsupported audit cases

**Status:** Accepted (2026-09-12)

**Context:** The September proof audit found functional defects that satisfied
weak contracts and documentation that overstated component guarantees.

**Decision:** Keep names in wire order with original spelling, use shared ASCII
case-folded equality, and convert explicitly to a distinct TLD-first tree key.
Resolve compression only through structural name-field suffix offsets and
decreasing targets. Reject relocating compressed name-bearing RDATA until it has
a typed semantic representation. General serialization is checked construction:
success must round-trip through the reference parser, even at the cost of an
additional parse. Compare abstract byte values by their contents.

Require exact DoQ framing, a zero message ID, and peer FIN before processing.
Preserve active/available stream slots by swapping, and state sequential mutation
and value contracts. Cache insertion must check its declared authority-zone
suffix and record shape; lookup returns an aged TTL under trusted time.

**Proof boundary:** Buffer parsing must relate accepted packets to actual input
snapshots. Pure model equivalence is not external EverParse equivalence. Do not
invent validator semantics, cryptographic authenticity, or ownership axioms.
Use explicit serialized/exclusive caller access until real concurrent invariants
exist. Full DNS semantics, generated-validator completeness, production worker
extraction/integration, and real concurrency remain separate promotion gates.

**Toolchain:** Pin stable KaRaMeL to
`11bb8e1ac2f720fb7144b9b768c7251526caa149`, the audited working image revision.
This does not lock the entire base image or transitive package supply chain.

**Consequences:** Update the README, architecture, parser contract, roadmap and
trusted inventory together; retain the audit's counterexamples as regressions
with corrected expected outcomes; rerun verification, extraction, generated
parser checks and C/runtime gates. No admissions are introduced by this decision.

## DR-0017: Migrate to Pulse with C Extraction Before Updating the Stable Toolchain

**Status** — Accepted on 2026-09-18. DR-0018 through DR-0063 cover M1 through M4.
DR-0064 promotes the selected Pulse runtime in M5.

**Context:** The existing migration pilots verify on the evaluated F*
`v2026.09.13`, but are not replacements for the actual Low* boundaries. Their
limited semantics, missing integration, and the repository's legacy build/API
dependencies require project work. No blocking Pulse language feature gap has
been established. The reference pilot's failure in the configured Rust backend
does not establish a Pulse-to-C limitation.

**Decision:** Adopt an incremental Low* to Pulse implementation/proof migration
and subsequent stable toolchain update, following M1–M5 in
[PLAN.md](PLAN.md#cross-cutting-pulse-migration-and-toolchain-update). Keep
KaRaMeL as the C extraction tool, EverParse as the parser generation path, and
the existing C/MsQuic shell. Retain pure F* models where practical. Rust remains
an independent experiment; neither its success nor failure determines C-path
promotion. This amends the implementation targets in DR-0004, DR-0013, and
DR-0014, not their requirement to preserve verified contracts and integration.

**Scope:** First preserve the existing sequential behavior and caller-owned
buffer contracts. Port a real stream ingress boundary, extract and integrate
its C output, then migrate remaining imperative surfaces. Reuse a shared
semantic specification and prove each replacement implements it; passing
fixtures alone is insufficient. Document any temporary mixed-toolchain C ABI.
The shared model must cover exact framing, FIN, zero ID, terminal/error states,
and the relevant ownership and mutation obligations, not just buffer capacity.

**Toolchain promotion:** Evaluate an explicitly pinned compatible F*/KaRaMeL/
solver set, initially using `v2026.09.13` as an evaluated candidate rather than
an automatic new stable pin. Keep separate artifacts and required baseline/
candidate checks for the migrated scope; latest-release exploration stays
non-blocking. A separately pinned EverParse generator may coexist through
validated C artifacts. Promote only after the full intended verification
surface, EverParse, C extraction/compile/link, and existing MsQuic runtime
smokes pass with the migrated implementation. Review generated code, trusted
boundaries, warnings, and resource regressions; update build configuration and
documentation together, with baseline pins and rollback instructions retained.

**Consequences:** No broad rewrite or toolchain switch is performed by this
planning change. Do not weaken contracts, add admissions, silently omit failing
modules, or widen trusted interfaces to make promotion pass. Explicit retirement
of unused legacy code requires caller and proof-coverage review. Full DNS
semantics, external-validator equivalence, genuine concurrent ownership, and
production worker expansion remain separate from preservation of current
guarantees. Update the trusted inventory as actual boundaries change.

## DR-0018: Pin a Separate Pulse/C Candidate with Explicit M1 Gate Scope

**Status:** Accepted (2026-09-19).

**Amendment:** DR-0019 and DR-0020 expand the original pilot-only scope below
with real stream proofs, C extraction and mixed runtime integration. They do not
promote the stable toolchain or make the optional Rust track a C-path gate.

**Decision:** Keep the stable Containerfile and its F*/KaRaMeL pins unchanged.
Use `Containerfile.candidate` and `migration/toolchain.lock` for the evaluated
F* `v2026.09.13` Linux x86_64 bundle, verified by SHA-256. Validate its F* commit,
bundled KaRaMeL `9abbb865b10a0cd5c557da81c024c3965cb6ff53`, and Z3 4.8.5/4.13.3/
4.15.3 identities; explicitly select bundled Z3 4.13.3. Record the actual C
compiler/target/OS and the separately pinned EverParse generator. Do not claim
fully reproducible binaries while base-image and system-package inputs float.

`make candidate-check` and the blocking candidate CI job verify both existing
pilots and extract/compile/link/run **only the pure value pilot** as C. Use the
generated header directly. Neither this C smoke nor pilot verification proves
real stream semantics, reference/buffer C support, or runtime integration.
Those are M2/M3 gates. Rust is absent from the candidate image and job; latest
release and Rust exploration are independent non-blocking scheduled/manual
checks, never fallbacks for a failed candidate gate. Repository branch-protection
settings are outside this change; the workflow itself does not tolerate a
candidate failure.

**Build discipline:** Pass one root to each verification invocation for current
`fly_deps`; retain every previous verification/extraction root. Isolate candidate
and exploration caches, `.krml`, C, and generated-parser output from stable
artifacts. Invoke the selected F* explicitly from KaRaMeL, then translate the
module-named `.krml` in a separate step: the bundled one-step C driver expects
`out.krml`, which this F* no longer emits for this invocation. Make installed
release caches readable to unprivileged container users without making the
toolchain writable. No unchecked replacement library is introduced.

**Inventory:** Maintain [PULSE_MIGRATION_INVENTORY.md](PULSE_MIGRATION_INVENTORY.md)
for all source/interface files, their current gates, contract limits, and
dispositions. A checked lexical dependency/caller report supplements manual
ABI review; it is not a proof of contract equivalence. Changing source coverage
without updating the inventory fails M1. Removed Low*/HyperStack/Steel APIs and
pure-library compatibility changes, including `Prims.op_Addition` in `DNS.Name`,
remain explicit porting work. No existing contracts or trusted interfaces change.

## DR-0019: Share Stream Semantics and Prove the Real Pulse Ingress Port

**Status:** Accepted (2026-09-20); M2 implemented. M3's subsequent extraction/
integration is recorded in DR-0020; M4/M5 and stable promotion remain open.

**Decision:** Factor `DNS.QUIC.StreamModel` as heap-independent F* checked by
both pinned compilers. Keep the stable `StreamMapping` public datatype/C shape
and use proved round-trip representation conversions. Preserve its existing
state, liveness, bounds and mutation contracts, and strengthen ingress/copy
postconditions to specify every copied byte and unchanged message byte. Share
the actual transition and bounded-copy plan, not a separate capacity model.
Use a distinct shared-model constructor order to prevent the pinned KaRaMeL's
cross-module enum-tag deduplication from renaming the public stable tags.
Add compile-time C audit guards for all stable constructor values and their
one-byte tag type. Phase conversions must remain explicit, not raw tag casts;
the model's representation is not the shell ABI.

Implement `DNS.Migration.PulseStream` over real Pulse reference/array resources.
Require separated, fully owned context, message and input storage, preserve
input bytes and context identity fields, and prove exact phase/copy results.
FIN retains message ownership and content. The copy loop has a decreasing
counter and byte-exact invariant. No raw allocation/free, assumed ownership,
new admissions, authentication axiom or concurrency permission is introduced.
Read-only fractional input borrowing remains possible future work, not a
current guarantee. C callers do not yet establish these Pulse resources.

**Preservation scope:** Keep split-prefix and body processing, exact declared
length/FIN/zero-ID behavior, terminal states, excess-byte rejection, mutation
bounds and the existing body-fragmentation lemma. Define valid phases and prove
valid-input preservation. Do not silently change historical behavior of invalid
typed states: for example, zero-ID FIN on `AwaitingFin 0` still returns
`Processing 0`. Invalid body states reject as before; rejected fragments can
still copy a bounded body prefix. Raw invalid C phase codes are an M3 adapter
concern. This is preservation of written component contracts, not a theorem
of RFC completeness or full-stream fragmentation equivalence.

**Gates:** Add `candidate-stream-verify` to the required candidate check, covering
the shared model/regressions and real Pulse implementation/imperative proof
tests. Keep existing audit tests and add closed/invalid-state regressions. The
checked inventory now includes all migration F* modules, with no mainline root
removed; transport test modules are verification-only. Stable extraction and
the C/MsQuic regression gates continue to exercise the Low* implementation.
Candidate C smoke remains the old value-only pilot: extracting, reviewing and
integrating the real Pulse stream port is M3. Keep stable pins and trusted C
interfaces unchanged. See [inventory](PULSE_MIGRATION_INVENTORY.md) for evidence
and the [trusted boundary](THREAT_MODEL.md) for unresolved caller obligations.

## DR-0020: Integrate the Pulse Stream Port Through a Versioned C-Only Boundary

**Status:** Accepted (2026-09-22); M3 implemented, M4/M5 open.

**Decision:** Extract the real `DNS.Migration.PulseStream` reference/array port
and shared model with the pinned candidate bundle. Use F*'s checked extraction
pass (no `--lax`) with default cross-module inlining and the bundle's
`Pulse.Lib.Pervasives` helper. Do not introduce assumed runtime implementations
for reference/array primitives. Use executable `SizeT.uint32_to_sizet` conversions
under the original proved bounds. Review erased proofs, C integer operations,
loop bounds and dependencies; make extraction warning 250 and KaRaMeL warnings
2/4/15 fatal for this port. Compile new C components with strict warnings.

Join independently built components through ABI version 1 in
`migration/c/ism_pulse_stream.h`: fixed-width phase fields, shell result code,
stream ID and explicit byte pointers/capacities. Compile
`migration/c/ism_pulse_stream.c` only against candidate headers and
`shell/pulse_stream_adapter.c` only against stable headers. Convert phases by
named cases, not generated-layout casts. Assert native layout and require a
matching C target. No checked files, `.krml` artifacts or generated header types
cross compiler lanes. Keep the stable public shell/context/response ABI intact.

**Ownership and trust:** These two C marshalers are explicitly unverified TCB
additions. They validate representable tags/lengths, descriptors, byte-range
separation and ABI identity, but raw C cannot prove live allocations, truthful
capacities, authentication or exclusive access. The real receive path copies
MsQuic input into runtime-owned ingress storage before synchronous dispatch.
Callers still supply disjoint context/message/input and serialized operations.
Candidate context storage is stack-local; no allocation or retained pointer is
introduced. Preserve historical typed invalid-state behavior, including
`AwaitingFin 0`; raw unrepresentable tags/lengths reject before buffer access.
See [PULSE_C_ABI.md](PULSE_C_ABI.md) for exact mappings, lifetime and rejection
rules, and [THREAT_MODEL.md](THREAT_MODEL.md) for unresolved obligations.

**Integration and evidence:** Extend `candidate-check` to require real stream C
tests separately from the value pilot. Record hashes of source/build inputs and
C products, tool pins/provenance and target; fail on stale or foreign artifacts
and unexpected archive/runtime dependencies. The manifest detects accidental
drift, not malicious provenance. `pulse-integration-check` runs in the stable
image after candidate extraction, compiles the actual shell with Pulse selected,
and checks its unresolved symbols to exclude legacy ingress/FIN calls. Use that
same shell object for the existing C and MsQuic callback/live-loopback tests.
Compare the stable and Pulse adapters on phase, result and all message bytes.
Add the mixed gate to blocking CI while retaining the independent candidate job.

**Limits and rollback:** Only ingress/FIN is replaced in the explicit mixed
lane. Stable defaults, pins, EverParse, table lifecycle, worker, response, reset
and completion stay unchanged. Restore the Low* path simply by using ordinary
stable targets without Pulse overrides. Tests and C review supplement the M2
correspondence proofs; they do not prove the adapters, global ownership,
authentication, concurrency, full DNS semantics or full-stream fragmentation.
No new source admissions or ownership axioms are added. Remaining imperative
ports, warning/resource review and whole-toolchain promotion remain M4/M5.

## DR-0021: Start M4 with an Owned Pulse Stream Table and Standalone C Gate

**Status:** Accepted (2026-10-01); first M4 slice implemented, runtime table
integration and the remaining M4 modules are still open. Stable pins unchanged.

**Amendment:** DR-0022 subsequently adds the separate table-enabled runtime lane;
the first-slice scope below records the original standalone proof/C milestone.

**Decision:** Port lookup, allocation and close to
`DNS.Migration.PulseMultiplexer` using real Pulse references and pointer arrays.
Share ghost slot distinctness/permutation lemmas in `DNS.QUIC.TableModel` with
the retained stable multiplexer. Track full context ownership using a fixed
ghost pool and snapshot, separately from the mutable table permutation. Prove
finite lookup, take/restore and snapshot-update helpers; introduce no assumed
ownership conversion or choice axiom. Message resources are framed: table
operations preserve buffer identity and never read, write, allocate or free
message storage. Here allocation means reserving an existing context slot.

**Contracts and limits:** Lookup returns the first matching active index, or
the active count on a miss. Allocation returns capacity on duplicate/full
rejection with no mutation; success resets exactly the first available context's
ID and phase, retains its buffer and every other context, and increments count.
Close swaps the first matching pointer with the last active pointer and
decrements count, preserving every context and the pool permutation; a miss
changes nothing. All operations require separate, fully owned connection,
table and distinct pool contexts, even for an empty active prefix. This is
stronger than the legacy conditional lookup/close preconditions, and the
index/sentinel API is not its option-pointer ABI. Preserve caller-framed buffer
liveness explicitly when composing with ingress; neither arbitrary raw C
pointers nor message ownership are established by these table predicates.

**Gates:** `candidate-check` requires the new shared and imperative proof tests,
checked C extraction with cross-module inlining, fatal F* warning 250 and
KaRaMeL warnings 2/4/15, and strict standalone C compile/link/run. Keep artifacts
in their own `pulse-multiplexer` directory. Test actual pointer permutations,
empty/full/duplicate/missing cases, retired-slot reuse, context/byte preservation
and zero/max stream IDs against an integer-index oracle. These finite tests
supplement the universal contracts; they are not a Low*/Pulse equivalence
theorem or a verified C caller. No tests or legacy proof roots are removed.

**Integration boundary:** Do not pass candidate generated structs to the stable
shell or reinterpret stable context pointers. The existing mixed lane still
selects only Pulse ingress/FIN; stable table lifecycle and completion remain
unchanged. Next design and review a C-only table seam and its initialization,
context identity, lifetime and ownership obligations before selecting the new
table in runtime tests. No new unverified adapter is added by this slice, and
passing it does not complete M4 or permit M5 toolchain promotion.

## DR-0022: Integrate Pulse Table Lifecycle Through Bounded C Snapshots

**Status:** Accepted (2026-10-01); M4 table integration slice. Remaining imperative
proof ports and stable toolchain promotion remain open. This extends DR-0021's
standalone scope without replacing the default table or the M3-only lane.

**Decision:** Add the versioned C-only boundary in `ism_pulse_table.h`, with four
physical slot identities and an active/available permutation matching the current
shell capacity. Snapshot IDs, explicit neutral phases and message descriptors;
materialize real separate candidate references/pointer arrays locally; invoke the
verified table operations; map results back to the original embedded shell slots.
Never cast generated context types across compilers, relocate message storage or
retain candidate pointers. Share named phase conversions with the M3 adapters.

**Behavior:** Preserve shell idempotent open by finding before allocating. Route
shell find/open and reset/direct-completion/dispatched-completion close through
Pulse in `pulse-table-integration-check`. Preserve the legacy return 1 for a
missing close and the existing active-flag/retired-slot synchronization. Both send
outcomes still close without accessing response bytes. Reject malformed metadata,
permutations, phase encodings, capacities and alias ranges before writeback.
Full shell initialization, embedded buffer identity and active-prefix consistency
are required; this is not support for arbitrary foreign context pools.

**Trust:** The two new C table adapters and selected cleanup dispatch are unverified
trusted code. The candidate proof owns the local materialized heap; snapshot and
persistent-shell writeback correspondence are supported by review and differential
tests, not a new theorem. Live allocations, truthful capacities, response lifetimes,
exclusive access and callback serialization remain caller/runtime obligations.
There is no new F* admission, assumed Pulse primitive or concurrency permission.
The stricter boundary is documented in [PULSE_TABLE_C_ABI.md](PULSE_TABLE_C_ABI.md).

**Gates:** Retain standalone tests and add ABI rejection tests and a checked table
C archive/manifest. Check compiled shell and adapter symbols for actual selection
and absence of old cleanup entry points. Compare the selected shell against an
independent compilation of the actual baseline, including pointer identity,
permutation/count, flags, phases, bytes and close/reopen/ingress composition. Run
all existing C/MsQuic tests on that same shell object. Keep default, M3-only and
table-enabled lanes separate and required in CI; no candidate generated headers,
checked files or `.krml` inputs enter stable compilation.

**Remaining work:** Worker/response wrappers retain their internal read-only Low*
lookups and sequential proofs; egress and send-buffer/completion ownership proofs
are not migrated here. Port those boundaries next, followed by the remaining
worker/parser/cache/security inventory. No API or proof is silently retired.
Use the normal stable build, or M3-only integration, to roll back table selection.

## DR-0023: Prove Response Framing Against a Shared Byte-Level Model First

**Status:** Accepted (2026-10-02); bounded M4 response proof slice. Candidate
response C extraction/integration, descriptor/completion ownership and M5 remain
open. Stable pins and runtime response selection are unchanged.

**Decision:** Share `DNS.QUIC.ResponseModel` between the stable response boundary
and `DNS.Migration.PulseResponse`. Prove exact two-byte big-endian framing,
prefix decode round trip, payload copying, source preservation and unchanged
destination tail. Oversized payloads and insufficient capacity return zero
without writes; check the 65535-byte bound before addition. Retain the existing
zero-length behavior (two zero prefix bytes), not a new DNS validation policy.

**Contracts:** Strengthen the stable wrapper's postcondition, preserving all
existing preconditions, context contents and public signatures. The recursive
legacy copy helper still accepts aliased buffers; its new snapshot-copy/source
preservation postcondition is conditional on disjointness rather than imposing
a stronger precondition. The wrapper already requires that separation.
Pulse framing uses real separately owned arrays with truthful source length and
destination capacity, preserving compatible caller-framed resources. Reuse the
verified Pulse copy loop. Do not introduce an assumed primitive, ownership
conversion or platform-width axiom. Large imperative test fixtures take actual
representable `SizeT` lengths; they do not assume every target is at least 32-bit.

**Gates:** Require shared and imperative response proof regressions in
`candidate-check`, with the focused `candidate-response-verify` target and an
isolated response proof cache. Mark all candidate response roots proof-only in
the checked inventory; stable extraction includes the shared executable helpers
but excludes proof tests. Retain all previous proof/C/runtime gates. Add stable
generated-C framing regressions covering exact/short capacities, empty and
maximum lengths, prefix byte boundaries, every input/output byte, context and
guard preservation. These C tests do not exercise the Pulse response port.

**Limits and next gate:** This proves synchronous framing, not construction of
a semantically correct DNS response, FIN/descriptor correspondence, immutable
borrow until asynchronous completion, callback serialization or safe buffer
recycling. Existing unit egress/borrow tokens remain explicit trust debt. No
adapter or trusted interface is added. Next extract and review the Pulse framing
code and integrate it through a C-only seam with explicit caller obligations;
then migrate descriptor/completion ownership and the remaining M4 surfaces.

## DR-0024: Integrate Pulse Framing While Retaining the Stable Descriptor Handoff

**Status:** Accepted (2026-10-02); M4 response framing C integration slice.
This extends DR-0023's proof-only milestone, not asynchronous send ownership or
whole-toolchain promotion. Stable pins and default selection are unchanged.

**Decision:** Extract `DNS.Migration.PulseResponse` with checked candidate F*
extraction, cross-module inlining and the bundled Pulse library. Make extraction
warning 250 and KaRaMeL warnings 2/4/15 fatal and compile the generated C and new
adapters with strict warnings. Keep the shared byte-level proofs and all prior
proof roots. Require standalone direct/ABI C tests and a checked response archive
manifest in `candidate-check`.

**Boundary:** Use ABI version 1 in `ism_pulse_response.h`, passing only byte
pointers, native capacities and uint32 lengths. Separate candidate and stable
translation units; no generated types, checked files or `.krml` cross lanes.
Validate capacities, address overflow, alias ranges and context separation.
Do not add an assumed ownership bridge. Preserve zero-length framing, no-write
rejection, source/tail/context contents and public shell signatures. Keep the
stable descriptor handoff with the same context, framed length and FIN code
after the Pulse copy; raw unframed sends are unchanged.

**Trust and scope:** Two C response adapters and native range checks are new
unverified TCB. Callers still establish real liveness, truthful sizes, exclusive
access and serialization. The shell API exposes only the used source prefix;
the adapter borrows that prefix and never reads or writes the unused tail.
No allocation or retained pointer is introduced. No F* contract is weakened,
admission added, or send-lifetime theorem claimed. See the
[response ABI review](PULSE_RESPONSE_C_ABI.md) and trusted inventory.

**Runtime gate and rollback:** Add a separate `pulse-response-integration-check`
lane selecting ingress/FIN, table lifecycle and response framing. Check compiled
selection and retained descriptor handoff; compare the actual selected shell
against independently compiled baseline code, then run all existing C/MsQuic
gates on the same shell object. Keep default, M3-only and table-only lanes
required and available for rollback. Descriptor/completion ownership, worker/
parser/cache/security ports, warning/resource review and M5 remain open.

## DR-0025: Seal Pending Send Ownership in a Proof-Only Pulse API

**Status:** Accepted (2026-10-02); bounded M4 proof slice, not runtime migration.

**Decision:** Add `DNS.Migration.PulseSend` with a checked interface and
implementation. An idle slot owns the response array and connection/table/context
pool. Beginning a send rejects a missing stream without mutation, or records the
exact buffer, stream ID, length and FIN and seals those resources in `pending`.
Inspection preserves that resource. Mismatched modeled completion retains it;
matching completion or drop closes the first matching active slot, preserves all
context values and bytes, and returns the idle slot and writable response storage.
Also expose exact pointer equality in the stable egress postcondition, without
changing its preconditions, implementation or ABI.

**Conservative domain:** The existing table operations require the complete
context pool, so this first API reserves the entire connection/table/pool until
completion. Other independently owned storage can be framed, but unrelated
streams in that connection cannot be operated on through this API while pending.
This is a stronger ownership requirement than the runtime and is not a drop-in
contract-equivalent replacement. Refine the reservation before integration.

**Trust:** The abstract predicate is implemented by real reference/array
ownership; the gate checks its implementation before clients. It is not a unit
token or an assumed ownership axiom. A matching ID is only a modeled notification,
not evidence of MsQuic quiescence. Truthful completion/drop after transport release,
serialized callbacks, raw-pointer lifetime and same-ID replay/generation handling
remain external obligations. The existing runtime and its unit borrow tokens are
unchanged. No C adapter or new runtime assumption is introduced by this slice.

**Gates and follow-up:** Require `candidate-send-verify` in `candidate-check`,
with an isolated proof cache and no send extraction. Test framing-to-send,
descriptor fields, mismatch preservation, both outcomes and recovered ownership;
four expected resource-error clients reject early writes/close, double begin and
completion without pending ownership. These negative tests are not admissions.
Then refine per-stream reservations and notification identity, extract/review a
C-only ownership boundary, and integrate with existing C/MsQuic tests. M4/M5 and
end-to-end asynchronous lifetime guarantees remain open.

## DR-0026: Permit Serialized Table Operations During a Pending Send

**Status:** Accepted (2026-10-03); proof-only M4 reservation refinement. This
supersedes DR-0025's whole-connection freeze, not its external transport limits.

**Decision:** Split sealed response storage (`pending`) from an independent
`reserved_connection` resource. The latter still encapsulates the connection,
table, context pool and send-control slot; it exposes guarded lookup, allocation
and close operations, not raw writable references. Those operations require no
response ownership, so the response token can be framed separately. Allocation
retains duplicate/full rejection and preserves active contexts. Close rejects
the reserved stream ID without mutation, and otherwise closes the first match.
This permits unrelated lifecycle operations, not arbitrary context mutation or
parallel access. One send remains pending per guarded connection; this is not
multi-send support. Existing ingress/worker operations are not newly exposed here.

**Identity through compaction:** The proof-only descriptor also records the
reserved context reference. An internal cursor is related to that reference by
the guarded invariant and updated when compaction moves the reserved context.
Matching modeled completion/drop uses the current cursor to remove exactly that
context and preserves every current context value, including unrelated updates
made since send preparation. It does not repeat a first-ID lookup: duplicate IDs
are allowed by the existing table preconditions, and a duplicate can move ahead
of the reserved context. No new unique-ID precondition is introduced. Closing by
the reserved ID is conservatively rejected even when another context shares it.

**Trust and compatibility:** Both resource predicates have checked implementations
using real reference/array ownership. No admission, assumed ownership primitive,
pointer-equality runtime shim or new adapter is added. The existing extracted
multiplexer, stable/mixed runtime selection, public C ABI and pins are unchanged.
These are serialized local-heap proofs, not synchronization or a raw-pointer
lifetime theorem. Matching an ID still does not prove transport release or
prevent replay after same-ID reuse; notification identity and truthful MsQuic
quiescence remain separate obligations before send C integration.

**Gates:** Retain framing/send and negative ownership regressions, add required
reservation interleavings for movement, close/reopen, guard failures and duplicate
IDs ahead of the reservation, and test both completion outcomes. Verify that raw
context mutation and direct reservation-slot writes are rejected. Keep all send
roots proof-only, with implementation verification before clients. M4/M5 remain
open; next address notification identity/replay before C extraction/integration.

## DR-0027: Bind Send Notifications to Non-Repeating Slot Generations

**Status:** Accepted (2026-10-06); proof-only M4 identity refinement. Supersedes
the same-live-slot replay limitation in DR-0026, not its transport or C limits.

**Decision:** Add a 64-bit generation to each send descriptor and require both
stream ID and generation in completion/drop notifications. A successful begin
issues exactly the previous generation plus one. Missing streams consume no
generation. At `UINT64_MAX`, begin returns `None` with all resources unchanged,
even for an existing stream; it never wraps. The final maximum generation is
usable once. A fresh slot can start at any floor, retiring the prefix through
that floor; normal callers start at zero. There is no reset or reseed operation
on a live slot. `None` denotes missing ID or exhaustion, not just missing ID.

**Protected lifecycle:** Idle ownership is now abstract as well as pending
ownership. `create_slot` allocates initialized storage using the supported
`Pulse.Lib.Box` API; `destroy_slot` consumes idle ownership and frees the box.
No deprecated `Reference.alloc/free`, raw-ownership export, assumed ownership
primitive or new local axiom is used. The implementation backs every abstract
predicate with actual heap ownership. Completion returns sealed idle ownership
at the issued generation, not a writable counter. A raw box cannot be used as
an initialized slot without the sealed resource. Destruction while pending and
direct idle counter writes are rejected by ownership checking.

**Replay contract:** Matching notifications remove the original reserved context
and return response ownership, retaining DR-0026's compaction and current-state
guarantees. Every mismatch preserves the exact pending buffer and guarded
connection. A general client lemma rejects any older generation; regressions
also reuse the same ID, context and response array, mix completion/drop outcomes,
reject future generations and wrong IDs, and handle duplicates while idle.
`reject_idle_notification` preserves the generation and returns false without
touching connection or response resources. It is the idle branch of a future
dispatcher, not permission to invoke pending-only completion without ownership.

**Namespace and trust:** Uniqueness is per live slot, not process-global,
cryptographic, or persistent across destruction/recreation. Callers must route
notifications to the original slot and retire/drain its callback namespace before
destroying it. Two independent slots may issue identical ID/generation pairs;
the proof does not authenticate callbacks, reject cross-slot misrouting, or
prevent stale raw pointers from reaching recycled storage. Correct identity
still does not prove that MsQuic released the response buffer. Truthful release,
serialization and external aliases remain trusted. The new box is proof-only;
its allocation/failure and teardown mapping must be reviewed before extraction
and C integration. Stable runtime unit borrow tokens, public ABI, selection and
toolchain pins are unchanged.

**Gates and follow-up:** Check the implementation before all three send client
modules and keep all five send roots proof-only. Require same-ID replay,
idle-duplicate and exhaustion regressions alongside existing framing/reservation
tests and negative ownership tests. Next review/extract the send C boundary,
including callback identity retention, routing, allocation, namespace retirement
and transport release obligations, then integrate and run all C/MsQuic gates.
M4/M5 and end-to-end asynchronous lifetime correctness remain open.

## DR-0028: Extract the Send API Behind a Standalone Persistent C Boundary

**Status:** Accepted (2026-10-07); standalone M4 extraction/ABI slice, not runtime
integration. This advances DR-0027 without changing its proof contracts or pins.

**Decision:** Require strict checked C extraction of `PulseSend`, including the
supported Box and standard option datatype dependencies. Verify the implementation
before all three clients; keep client tests out of extraction. Add a separately
compiled archive with an opaque, four-context C session that owns persistent
metadata and a generated control box. A retained descriptor must never point at
per-call temporary contexts. Copy neutral input snapshots, borrow caller-owned
byte storage, and export only neutral metadata and physical context indices.

Idle-only metadata reload permits context reuse without resetting generations.
Pending operations are limited to inspection, guarded lookup/open/close and
ID/generation completion/drop. The adapter rejects double begin, idle use of
pending-only functions, pending destruction, invalid outcomes and output aliases.
Preserve exact reserved-context cleanup after compaction/duplicate-ID reordering.

**Allocation and trust:** Generated Box creation can return NULL; check it before
any generated dereference. Handle initial-session failure and free the partial
session on box failure. Normal destruction frees only the two metadata allocations.
Use the supported generated allocator, not a handwritten ownership/runtime shim.
The new C adapter, metadata correspondence, mode dispatch, numeric range/alias
checks and allocation-failure mapping are unverified TCB. No F* admission,
contract weakening or new ownership axiom is introduced. Actual pointer liveness,
truthful capacities and serialized/exclusive access remain caller obligations.

**Boundary and gates:** [PULSE_SEND_C_ABI.md](PULSE_SEND_C_ABI.md) records layout,
ownership, failure and teardown review. Require direct generated and neutral-ABI
tests for replay, exhaustion, compaction, state/byte preservation and guards.
Inject failure at both allocations with test-only link wrappers, and check
balanced cleanup. Record source/product hashes and exact archive dependencies;
allow reviewed native allocation and generated abort paths, reject unresolved
Pulse primitives or test hooks. Existing candidate and stable gates remain.

**Not yet integrated:** Stable public ABI, default and three mixed runtime lanes
remain unchanged. One C session still permits only one pending send. It cannot
validate callback authenticity, cross-session routing, transport release or safe
namespace retirement before destruction. The next slice must retain original
identity through MsQuic callbacks, map persistent metadata to the shell, review
allocation/teardown and callback draining, and add an opt-in send integration
lane with all C/MsQuic gates. M4/M5 and end-to-end lifetime correctness remain open.

## DR-0029: Check Agent Prose with the ASD-STE100 Skill

**Status:** Accepted (2026-10-08).

**Decision:** Require the `asd-ste100` skill for all English prose that agents
author. This includes progress messages, final responses, documentation, and
comments. The directive in `AGENTS.md` requires the structural linter and manual
review before output. Agents must address hard findings without disabling rules
or increasing the baseline. They must also review advisory findings and rules
that the linter cannot check.

**Limits:** Preserve technical meaning, uncertainty, proof assumptions, and scope.
Keep code and other literal content unchanged. Accuracy takes priority over
style. Agents must state necessary exceptions or unavailable checks. The skill
does not include the official approved-word dictionary. A successful linter run
does not establish full ASD-STE100 compliance or prove that a rewrite preserves meaning.
This decision changes writing requirements only. It does not change proof
contracts, runtime behavior, or build gates.

## DR-0030: Select the Pulse Send ABI in an Opt-in Runtime Lane

**Status:** Accepted (2026-10-09). This advances M4 without changing stable defaults or pins.

**Decision:** Add `pulse-send-integration-check` beside the three existing mixed lanes.
Select all four Pulse archives in this lane.
Retain one persistent send session per connection, including across runtime-slot reuse.
Preserve generations on idle metadata reload.
Reject exhaustion without reseeding.

Capture the original receipt before submission.
Copy that receipt through queued events.

Encode the generation as an opaque callback value on the reviewed native 64-bit target.
Never dereference that value.
Reject stale cookies before reading the current receipt.
Reject completion APIs that omit the generation while a Pulse send is pending.
Keep the stable descriptor handoff before the new Pulse begin operation.

**Mapping:** Use generated guarded table operations during a pending send.
Compare table order, active IDs, buffer identities, capacities, and reserved phase with the live shell.
Import only table order and active flags after completion.
Preserve unrelated live phases instead of copying old shadow phases.
This mapping extends the unverified C boundary, not the Pulse ownership theorem.

**Release:** Defer buffer and stream-slot reuse until a truthful matching completion.
Do not treat reset or early shutdown as transport release.
Handle submission failure with the original dropped receipt.
Keep completion independent of unrelated queued work when the queue is nonempty.
Require released stream slots and an empty queue before connection disposal.

**Trust:** Keep serialization, pointer liveness, separation, truthful release, callback routing, and namespace draining as external obligations.
Generations identify sends within one live session only.
Integer-to-pointer cookie conversion remains specific to the reviewed C target.
No F* admission, new ownership axiom, or contract weakening is necessary.
See [PULSE_SEND_INTEGRATION.md](PULSE_SEND_INTEGRATION.md) for the full mapping and teardown contract.

**Gates:** Require archive provenance, compiled selection checks, replay/interleaving/failure regressions, differential tests, both C gates, and all six MsQuic gates.
Keep the default build and older mixed lanes unchanged.
M4 remaining imperative ports, M5 promotion, and end-to-end asynchronous ownership remain open.

## DR-0031: Prove Minimal Worker Headers Against a Shared Byte Model

**Status:** Accepted (2026-10-11). This is a proof-only M4 slice. Stable defaults, toolchain pins, and runtime selection remain unchanged.

**Decision:** Share `DNS.Worker.MinimalModel` between the stable builders and `DNS.Migration.PulseWorkerMinimal`.
Prove exact FORMERR and empty-NOERROR headers, deterministic result lengths, unchanged destination tails, and no writes on rejection.
Requests or capacities below 12 return zero.
Successful calls return 12.

FORMERR copies the request ID and uses flags `0x81/0x01`.
Empty NOERROR copies the request ID and retains the existing `0x79/0x10` flag masks.
Both builders clear all eight count bytes.
These builders do not check request IDs or implement full DNS response policy.

**Contracts:** Preserve all stable preconditions and executable writes.
Strengthen the stable postconditions with the shared model and heap preservation on rejection.
The stable builders still permit aliased byte buffers.
Their output uses request bytes from the initial heap.
Source preservation is not unconditional when those buffers alias.

The Pulse builders require separate owned arrays and truthful request lengths and capacities.
They preserve the source and compatible caller-framed resources.
A bounded loop proves each header write against a shared prefix invariant.
This ownership requirement is explicit, not a replacement for the broader stable aliasing contract.
No context, table, scheduler, descriptor, or asynchronous lifetime port is part of this slice.

**Gates:** Require `candidate-worker-verify` through `candidate-check`.
Check the shared model and its tests on both toolchains.
Keep the new roots out of extraction and runtime selection.
The stable extraction search path includes the proof-only model without adding an extraction root.
Require proof regressions for flags, counts, IDs, destination tails, source preservation, framed resources, rejection, empty storage, and response reuse.
Require an expected-failure client that attempts to pass one owned array as both source and destination.

**Trust and next work:** This slice adds no admission, ownership axiom, external adapter, or trusted interface.
The question-echo selector and the EverParse boundary remain later work.
Worker extraction, C integration, the remaining M4 ports, and M5 promotion remain open.

## DR-0032: Prove Question Echo and Conditional Response Selection

**Status:** Accepted (2026-10-12). This is a proof-only M4 slice. Stable defaults, toolchain pins, and runtime selection remain unchanged.

**Decision:** Share `DNS.Worker.QuestionModel` between the stable worker and `DNS.Migration.PulseWorkerQuestion`.
Prove the bounded name scan, exact question bytes, result lengths, destination tails, and no writes on rejection.
Preserve the current count checks, zero-ID rule, flag masks, and response selection.

The selector sends no response for a short header or a nonzero ID.
It selects question NOERROR only after the local checks and a nonzero validator result.
Otherwise, a zero-ID request can receive FORMERR.
Insufficient capacity for a selected question returns zero, without a FORMERR fallback.
The question builder accepts lengths from 17 through 271 and copies bytes 12 through the request end.
It sets QDCOUNT to one and clears the other counts.

**Contracts:** Preserve the stable preconditions and executable operations.
Stable copying still permits overlapping buffers.
Exact question copying and source preservation require disjoint source and destination buffers.
Stable zero-result calls preserve the heap even when buffers overlap.
Pulse requires separate owned arrays and truthful lengths.
It preserves source bytes and compatible caller-framed resources.

**Validator boundary:** The Pulse function takes a source-preserving validator callback.
The callback receives the owned request array, a name length, offset 12, and the question length.
Its contract requires a bounded window, a name length from 1 through 255, and four bytes after the name.
The callback must return the same request bytes.
The callback contract specifies final bytes, not a trace of memory operations.

An explicit relation can describe its result.
The unconstrained relation permits any byte result.

This callback type has no assumed implementation and adds no axiom.
It does not call the generated EverParse C wrapper yet.
Fixed-result validators exist only in proof clients.
They are test models, not substitutes for the runtime validator.
The stable EverParse interface remains trusted and has no result-semantics refinement.

The shared selector relation records an admissible validator decision.
The correspondence lemma requires the same decision on both sides.
It does not prove that two external validator calls agree or that validator success establishes DNS correctness.

**Gates:** Require both shared models, both Pulse builders, and their proof clients through `candidate-worker-verify`.
Keep all worker proof roots outside extraction and runtime selection.
Check malformed names, count errors, trailing bytes, capacity limits, exact copying, source preservation, and ownership rejection.

**Next work:** Review worker C extraction, a neutral ABI, and the actual EverParse bridge.
Then integrate the worker through an opt-in runtime lane.
Full DNS semantics, external-validator equivalence, asynchronous lifetimes, remaining M4 ports, and M5 promotion remain open.

## DR-0033: Extract the Pulse Worker and Connect EverParse

**Status:** Accepted (2026-10-17). This standalone M4 slice leaves runtime selection and stable pins unchanged.

**Decision:** Extract the two Pulse worker modules through the checked candidate pipeline.
Keep proof clients outside extraction.
Bundle the shared models and bounded-copy dependency with the worker.
Use strict extraction and C warnings.
Enable KaRaMeL parentheses instead of suppressing C warnings.

Expose a neutral, synchronous ABI with explicit storage sizes, request length, and writable capacity.
Require separate caller-owned arrays.
Reject numeric bounds errors, wrapped addresses, and overlapping declared ranges.
Use separate local bytes for empty arrays.
Do not allocate storage, retain pointers, or create send descriptors.

The result preserves the current selector behavior.
Short headers and nonzero IDs produce no response.
Local rejection or validator rejection selects FORMERR.
Accepted questions select exact question echo.
Insufficient capacity returns zero without a fallback.

**Validator boundary:** Keep the existing source-preserving Pulse callback contract.
The candidate archive imports a neutral callback symbol.
The stable build supplies a C bridge to the separately generated EverParse wrapper.
It passes the exact question window and converts BOOLEAN to zero or one.
Candidate tests supply fixed results only outside the archive.

Both C adapters remain trusted.
The bridge relies on the bounded-window contract.
The generated validator and error hook must preserve caller storage.
No new F* assumption or ownership axiom supports this bridge.
Neither C linkage nor differential tests establish validator semantics or runtime-validator equivalence.

**Gates:** Require standalone worker C tests through `candidate-check`.
Require the actual EverParse bridge and stable-worker comparison in CI.
Keep compiler caches, generated headers, and KaRaMeL inputs separate.
Check archive hashes, source hashes, pins, target, members, dependencies, and exports.
Check the bridge object for the actual wrapper dependency.
Test exact bytes, malformed input, capacity failures, source preservation, and invalid descriptors.

**Next work:** Integrate this ABI into an opt-in runtime lane.
Review worker dispatch, storage ownership, and response handoff before runtime selection.
Remaining M4 ports and M5 promotion remain open.
See [the worker ABI contract](PULSE_WORKER_C_ABI.md).

## DR-0034: Integrate the Pulse Worker in an Opt-In Runtime Lane

**Status:** Accepted (2026-10-18). This M4 slice leaves stable defaults, earlier lanes, toolchain pins, and F* contracts unchanged.

**Decision:** Add `pulse-worker-integration-check` as the fifth cumulative lane.
Select the Pulse worker for both question-selector shell response entry points.
Keep header-only helpers, full-worker code, and unported scheduler boundaries outside this selection.
Use the existing transport, response framing, send identity, and completion sequence.

Add a trusted C adapter that checks the connection, embedded table, Processing state, storage bounds, and response separation.
Use generated first-match table lookup.
Pass the complete embedded message capacity and logical request length to the neutral worker ABI.
Do not allocate storage or retain pointers.

Reject all pending sends, including requests for unrelated streams.
The send descriptor omits allocation capacity, so a descriptor-length check cannot protect the unused tail.
This narrows the direct shell-call domain.
The transport already rejects new responses while a send remains in flight.
Earlier lanes retain their existing behavior.

**Gates:** Check all five archive manifests and actual compiled selection.
Require the real EverParse bridge.
Compare both shell entry points with an independent baseline.
Test state checks, exact bytes, preservation, aliases, pending sends, queued dispatch, failure, and notification identity.
Retain all C/MsQuic gates and the earlier four lanes.

**Trust and next work:** The new shell adapter remains unverified C.
Numeric checks do not establish live allocations or exclusive ownership.
Validator semantics, callback routing, truthful release, serialization, and namespace draining remain external obligations.
No new F* axiom or admission supports this integration.
Remaining M4 ports and M5 promotion remain open.
See [the worker integration review](PULSE_WORKER_INTEGRATION.md).

## DR-0035: Select Pulse Header-Only Worker Helpers

**Status:** Accepted (2026-10-18). This M4 slice extends the existing worker lane without changing stable defaults or toolchain pins.

**Decision:** Add neutral ABI functions for FORMERR and empty-NOERROR construction.
Advance the worker ABI to version 2.
Keep the existing question-selector signature and semantics.
Require matching ABI versions, current source/product manifests, and the new generated exports.

Extract the header builders as a separate public C bundle.
Place the shared Pulse helper in that bundle to avoid a dependency cycle.
Retain strict extraction and C warnings.
Do not change F* implementations, contracts, or proof roots.

Select the two builders through all four direct and scheduler-style header helpers.
Reuse the worker adapter for bounded first-match lookup, Processing checks, embedded storage, and response separation.
All six minimal-response helpers reject pending sends and retired connections.
The default and earlier four lanes retain their Low* header helpers.

**Semantics and domain:** Header-only builders echo both request ID bytes, including nonzero IDs.
They require at least 12 request bytes and 12 destination bytes for success.
They write exact flag masks, clear counts, return 12, and preserve the destination tail.
They do not scan questions or invoke EverParse.
The runtime transport retains the question selector and its zero-ID rule.

The Pulse API requires separate storage.
The shell also rejects response overlap with the entire connection.
These restrictions exclude aliases that stable header helpers can accept.
Pending-send rejection also narrows the direct-call domain compared with the earlier send lane.
Differential correspondence applies to separate storage with no pending send.
Stable contracts and executable behavior remain unchanged.

**Gates:** Test direct generated APIs, all neutral APIs, and all six shell entry points.
Check nonzero IDs, exact bytes, capacities, tails, source preservation, invalid descriptors, and zero validator calls for header builders.
Require each generated object and exported function.
Reject all six legacy response dependencies in selected objects.
Test pending-buffer protection and reuse after matching completion.
Retain all earlier lanes and C/MsQuic gates.

**Trust and next work:** The C adapters remain trusted.
Numeric checks do not prove pointer liveness, allocation provenance, or exclusive ownership.
No new admission, assumed validator semantics, or ownership axiom supports this change.
Full-worker, rich scheduler, parser-buffer, cache, and compatibility ports remain M4 work.
M5 promotion remains open.
See [the worker ABI contract](PULSE_WORKER_C_ABI.md) and [integration review](PULSE_WORKER_INTEGRATION.md).

## DR-0036: Replace the Remaining Shell Helper Calls

**Status:** Accepted (2026-10-19). This M4 task extends only the opt-in worker lane.

**Decision:** Add synchronous descriptor preparation to `DNS.Migration.PulseResponse` and response ABI version 2.
Prove exact pointer, stream ID, length, and FIN fields while preserving the owned response array.
Every nonzero FIN code maps to true.
The proof permits zero length and preserves unrelated caller resources.
It adds no assumption or admission.

The neutral adapter checks bounds, output alignment, and separation from the response allocation.
It requires a nonnull response pointer, including for zero capacity.
Success returns one and writes the descriptor output only.
Rejection returns zero without writes.
The descriptor carries no generation or reservation and does not transfer ownership across callbacks.

Select this operation for direct and framed shell preparation in the worker lane.
The trusted shell adapter obtains the stream ID from the stable context and checks context alignment and ABI identity.
It preserves the existing length-only shell result, including zero for an empty direct response.
It adds no Processing restriction.
Reuse the neutral Done code for failed allocation in both data entry points.
Keep the stable defaults and earlier four lanes unchanged.

**Send lifetime:** Descriptor preparation does not allocate a session, reserve a send, or advance a generation.
The existing send adapter remains the only reservation step in the transport sequence.
Keep notification identity, replay protection, pending-send guards, and completion behavior unchanged.

**Gates and trust:** Require both descriptor exports, current manifests, and absence of the two legacy helpers in selected worker objects.
Check exact metadata, all FIN codes, empty responses, rejected inputs, ABI mismatch, full tables, and unchanged bytes and connections.
Retain all five integration lanes and C/MsQuic gates.

The neutral and shell adapters remain trusted C.
Numeric checks cannot prove allocation provenance, pointer liveness, truthful capacity, or exclusive ownership.
The synchronous proof does not establish C-to-Pulse correspondence or transport lifetime safety.
Generated-type dependencies and remaining M4 ports remain open.
M5 promotion remains open.

## DR-0037: Remove Legacy Types from the Opt-In Worker Shell

**Status:** Accepted (2026-10-20). This M4 task changes only the opt-in worker representation.

**Decision:** Use shell-owned C records for the worker lane.
Use phase tags 16 through 21 and a distinct phase layout.
Keep explicit field conversions between shell records and neutral Pulse ABI records.
Never cast records between compiler representations.
The stable default and earlier four lanes retain aliases to their existing generated types.
Every translation unit that shares shell records must select the same lane.

Require `pulse-worker-runtime-check` within the existing worker integration gate.
Compile its shell, adapters, callback code, and fixtures without legacy generated headers.
Link all five checked candidate archives and the actual pinned EverParse wrapper.
Exclude legacy shell, protocol, security, and compatibility objects from this runtime binary set.
Check compiler dependency files and linked symbols before executing the tests.
Retain separate baseline differential tests and all earlier gates.

**Baseline comparisons:** A test-only bridge copies fields into the independently compiled default shell.
It maps phase tags and active-slot pointers explicitly.
It copies message storage and maps results into the neutral shell records.
It preserves unchanged neutral phase fields and does not cast connection types.
These fixtures require valid embedded tables and separate response storage.
They do not establish equivalence for arbitrary aliases or pending sends.

**Trust and limits:** Shell records and field conversions remain trusted C.
The bridge adds test code, not a production mock or proof assumption.
Dependency checks establish build separation, not C-to-Pulse ownership correspondence.
The task changes no F* proof, contract, verification root, toolchain pin, or default selection.
Actual validator semantics, asynchronous ownership, remaining M4 ports, and M5 promotion remain open.

## DR-0038: Prove Combined Fragment and FIN Ingress in Pulse

**Status:** Accepted (2026-10-21). This M4 task adds a proof-only wrapper.

**Decision:** Add `DNS.Migration.PulseIngress.handle_authenticated_stream_fragment` over the existing Pulse stream operations.
Process fragment data first, then apply FIN when the fragment requests it.
Specify the combined result with the existing shared transition and byte-copy models.
FIN checks the message after the copy, including its DNS transaction ID.
Rejected data can still copy a bounded prefix before the phase becomes Done.
The proof must retain this behavior.

The contract preserves the stream ID, message-array identity, complete input array, and compatible caller resources.
It gives the exact copy footprint and final phase.
Valid phases remain valid.
The contract does not sanitize every representable invalid phase.

**Caller domain:** Require matching stream IDs and sufficient input and message storage.
Require separate ownership for the context, message array, and input array.
The stable contract requires input/message and context/message separation.
Pulse additionally requires separate context and input ownership.
Do not claim equivalence for every Low* aliasing pattern.

Stream identity is a precondition, not a runtime rejection check.
The caller still establishes authentication and transport policy.
The Pulse wrapper does not reproduce the unit authentication or borrow tokens.
It adds no authentication axiom, admission, or external adapter.
Pulse ownership supplies memory permissions, not TLS authentication or callback synchronization.

**Gates and limits:** Require `candidate-ingress-verify` through `candidate-check`.
Keep the new wrapper and its proof clients outside extraction.
Retain stable verification roots, extracted boundaries, and runtime selection.
Check combined fragments, FIN ordering, malformed input, terminal states, empty fragments, and maximum message length.
Require negative clients for aliasing, wrong stream identity, and input bounds.
Extraction, C ABI review, runtime integration, remaining scheduler wrappers, and M5 promotion remain separate tasks.

## DR-0039: Extract the Combined Pulse Ingress Wrapper Through a Standalone C ABI

**Status:** Accepted (2026-10-22). This M4 task adds extraction and a standalone C interface.

**Decision:** Extract the DR-0038 wrapper with the pinned candidate toolchain.
Keep its existing proof contract and required proof clients.
Bundle the wrapper with its stream dependencies in a separate archive.
Use strict extraction diagnostics and native C compilation with warnings as errors.

Expose ingress ABI version 1 through neutral phase/result records and byte-array descriptors.
Keep both context and fragment stream IDs explicit.
Check matching IDs, FIN values, phase representation, capacities, address overflow, and complete-range separation before calling Pulse.
Return canonical Done/code 3 without array mutation on descriptor rejection.
Preserve data-then-FIN order and bounded copies on protocol rejection.

The synchronous adapter uses a separate local context and retains no pointer.
An empty fragment uses local empty input.
The full message-capacity requirement remains in force for empty FIN.
Truthful allocation bounds, exclusive access, and transport authentication remain caller obligations.

**Evidence requirements:** Compare the neutral interface with the actual candidate wrapper and the actual stable combined wrapper.
Test full byte effects, input preservation, guards, context identity, malformed input, empty FIN, and maximum message length.
Keep invalid descriptors outside the oracle domain.
Require source/product manifests, exact archive membership, exact exports, and a runtime-symbol allowlist.
Require the standalone candidate tests and stable comparisons in CI.

**Trust and limits:** The new C adapter remains unverified.
The stable comparison includes a generated stable bundle only in a test translation unit.
It adds no production mock, F* admission, or authentication assumption.
Tests support correspondence under separate storage, not every aliasing pattern in the older contract.
Keep stable extraction roots, all five runtime lanes, and toolchain pins unchanged.
Runtime integration, remaining M4 ports, and M5 promotion remain open.
See [the ingress ABI review](PULSE_INGRESS_C_ABI.md).

## DR-0040: Integrate Combined Pulse Ingress in a Separate Runtime Lane

**Status:** Accepted (2026-10-23). This M4 task adds the sixth opt-in runtime lane.

**Decision:** Extend the worker lane with combined fragment and FIN dispatch.
Require all worker-lane feature flags when selecting combined ingress.
Link the checked ingress archive instead of the separate stream archive.
Keep the default lane, five earlier lanes, and toolchain pins unchanged.

Carry FIN on the final nonempty MsQuic receive buffer.
Use an empty combined fragment for FIN without data.
Require an empty queue before copying into reusable input storage.
Dispatch each copied fragment synchronously.
Record accepted FIN and ignore duplicate FIN notifications without repeating the response.

Check the complete input allocation before copying.
Exclude callback source bytes, runtime metadata, queue storage, adapter storage, and complete response/send allocations.
Keep pending-stream guards and the existing send identity, replay, release, and teardown rules.
Permit unrelated ingress while a send is pending, with response service deferred.

**Compatibility:** Keep the earlier empty-FIN rejection for an inconsistent ReadingMessage state whose current and expected counts are equal.
The raw combined wrapper can advance that state when it processes empty data first.
The runtime adapter explicitly rejects this case without changing the standalone ABI or F* contract.
This exception concerns an invalid phase, not a normally reachable complete-message state.

**Required evidence:** Check compiled shell, adapter, runtime, and queue references.
Require baseline comparisons, queued-event tests, callback tests, and live MsQuic exchange.
Keep the independent runtime build free of legacy generated headers, objects, and compatibility stubs.
Require the extracted combined wrapper and reject the separate stream implementation.
Retain all earlier integration gates in CI.

**Trust and limits:** The C compatibility check, storage checks, event mapping, and callback flags remain unverified.
Tests observe the actual ingress ABI through wrappers that do not replace its algorithm.
The dedicated callback fixture uses a fake MsQuic API.
The live fixture retains test-only credentials.
This task adds no F* assumption, admission, authentication theorem, or concurrency theorem.

See [the ingress integration review](PULSE_INGRESS_INTEGRATION.md).
Remaining imperative ports and M5 promotion remain open.

## DR-0041: Prove Guarded Ingress During a Pending Send

**Status:** Accepted (2026-10-25). This M4 task adds a proof-only operation to the sealed send interface.

**Decision:** Add `ingress_while_pending` with a checked implementation.
Keep the pending response and reserved connection sealed at the public boundary.
Require a caller-supplied target that is the first active match for the fragment ID.
Require matching message storage, bounded input, and separate array ownership.
The operation does not search or allocate streams.

Reject the reserved stream ID without changing any resource.
This guard also rejects a different context with that ID.
For other IDs, call the existing combined ingress operation.
Preserve its exact byte effects, input bytes, stream identity, and conditional phase validity.
Return `None` for reserved-ID rejection and `Some phase` after ingress.
A `Some Done` result can include the bounded copy required by the protocol model.

Preserve the full pending response array, descriptor, generation, reserved context, table order, and connection metadata.
Update only the selected context's phase and its message bytes.
Return the updated context snapshot inside the sealed reservation.
Later matching completion must retain unrelated context updates.

**Gates:** Mark the operation and its specification helpers `noextract`.
Require the new proof clients through `candidate-send-verify` and `candidate-check`.
Keep clients outside extraction and reject proof-only ingress exports from the send archive.
Retain all earlier proof, extraction, and runtime gates.

**Trust and limits:** This task adds no assumption, admission, mock, or C adapter.
It does not prove the current C shadow-state mapping or select the new operation at runtime.
The raw combined semantics remain distinct from the runtime's empty-FIN compatibility check for inconsistent body states.
Authentication, serialized access, truthful transport release, and callback routing remain external obligations.
The C ABI, default lane, six opt-in lanes, and toolchain pins remain unchanged.

Next review extraction and the C boundary before selecting this operation in the runtime.
Remaining M4 ports and M5 promotion remain open.

## DR-0042: Extract Guarded Ingress Through the Send ABI

**Status:** Accepted (2026-10-25).

**Decision:** Extract `ingress_while_pending` through the existing send bundle.
Keep its specification helpers and proof clients outside extraction.
Bundle combined ingress as private helpers to avoid duplicate exports across archives.
Add `ism_pulse_send_ingress` to send ABI version 2.
Retain existing record layouts and operations.
The artifact manifest retains format version 1 and hashes the versioned header.

Require a pending session and select the first active context with the requested ID.
Use the session's persistent context and message storage.
Reject missing IDs without allocation.
Let the generated guard reject every reserved-ID target, including duplicate contexts.
Return REJECTED for idle, missing, or reserved-ID cases.
Return INVALID for malformed input or output descriptors.
Preserve state, bytes, and output on rejection.
Return ACCEPTED with the resulting neutral phase after ingress.
A Done phase can include a bounded protocol copy.

Check full input and output ranges against session metadata, control storage, all message arrays, and the full pending response.
Check input/output separation, lengths, alignment, address overflow, and FIN representation.
For zero input length, use local storage and ignore the input descriptor.
Update the selected phase in persistent metadata after success.
Preserve table order, reserved context, response bytes, descriptor, and generation.
Later matching completion must preserve unrelated ingress changes.

**Gates:** Require direct generated comparisons and neutral ABI regressions in `candidate-check`.
Require both guarded ingress exports in the archive.
Reject exported ingress helpers and unexpected dependencies.
Reject guarded ingress calls in existing compiled runtime selections.

**Trust and limits:** The C adapter remains unverified.
Numeric range checks do not establish allocation liveness, truthful capacities, exclusive access, or authentication.
The boundary follows raw combined semantics, including empty FIN on inconsistent body states.
The runtime's compatibility check remains a separate integration obligation.
Truthful transport release, callback routing, namespace retirement, and the live-shell shadow mapping remain external obligations.
This task adds no F* assumption, admission, or mock.
Runtime selection and toolchain promotion remain separate tasks.

## DR-0043: Select Guarded Ingress During Pending Sends

**Status:** Accepted (2026-10-26).

**Decision:** Add a seventh opt-in lane through `pulse-guarded-ingress-integration-check`.
Require the combined ingress, worker, send, response, table, and stream selections.
Use separate output directories and the `ISM_USE_PULSE_GUARDED_INGRESS` flag.
Route pending data and FIN through `ism_pulse_send_ingress`.
Retain the existing combined ingress path when no send is pending.

Require matching table order, active IDs, message identities, capacities, and phases before pending operations.
Copy only the successful ingress phase from the persistent session to the selected live context.
Retain guarded open/close and exact reserved-context completion.
Keep worker response creation deferred during pending sends.
Reject inconsistent live/session metadata without repair or overwrite.

Add send ABI version 3 with `ism_pulse_send_check_input`.
This C operation checks full input ranges against session metadata, control storage, message arrays, and the full pending response.
It reads metadata without reading or writing input bytes.
Require this check before receive copies and before opening a stream for nonempty pending ingress.
Retain queue, source, adapter, response, and send-buffer checks.
The check establishes no F* ownership resource and remains trusted C.

Preserve empty-FIN rejection when body counters are equal.
For a pending send, reject before the generated call and preserve both phase copies.
The idle path retains its earlier transition to Done.
Thus rejection and bytes agree, but the pending branch retains the inconsistent phase instead of changing it to Done.
This exception applies to inconsistent body states and does not claim full state equivalence for them.
The MsQuic callback still reports a protocol error and requests connection shutdown.

**Gates:** Require compiled references to the guarded adapter, neutral ingress operation, and input check.
Reject direct calls from runtime objects to the generated guarded entry point.
Retain the earlier selection guards for the six previous lanes.
Require independent runtime dependency checks, observed ABI tests, differential checks, and live MsQuic exchange.
Add the seventh lane to CI and retain its artifacts.

**Trust and limits:** No F* proof, admission, or assumption changes.
The new descriptor check and stricter live/session mapping remain unverified C.
Tests use linker wrappers and a fake send callback to observe the real ABI.
They do not replace the production ingress algorithm.
Authentication, serialized access, truthful capacities, transport release, callback routing, and namespace retirement remain external obligations.
Remaining M4 ports and M5 promotion remain open.

## DR-0044: Share the DNS parser model with the Pulse buffer adapter

Keep the byte parser, subset selection, and snapshot specification in `DNS.Protocol.ParserModel`.
The stable adapter and the Pulse adapter use the same ordered selector.
The stable adapter maps each selected kind to the existing EverParse check.
The Pulse adapter takes a callback for the selected kind.
Its contract relates the callback result to a decision on the exact input prefix and requires preservation of the entire array.

Both adapters return `None` if the input falls outside the supported subsets or the validator rejects it.
After validator acceptance, the parser returns the pure parser result, including possible rejection.
The Pulse proof gives no semantic guarantee about an external validator.
The candidate gate checks the parser and serializer regressions and the Pulse proof clients.
Production use of the Pulse parser still requires a reviewed validator bridge and C extraction.

## DR-0045: Compare both extracted parsers through EverParse

The candidate extracts the parser and the validator call descriptor.
The stable compiler extracts its own parser as a comparison.
Each test executable uses the generated header for its parser.
The standalone C test calls the generated EverParse wrappers from both parsers.
The test records the wrapper name, arguments, input offset, length, and return code.
It compares every packet field and checks the full input allocation after each call.

KaRaMeL reports warning 15 for lists and mathematical integers.
The payload adapter copies the list into contiguous storage.
The test allocator frees all payloads and list nodes after each parse.
The earlier recursive calls used stack space in proportion to input length.
Require a production allocation policy and a stack bound before runtime integration.

## DR-0046: Bound memory for the Pulse parser

Use a caller-owned workspace with a 2 MiB ceiling per parse.
Limit the entire native call chain to 64 KiB. Preserve the shell input limit of 65,535 bytes.
Return resource exhaustion separately from parser rejection. A packet borrows its workspace until the caller releases it.
The earlier recursive input copy exceeded the stack ceiling at the largest input size.
Runtime integration requires an implementation that meets the [parser resource contract](PULSE_PARSER_RESOURCES.md).

## DR-0047: Recover from parser workspace exhaustion at the C boundary

Compile the standalone Pulse parser and payload adapter with the same bounded allocator.
Keep the packet root and all dynamic fields in caller storage until release.
Use a synchronous, thread-local recovery scope because the generated allocation hook cannot take a context.
An allocation failure restores the workspace cursor and returns a distinct status.
Review every callee for cleanup obligations before runtime integration.
The earlier recursive byte count exceeded the native stack limit. See [the resource contract](PULSE_PARSER_RESOURCES.md).

## DR-0048 Check the native stack for each parser release build

Use the Pulse runtime compiler flags for the standalone parser on x86-64 Linux.
Link the parser and the shell with the same EverParse error hook. The wrapper reports rejection, so the hook needs no side effects.
Require eager binding and include the reviewed glibc recovery paths in the [stack calculation](PULSE_PARSER_RESOURCES.md).
Do not register cleanup handlers between the recovery point and the allocator.
Repeat the review if the target, compiler, flags, library, callbacks, or recursion limits change.
Check the final server binary before deployment. The standalone check cannot establish the stack available to the caller.

## DR-0049 Preserve the 2 MiB limit and report parser exhaustion separately

Keep the 65,535-byte input limit and the 2 MiB workspace per parse.
The original extraction could exhaust that workspace on a packet that the stable parser accepts.
Before DR-0050, a 9,765-byte compressed TXT answer exceeded the limit by 104 bytes.
Do not reject larger packets by length alone. Do not treat resource exhaustion as a DNS format error.
Require full workspace coverage before claiming the same acceptance as the stable parser.
See [the allocation formulas and tests](PULSE_PARSER_RESOURCES.md#workspace-coverage-on-x86-64-linux).

## DR-0050 Scan DNS name offsets within the original byte list

Use the record data length to set an exclusive end position for the wire scan.
Skip the label and payload bytes in the original list. Keep the original scan as an F* proof model.
Require the same ordered offsets for every message, including malformed input.
Check the generated call graph for byte splits and measure the workspace after extraction.

This change reduced the cost of the 9,765-byte example. It extended coverage through 17,020 bytes on the reviewed x86-64 build.
A 17,021-byte TXT answer still exceeded 2 MiB by 88 bytes before DR-0051.
The F* proof covers the offsets. The [native resource limits](PULSE_PARSER_RESOURCES.md) depend on the compiler and target.

## DR-0051 Check TXT and OPT prefixes and copy record data once

Check each TXT string and OPT option within the declared record length. Keep the option parser for callers that need decoded options.
Copy only the declared payload into the packet. Keep the rest of the input available for later records.
Reject impossible lengths for records with names before splitting their payloads.
Require F* agreement with the previous results for each change.

The standalone parser uses a trusted C implementation of the prefix copy.
The reviewed x86-64 Linux allocation bound covers accepted packets through the 65,535-byte input limit within 2 MiB.
Keep exhaustion separate from rejection. Repeat the [resource assessment](PULSE_PARSER_RESOURCES.md) when the extraction, target, or allocator changes.

## DR-0052 Check the Pulse parser in the live MsQuic loopback server

Use the guarded ingress path for this optional check on x86-64 Linux. Keep the existing default build.
Limit this path to one live 2 MiB workspace per process. Release the packet before the minimal worker builds the response.
For each call, require 64 KiB for the parser and reserve another 16 KiB after excluding the thread guard.
If the worker cannot obtain storage or establish the available stack, leave the response unchanged and send nothing.

Check the linked parser and the library builds in the executable that runs the loopback exchange.
The stack measurement applies to that callback. Repeat the [checks](PULSE_PARSER_RESOURCES.md#live-msquic-loopback) for each deployment executable.

## DR-0053 Derive shell ingress results from the shared stream model

Use the shared F* model for shell result codes and the empty FIN guard.
The stable proofs relate all six phases to the model. The Pulse dispatch wrappers return the code for the updated phase.
The stable contracts now specify the exact data copies and the updated context for direct and scheduled calls.
Keep the existing caller requirements. Pulse requires separate ownership of the context, message, and input.

An empty fragment can advance a body phase with equal counters before FIN. Separate FIN rejects that phase.
Use the guard only for empty FIN in the shell. The idle path sets Done. The pending path preserves both phase copies.
Both paths return code 3 without changing message bytes. The raw fragment operation retains its previous behavior.

Require ingress ABI version 2 for the combined and guarded lanes. Keep stream ABI version 1 and send ABI version 3.
C still converts phase records, selects the guard, and controls pending state. These operations remain trusted.

## DR-0054 Use one close contract for reset and send completion

Use `DNS.QUIC.TableModel.close_result` for the stable multiplexer and the Pulse shell dispatcher.
Search only the active slots. If an ID matches, swap the first match with the last active slot.
Decrease the count by one. If the ID is absent, keep the count and order unchanged.
The shell returns 1 in both cases. A completed send and a dropped send have the same effect.

Require table ABI version 2 in each lane that selects the Pulse table.
Keep the raw close operation for callers that need the removal flag.
Use `DISPATCH_CLOSE` for reset and completion by ID when no send is pending.
Keep send ABI version 3. A pending send requires the reserved context and the original ID and generation.
C still selects the operation, maps the table, and updates the shell flags.
See the [table ABI](PULSE_TABLE_C_ABI.md) and [send ABI](PULSE_SEND_C_ABI.md).

## DR-0055 Specify the worker result for the first active match

Use the first active stream with the requested ID. Inspect its phase only after lookup.
If that stream is not ready, leave the response unchanged. Do not search for a later ready stream with the same ID.

Use the same stable implementation for direct and scheduled calls in each worker mode.
The `ProcessingReady` event uses the FORMERR builder and discards the length. The shell wrappers return the length.
Keep the existing buffer requirements. For the question selector, require separate buffers for the exact byte guarantee.

Use `DNS.Worker.ReadyModel` in the stable postconditions and the Pulse proof client.
The client combines Pulse lookup and the phase test for duplicate IDs. It stays outside extraction.
The runtime still trusts C to map the selected context to its message buffer and to enforce the pending send guard.
See the [worker integration review](PULSE_WORKER_INTEGRATION.md).

## DR-0056 Dispatch ready streams in Pulse

Pass the complete table snapshot and stream ID through worker ABI version 3.
Use the same Pulse dispatcher for the direct and scheduled helpers.
Keep the existing single-buffer functions for callers that already have a request.

Pulse searches the active prefix before it tests the phase.
The proof uses a ghost index to describe the first match or the active count on a miss.
The search must return that index. The proof requires ownership of the selected message and a separate response.
The C adapter rejects overlapping or invalid ranges for all four message buffers before dispatch.

The optional parser callback reports acceptance, rejection, or a resource failure.
Pulse selects the response and enforces the zero-ID rule on parser rejection.
A resource failure leaves the response unchanged.
The proof depends on the callback preserving the request. It does not establish parser or validator correctness.

C still maps shell storage to the snapshot and blocks all pending sends.
The stable toolchain and default build remain unchanged.
See the [worker ABI](PULSE_WORKER_C_ABI.md) and [integration review](PULSE_WORKER_INTEGRATION.md).

## DR-0057 Verify the three shell events in Pulse

Keep the sequential event model from `DNS.ShellScheduler`.
The stable data event now exposes the same phase and byte result as the ingress function.
This lets callers reason about the DNS ID after the copy, including a FIN in the same event.

The Pulse event carries ghost snapshots for the resources that each branch needs.
Extraction removes those snapshots. One dispatcher composes the ingress, ready worker, and table close proofs.
The ready event selects FORMERR for the first matching stream in the processing phase.
An earlier match in another phase blocks later matches.
Both send outcomes close by stream ID and preserve the descriptor bytes.

Use the generated union only in the standalone candidate test.
The C caller must supply a valid tag, correct lengths, and exclusive storage.
The dispatcher cannot establish transport authentication, buffer release, or notification identity.
Keep the existing identity and replay tests in the send path for reserved connections.
The runtime still calls separate helpers. This decision changes no public ABI or toolchain pin.

## DR-0058 Verify the full worker with separate request and response buffers

Keep the full worker in the verification build. The stable worker already uses the list parser, zone model, and serializer.
Share these functions with the Pulse worker so both proofs describe the same response bytes.

The first active stream with the requested ID determines the result.
Only the processing phase can produce a response.
A successful copy must preserve the unused tail and match the length and storage in the descriptor.
The reference parser must read the zone response from that exact output prefix.
A failed lookup, an inactive phase, a failed build, or insufficient capacity leaves the output unchanged.

The stable parser guarantees soundness on success. Its contract allows the validator to reject a supported query.
Pulse uses the existing validator callback contract and requires separate ownership of the request and response.
The Pulse loop with an explicit zone root returns the descriptor for inspection.
The default loop keeps the test zone and discards the descriptor.

Keep the minimal worker ABI and runtime selection unchanged.
The full worker still needs a resource budget and an extraction review for list processing, zone storage, and recursive copies.
The proof covers neither transport submission nor concurrent access.

## DR-0059 Share the sequential cache model between Low* and Pulse

Keep one definition of lookup, TTL aging, and insertion for both implementations.
Specify the results and memory effects of the stable shard wrappers without changing their preconditions.
Use the first slot of the first active shard. A miss ends the search.
This preserves the existing behavior even if a later slot contains a valid answer.

Require exclusive ownership of the Pulse table and the entry array of the first active shard.
An empty table needs no entry ownership.
A successful insertion replaces slot zero and preserves the other slots.
A rejected insertion preserves the contents of the array.
The caller supplies monotonic time and the authority zone.
The suffix rule and the serializer's record requirements do not establish a complete resolver policy.

Keep both caches in the verification build. Neither extraction path includes the cache.
The stable Steel permission remains a unit value.
Concurrent access requires a separate protocol for shard selection, synchronization, and shared ownership.

## DR-0060 Track both proof builds and keep the full worker outside extraction

Record verification and extraction separately for each compiler in the [inventory](PULSE_MIGRATION_INVENTORY.md#m4-inventory-review).
Reject missing local dependencies and imports of LowStar, HyperStack, or Steel in candidate roots.
Keep stable adapter regressions alongside the shared model tests.
Use the protocol model's big-endian decoders for the single-entry binary zone parser.

Keep the minimal worker in the runtime. The full worker needs a zone representation that C can compile and initialize.
Its zone and response data need explicit lifetimes and resource limits.
The parser workspace bound covers only the parser.
Full worker deployment extends the scope of the existing runtime.

Retain the arithmetic compatibility functions while the release parser uses them.
Remove empty imports separately from the unused security models.
Preserve the proof and symbol inventory for rollback before retiring any interface.
Keep the stable toolchain pins and runtime selection unchanged.

## DR-0061 Retire three empty interfaces and retain the stable cache permission

Remove the unused imports of `Steel.Memory` and `Steel.ST.Util` from both workers, the multiplexer, and stream mapping.
Remove `EverCrypt.Helpers` and `Spec.Agile.Cipher` from `DNS.Security.Context`.
Preserve the algorithm choices and the context record. The record gives no thread safety guarantee.

Retire `Steel.ST.Util`, `EverCrypt.Helpers`, and `Spec.Agile.Cipher` from both stable build lists.
They declared no functions, types, or proof obligations.
Keep `Steel.Memory` for `DNS.Cache.Sharded` and preserve the generated `Steel_Memory.h`.
The unit permission still supplies no protection against concurrent access.

Keep the gateway, handshake, and their two abstract interfaces until the separate review of proof coverage and linked symbols.
See the [comparison and rollback instructions](PULSE_MIGRATION_INVENTORY.md#empty-interfaces-and-rollback) for the previous build at `068aab6`.

## DR-0062 Retire the unused gateway and handshake models

Remove `DNS.Security.Gateway` and `DNS.Security.Handshake` together with `EverCrypt.AEAD` and `EverCrypt.Cipher`.
The models had no local callers. Their proof obligations covered sequential memory effects and call preconditions.
Neither model established authentication. The [retirement record](PULSE_MIGRATION_INVENTORY.md#retired-security-models) describes the lost proof coverage and rollback.

Keep `DNS.Security.Context` as a data type in the stable build.
Keep the shell responsible for authenticated stream delivery under DR-0011 and DR-0012.
The stable and Pulse ingress contracts rely on the caller for authenticity.
Preserve the MsQuic tests and the existing runtime selection.

Remove stale generated headers before extraction.
Reject retired names in the generated C files, headers, and smoke binaries that link the extracted shell.
Use `3e6b5f3` to reproduce the previous proof and extraction inputs.

## DR-0063 Isolate the Pulse build and select guarded ingress for M4

Use the [isolated candidate build](PULSE_MIGRATION_INVENTORY.md#isolated-candidate-and-runtime) to test the M4 proof and C inputs.
Include the pure security context in both proof builds. Keep its extraction in the stable build.
Start without checked files and copy only candidate F* sources into the build directory.
Require proof outputs for every candidate source and interface.
Preserve the comparison hashes from the full checkout and all seven mixed integration tests.

Select guarded ingress and the minimal question and FORMERR worker for the independent runtime.
Keep the parser server optional. Its stack evidence applies only to the measured platform and binary.
Limit arithmetic compatibility functions to the parser targets. Retain the conversion that the stable parser calls.
Remove the unused multiplication helper and exclude link test objects from the independent MsQuic callbacks.

The full worker and sequential cache retain their proofs. The server still excludes both.
The shell dispatcher has a standalone C test. The server still calls separate operations.
EverParse retains its separate compiler, validator, and adapter test.
The C adapters and the caller obligations for authentication, exclusive access, and send notifications remain trusted.
Keep the stable pins and defaults until M5. Revision `d05154d` restores the previous build and comparison targets.

## DR-0064 Promote Pulse for the minimal runtime

Accepted on 2026-12-28 for the existing sequential contracts. This completes M5 from DR-0017.

Use F* `v2026.09.13`, the bundled KaRaMeL compiler, and Z3 `4.13.3` from the [lock](../migration/toolchain.lock).
Use the separately pinned EverParse generator and MsQuic from [the Low* image](../Containerfile.lowstar).
Select guarded ingress, table operations, response framing, send ownership, and the minimal worker for the default C and MsQuic tests.
Keep the shell dispatcher test separate. Keep the full worker, cache, and optional full parser outside this runtime.

Require the Pulse build, the isolated proofs, the Low* baseline, and all seven mixed comparisons in CI.
Keep the previous toolchain and its output directories available for [rollback](PULSE_MIGRATION_INVENTORY.md#m5-promotion).
Use separate output directories for the compiler bundles. Rebuild all shell objects when you switch implementations.
Keep the latest-release and Rust experiments independent.

The [review](PULSE_MIGRATION_INVENTORY.md#m5-promotion) found higher CPU costs and larger event and connection records.
Accept those costs for the prototype. Measure the deployment workload before selecting a production configuration.
The [trusted boundary](THREAT_MODEL.md) includes the C adapters, callback order, and validator decisions.
The tests establish no end-to-end equivalence or concurrency guarantee.

## DR-0065 Keep the fixed-width Rust pilot experimental

Accepted on 2026-12-29. This updates the Rust assessment in DR-0014. DR-0064 still selects the C runtime.

Keep the original natural number model as the specification.
Extract a Pulse reference update over the same 32-bit state as the value pilot.
F* proves that both transitions agree on the decision and the next state for every representable input.
The proof also covers counters above capacity. The model accepts a zero-length fragment even in a closed state.

Use cross-module inlining and bundle `Pulse.Lib.Pervasives` with the reference module.
With `--no_cmi`, KaRaMeL reported a missing `Pulse.Lib.Reference.op_Bang` implementation.
With inlining, the original pilot still failed the strict machine integer check.
The 32-bit pilot needs no replacement primitive or exception for translation errors.

Keep the [experimental C interface](UNVERIFIED_SHELL.md#pulserust-migration-abi) by value.
The Rust wrapper supplies a one-element mutable slice for the duration of the call.
The wrapper and the translation remain outside the F* proof.
Require separate evidence for the real stream contract and shell integration before any Rust promotion.

On x86-64 Linux, `make pulse-rust-smoke` passed with F* `v2026.09.13` and `v2026.05.10` and Rust `1.95.0`.
The Rust test covered 1,372 combinations of counters, lengths, and phase codes.
Both the Rust test and the C caller detected an inverted decision in a temporary copy of the generated reference function.

## DR-0066 Extract the stream operations with separate Rust borrows

Accepted on 2026-12-30 for the experimental Rust tests. DR-0064 still selects the C runtime.

Direct extraction of `DNS.Migration.PulseStream` with the pinned compiler produced Rust that failed to compile.
The generated handlers tried to move a context with a mutable slice out of another slice (`E0508`).
The data dispatcher also referenced a missing `crate::lowstar::ignore` helper (`E0433`).
Aggressive inlining did not resolve either error.

Use [separate Pulse entry points](../migration/DNS.Migration.PulseStreamRust.fst) for the Rust experiment.
Pass the stream ID and phase by value. Borrow the message separately from the input.
Return the original ID, the next phase, and its shell code.
Reuse the existing model, `PulseStream.copy_range`, and `PulseStream.data_result`.
Verify this module with the candidate. Keep its extraction separate from the C runtime.

On x86-64 Linux, F* `v2026.09.13` verified the stream proof and Rust `1.95.0` compiled the generated code without edits.
Six Rust tests passed. The [comparison](UNVERIFIED_SHELL.md#experimental-rust-stream) matched the C implementation in 1,071 cases.
Both test suites detected two temporary changes. One ignored the low DNS ID byte. The other changed each copied byte.
These results cover separate data and FIN calls. They provide no proof of compiler correctness or shell integration.

F* `v2026.05.10` failed at the existing `PulseStream.copy_range` call before Rust extraction.
Its `FStar.SizeT.uint32_to_sizet` requires `fits_u32`. The pinned release also accepts a proof that the individual value fits.
Keep the pinned compiler and the existing buffer contracts.

## DR-0067 Check stream arguments at the Rust library boundary

Accepted on 2026-12-30 for the experimental stream interface in DR-0066.

Keep the generated module private in the [Rust library](../migration/rust/pulse_stream.rs).
Use safe Rust borrows for separate message and input storage.
Check the slice lengths and the 16-bit bound on each expected message length before dispatch.
Accept every 32-bit current count. The F* model defines the behavior for counts at or above the expected length.

Return a `DispatchError` without changing the message if an argument violates the contract.
Return `Ok(Dispatch)` for a completed call, including a protocol rejection that copied a bounded prefix.
Keep phase transitions, DNS ID decisions, and copying in the generated code.

Use the same library for the Rust tests and the comparison with Pulse C.
The wrapper and the translation remain outside the F* proof.
The caller still supplies authenticated data and the matching stream identity.
Keep the C runtime from DR-0064 and the Rust promotion criteria from DR-0014.

## DR-0068 Test the Rust stream ABI in the C shell

Accepted on 2026-12-30 for the experimental stream test only.

Use [stream ABI version 1](../migration/c/ism_pulse_stream.h) for separate data and FIN calls in the test.
Link the [Rust adapter](../migration/rust/pulse_stream_ffi.rs) in place of the C stream library only in the experimental binaries.
Keep raw pointer conversion in a separate crate. Keep the prohibition on unsafe code in the library from DR-0067.
Check the generated source digest before building the adapter. Repeat the [review](UNVERIFIED_SHELL.md#rust-stream-review-under-dr-0014) if the output changes.

On x86-64 Linux, Rust 1.95.0 and GCC 16.1.1 linked the test with the pinned F* bundle.
The C caller matched Pulse C on all 1,020 data calls and 51 FIN calls, including the complete message buffers.
The shell test used the Pulse C table and send libraries. It exercised two streams during a pending send.
The default Pulse checks, candidate checks, and Low* baseline checks passed.

Keep Rust experimental under DR-0014. The test stops at the shell and uses separate calls.
The default path also checks combined fragments and input overlap with the pending response and other message buffers.
The optional CI job runs the stream test separately from `pulse-rust-smoke`.
Release coverage and live callback tests for Rust remain open. DR-0064 still applies.

## DR-0069 Compare combined Rust ingress with guarded Pulse C

Accepted on 2026-12-30 for the optional Rust experiment. DR-0064 still selects the C runtime.

Use [PulseIngressRust](../migration/DNS.Migration.PulseIngressRust.fst) to compose data and FIN under the existing `PulseIngress.fragment_result` contract.
Expose both Rust modules in one KaRaMeL bundle. Review the generated output before changing its digest.
Keep the shell guard for empty FIN separate from the raw operation.
A body with equal counters can otherwise enter processing on empty FIN.

The send library calls its own ingress function during a pending send.
In the test build only, redirect that call through a [C adapter](../migration/rust/pulse_pending_adapter.c) to the generated Rust operation.
Use the C session for range checks, stream selection, reservation identity, and updates to the table.
Keep the generated C operation as the reference for the comparison.

The Rust proof covers the fragment and rejection for the supplied reserved ID.
It excludes the C adapter, the session, and the link between the actual reservation and that ID.
The [shell tests](UNVERIFIED_SHELL.md#combined-rust-ingress-during-a-pending-send) exercise this link. They do not prove it.

On x86-64 Linux, the comparison passed 6,208 ingress cases and 1,475 fragment and descriptor checks during pending sends.
Both shell builds passed the frame split, overlap, completion, drop, and replay tests.
Keep Rust experimental until the remaining DR-0014 criteria have evidence.

## DR-0070 Test Rust ingress with live MsQuic callbacks

Accepted on 2026-12-31 for the optional Rust experiment. DR-0064 still selects guarded Pulse C for the default runtime.

Use [a separate build](../migration/rust_runtime.mk) for `make pulse-rust-runtime-check`.
Keep the pinned F* bundle and use the same MsQuic and EverParse inputs as the default build.
Run the capacity pilot, the stream comparisons, and the seven runtime tests.
Keep the shell, worker, validator, and send session in C. Substitute the Rust ingress operations from DR-0069.

The C send object also defines a function for fragments during a pending send.
Compile it with separate function sections for the runtime experiment. Discard unused sections at link time.
Reject a runtime binary if it retains that C function, the C ingress module, or the separate stream operations.
Keep the C reference in the comparison tests.

The [live test](UNVERIFIED_SHELL.md#live-msquic-callbacks-with-rust-ingress) checks each fragment during the callback.
It requires the exact query, one FIN, the processing phase, the exact response, and send completion.
Use the separate guarded tests to check the Rust path during a pending send.
The live test covers one stream. The C adapters and callback lifetimes remain outside the proof.

On x86-64 Linux, the local test used Rust 1.95.0 and the pinned F* bundle.
The live exchange passed with a 35-byte query, one FIN, and a 35-byte response.
All 133 guarded runtime comparisons passed. Both the Pulse and Low* builds passed `make check` with existing warnings.
The local workflow dry run passed.

Keep the job optional on scheduled and manual runs. Retain the log and build evidence under the commit ID.
Require successful hosted results for the same commit before any promotion under DR-0014.
A local run or a workflow dry run alone cannot satisfy that requirement.

On 2027-01-01, [the hosted review](UNVERIFIED_SHELL.md#hosted-run-on-2027-01-01) for `0e8d711` established that the pinned Rust, Pulse, and Low* tests passed together.
The separate probe of F* `v2026.12.20` reported three failures. Keep guarded Pulse C as the default under DR-0064.
The hosted tests did not establish equivalent release coverage. DR-0071 addresses temporary coexistence for the experiment.

## DR-0071 Limit Rust coexistence to one test run

Accepted on 2027-01-01 for the local experiment under DR-0014. DR-0064 still selects guarded Pulse C.

Use separate binaries behind the existing shell adapter. Keep the Rust trial on loopback.
Limit the trial to one invocation of `pulse-rust-runtime-check` per review, with a one-hour limit on the Rust container.
End the trial on completion, failure, or timeout. Never transfer live connections, buffers, or callbacks between implementations.

Run the [rollback check](../README.md#rehearse-a-rollback-from-rust-to-guarded-pulse-c) from a single Git archive.
Use a fresh directory and the default image for `make check`, even after a Rust failure.
Check the test commands and defined symbols for all seven runtime binaries in each successful build.
Require both builds to pass for a successful comparison. Report the C result separately.

The [procedure](UNVERIFIED_SHELL.md#rust-coexistence-and-rollback) covers build selection and recovery in the prototype.
Keep the independent hosted checks from DR-0070. This decision permits no production deployment or automatic fallback during a callback.

On 2027-01-01, the local check passed on x86-64 Linux for [`ac8b654`](https://github.com/dawud/ism/commit/ac8b6545ee921dbd139221db4ebe043bfe12d92d).
Rust processed the live 35-byte query with one FIN. Both builds passed 133 guarded ingress comparisons and all seven runtime tests.
The clean C build passed `make -j2 check` with the [existing warnings](PULSE_MIGRATION_INVENTORY.md#warnings-and-resource-use).
The symbol checks found no Rust ingress in the seven C binaries.

## DR-0072 Prove agreement with the generated DNS header parser

Accepted on 2027-01-02 for Phase 1.

Use the F* compiler from EverParse to verify the shared reference model and the [header proof](PARSER_EQUIVALENCE.md#generated-header-correspondence).
Keep the compiler cache in the EverParse output directory for each build.
Use the generated parser definition directly so a change to the grammar can invalidate the proof.
Keep the proof out of the C extraction sets.

Distinguish parser agreement from the contract of the generated validator.
Preserve the exception for action errors in that contract.
Test the C validator and wrapper in both builds. Keep the runtime wrapper in the trusted boundary until a proof covers its return value.

## DR-0073 Use the worker scan to prove uncompressed question agreement

Accepted on 2027-01-02 for Phase 1.

Use the [worker eligibility rule](PARSER_EQUIVALENCE.md#generated-question-correspondence) to select the question slice and QNAME length.
Keep the shared worker model and the reference parser in the EverParse verification step.
Prove agreement with the generated parser for those inputs. Keep the generated label representation private to the proofs.

Keep the error exception from DR-0072. The generated validator can accept a prefix of a larger input.
The worker requires the question to end at the declared request length.
Keep the C wrapper and the worker adapter in the trusted boundary. This proof changes no runtime behavior.

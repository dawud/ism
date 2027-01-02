# Threat model and trusted-boundary inventory

This is a prototype with conditional component proofs. It does not establish end-to-end DNS correctness, race freedom, cryptographic security, constant-time behavior, or deployment safety.

The [M5 build](PULSE_MIGRATION_INVENTORY.md#m5-promotion) selects guarded Pulse ingress, the pending send guard, and the minimal worker.
The earlier reviews use “stable” for the Low* comparison and “candidate” for Pulse.
The default runtime now depends on the unverified C adapters for table operations, combined ingress, response framing, send receipts, and worker dispatch.
The selection and symbol tests detect incorrect linkage. They cannot establish that C supplied the Pulse ownership resources.
The change adds no F* admission, assumption, or production mock.

## Current protections and limits

| Threat | Implemented protection | Limit |
| --- | --- | --- |
| Malformed wire input | Guarded Pulse framing, bounded scan, and EverParse validation | The minimal responder handles a subset of DNS. The full parser runs in separate tests. |
| Stream confusion | Active/available slot swap, allocation preservation contract, zero-ID check, exact length plus FIN before processing | Requires disjoint caller-owned storage and serialized calls |
| Cache poisoning | Case-insensitive label-suffix check at insertion, record-shape check | Not complete recursive response validation, DNSSEC, ranking, or referral policy |
| Expired cache answers | Lookup rejects expiry and decreases returned TTL | First-slot cache only; trusted monotonic time; no negative cache |
| Transport tampering / spoofing | MsQuic and configured TLS provider | Entire authentication/crypto/transport boundary is trusted here |
| Resource exhaustion | Local buffer capacities, parser fuel, CNAME hop limit | No global CPU/memory/connection/concurrent resource theorem |
| Timing / traffic analysis | No established protection | No constant-time cache, jitter, bucketization, or automatic padding policy |
| Repudiation / quantum attacks | No established protection | No verified logging, hybrid KEM, ML-DSA, or PQC workspace invariant |

The standalone Pulse parser has two allocator configurations. The comparison allocator owns a global list of test allocations.
The bounded adapter trusts truthful capacities, exclusive workspace ownership, and synchronous recovery through generated C.
The full 2 MiB workspace covers accepted packets through 65,535 bytes on the reviewed x86-64 Linux build. See DR-0051.
The calculation depends on the generated code and the target layout. It does not cover every malformed input.
Handle exhaustion separately from rejection, including when a caller supplies less storage.
The standalone parser uses at most 31,160 bytes of native stack in the reviewed x86-64 Linux release build.
The bound assumes eager binding, the reviewed glibc build, and no cleanup handlers between the recovery point and the allocator.
Check these conditions and the available stack again in the final server. See DR-0048.
See [the parser resource contract](PULSE_PARSER_RESOURCES.md).
The optional MsQuic loopback server checks the same bound and measures the stack available before each parser call.
One live workspace limits parser storage in this path. A busy workspace can prevent a response. See DR-0052.

## Trusted-boundary inventory

Keep this inventory current when assumptions, mocks, interfaces, or adapters change.
DR-0062 removed the [gateway and handshake models](PULSE_MIGRATION_INVENTORY.md#retired-security-models) and their abstract EverCrypt calls.
No surviving proof used those calls. The shell still trusts MsQuic, its configuration, and its TLS provider.
The loopback client disables certificate validation. Its tests supply no evidence of peer identity.

DR-0063 restricts the [isolated build](PULSE_MIGRATION_INVENTORY.md#isolated-candidate-and-runtime) to candidate F* inputs.
The inventory, build scripts, toolchain, and manifest tools remain trusted.
The manifest tools read stable comparison files to detect stale inputs. The build directory provides no protection against a malicious tool.
The selected runtime still trusts the C adapters, EverParse validator, and callback order.

| Boundary | What is trusted or incomplete | Required closure |
| --- | --- | --- |
| F*, Pulse, Z3, libraries, extraction, C compiler/runtime | Proof checking, Pulse elaboration/library contracts, and Low*/KaRaMeL translations; generated C is not independently verified. Warning-15 GC/list extraction debt remains. CompCert is not in the build. | Audit/pin dependencies, reduce extraction debt, retain extraction and C gates |
| Local `spec/*.fsti` | Abstract declarations are trusted contracts even without `admit`. Real imported Low* contracts do establish sequential bounds/liveness, but do not strengthen weaker local interfaces automatically. | Review each interface against linked implementation |
| MsQuic / TLS / OS / hardware | Authentication, certificate policy, encryption, address validation, flow control, socket I/O, timers, ordering, and machine behavior | Audit configuration and integration; no local crypto theorem |
| Unit authentication/borrow tokens | `msquic_authenticated` and `msquic_stream_borrow` are `unit`, not unforgeable authentication or ownership capabilities | Caller must establish the documented preconditions |
| EverParse C wrapper and adapter | The [header](PARSER_EQUIVALENCE.md#generated-header-correspondence) and [question](PARSER_EQUIVALENCE.md#generated-question-correspondence) proofs cover the generated F* parsers. The validator contracts permit an action error. The runtime contracts leave the wrapper results unspecified. The handwritten `EverParseGenerated` model cannot establish those results. | Prove agreement for the packet validators and their C wrappers. The tests use a separate error callback that calls `EverParseDefaultErrorHandler`. |
| General buffer parser | Accepted values match the pure parser on the exact input prefix. The validator can reject a supported packet. | The signature test covers all 23 declarations. It cannot establish validator equivalence. See the [parser contract](PARSER_EQUIVALENCE.md). |
| Parser arithmetic and payloads | The optional server uses ten functions from `shell/link_krml_compat_stubs.c`. The stable parser also calls `FStar_UInt32_v`. Both use `migration/c/parser_support.c`. | Trust the C helpers for bounds, integer ranges, payload copies, and workspace lifetime. The minimal runtime excludes them. See [the caller review](PULSE_MIGRATION_INVENTORY.md#compatibility-and-security-callers). |
| Compression model | Structural name-offset scanner excludes non-name fields; chains decrease and names are bounded. Standalone generated validators do not establish contextual target provenance. | Extend supported contexts and prove grammar-wide scanner/parser correspondence |
| Serializer / raw RDATA | Successful packet serialization round-trips through the reference parser. Embedded compressed RDATA is rejected rather than relocated; opaque types only receive structural checks. | Typed semantic RDATA and completeness on a declared full domain |
| `Steel.Memory.fsti` and cache shards | Only the stable cache imports this interface. `shard_permission` returns unit. Pulse requires separate ownership of the table and first active shard's entries. | Serialize all access. Neither implementation proves race freedom. See DR-0059 and DR-0061. |
| Stream table | Stable close removes the first matching active ID. A miss preserves the table. Allocation requires separate contexts and preserves the other active slots. | C must initialize the table. A proof for all wrappers, IDs, and message buffers remains open. |
| C shell / queue / callbacks | All buffers, aliases, lifetimes, truthful FIN/completion/reset notifications, stream IDs, and exclusive access are trusted. FIN is propagated; callback error handling and storage are tested, not formally verified. Single tracked send slot requires explicit ready-stream scheduling. | Audit/fuzz trace ordering, failure paths, scheduler and multi-send ownership |
| Minimal linked responder | Zero-ID uncompressed question-only response selector. Echoes the question in zero-answer NOERROR or emits FORMERR. Not an authoritative or recursive server. | Connect the production worker and prove zone, cache, and response policy. |
| Minimal-worker header proofs (M4) | Stable and Pulse builders prove exact FORMERR and empty NOERROR bytes, lengths, tails, and rejection without writes. The stable scheduler specifies the first matching active slot and the response. | Stable headers permit aliases. Pulse requires separate arrays. The runtime trusts C to inspect the phase and supply the matching buffer. See DR-0031 and DR-0055. |
| Pulse parser validator (M4) | The callback maps a selected subset to a generated EverParse wrapper. The standalone C test compares both parsers on the same fixtures. | The bridge trusts the input capacity, exclusive access, the generated wrapper, and [the shared shell hook](../shell/everparse_error.c). The test allocator also remains trusted. See DR-0045 and DR-0048. |
| Pulse parser payload copy (M4) | F* proves equality with the original split, including the remaining input. Both standalone parsers use [the C adapter](../migration/c/parser_support.c). | The adapter must copy exactly the declared prefix into separate storage. Later records can follow the prefix. The comparison cannot detect a defect common to both copies. See DR-0051. |
| Pulse parser worker (M4) | The [C adapter](../migration/c/parser_worker.c) trusts pthread stack bounds, the x86-64 stack pointer, allocation, and atomic exclusion. It releases the packet and reports the parser status to Pulse. Only the worker test wraps allocation, stack lookup, and parser entry. | Keep exclusive stream ownership and serialized access to each connection. Check the platform reserve and library bindings for each executable. The [stack report](PULSE_PARSER_RESOURCES.md#measurements-for-each-executable) trusts the build reports, callback registration, and observer. The loopback test gives no guarantee of progress under contention. See DR-0052. |
| Question-worker proofs and validator callback (M4) | Shared exact scan, question bytes, and selection conditional on a validator decision. Stable exact copying requires disjoint buffers. Pulse requires separate ownership. The validator must preserve request bytes and use the bounded question window. The optional parser must preserve caller storage and respect the message length. | The selector retains its source-preserving callback contract. Candidate C tests supply fixed results. The stable bridge supplies the actual EverParse wrapper. DR-0073 covers the generated parser for eligible inputs. The C wrapper can still reject them under the contracts in DR-0032 and DR-0033. |
| Pulse worker C adapters and EverParse bridge (M4) | The neutral adapter rejects excessive lengths and overlapping ranges. The [decoder](../migration/c/pulse_table_decode.h) maps the table order, phase tags, and message pointers. The stable bridge calls the generated wrapper on the bounded question window. Both adapters remain unverified C. The validator and its error hook must preserve caller storage. Direct and differential C tests supplement review. | The F* proof in DR-0073 excludes both C adapters. Keep live separate storage, truthful sizes, and exclusive access. See DR-0033 and [the worker ABI contract](PULSE_WORKER_C_ABI.md). |
| Pulse worker shell adapter (M4) | The fifth lane selects all six minimal-response helpers through unverified C. C maps the requested operation to a mode byte and supplies the snapshot and callbacks. Pulse selects the first match, tests the phase, and chooses the builder. The shell adapter rejects all pending sends to protect the full borrowed allocation. Header-only helpers echo IDs without invoking EverParse. | Direct shell calls have a narrower domain than the earlier send lane. Pulse rejects header-buffer aliases that stable helpers can accept. Range tests do not establish liveness or exclusive ownership. Keep truthful release, routing, serialized calls, and namespace draining. See DR-0056 and [the integration review](PULSE_WORKER_INTEGRATION.md). |
| Pulse shell events (M4) | Pulse proves one sequential transition for a fragment, a ready stream, or a send outcome. The standalone C test aborts if the FORMERR path calls the parser or validator. | The C caller supplies valid event tags, lengths, live storage, and exclusive access. It must authenticate data and establish transport release. A reserved connection requires the existing send notification path. See DR-0057. |
| Full worker / authoritative logic | Stable and Pulse proofs cover sequential lookup, parsing, zone response construction, exact copies, and descriptor preparation. The Pulse proof takes a validator decision. Tests use fixed decisions. | The default loop uses a test zone and discards the descriptor. CNAME, wildcard, and RRset semantics remain partial. The proof excludes transport, runtime validator equivalence, resource bounds, and concurrency. See DR-0058. |
| Binary zone parser | One binary entry, not an RFC text master-file loader | Multi-entry loading, full supported RDATA validation, semantic tree construction |
| Recursive cache / bailiwick | Both proofs cover first-slot lookup, TTL aging, saturated expiry, the authority suffix, and record shape. The caller supplies monotonic time and the authority zone. | Lookup matches only the owner name. Insertion does not bind the answer to the query. Referral, ranking, type, class, DNSSEC, eviction, and negative caching remain open. |
| Pulse stream candidate | Shared pure model and real reference/array implementation prove transitions, exact copies and ownership preservation under separate caller-owned storage. M3 extracts the real port to C and selects it in the explicit mixed integration lane. Validity is conditional, not sanitization of every typed state. No new admissions or ownership axioms. | Remaining imperative ports and promotion are M4/M5; local separation proofs do not prove runtime synchronization |
| Response framing / Pulse candidate (M4) | The shared model specifies exact prefix and payload bytes, unchanged tail and input, and no-write rejection. Both stable and Pulse implementations prove these properties. Pulse requires separate owned source and destination arrays and truthful lengths. The response-enabled and send-enabled lanes select extracted Pulse framing. | This synchronous proof does not enforce storage lifetime, validate DNS response semantics, or replace unit borrow tokens. The send row records the separate ownership scope. |
| Pulse response C adapters (M4) | The response adapters and native range checks remain trusted C. The worker lane selects synchronous Pulse descriptors through response ABI version 2. Other response lanes retain the stable descriptor helper. No operation here allocates storage or reserves a send. | Supply live aligned storage, truthful capacities, required separation, exclusive access, and serialized calls. The synchronous proof does not establish runtime buffer lifetime or C-to-Pulse ownership correspondence. See the [response ABI contract](PULSE_RESPONSE_C_ABI.md). |
| Pulse table candidate (M4) | Pulse proves which slot matches, when allocation fails, and how the contexts and table change. The dispatcher returns 1 for a match or a miss. It preserves context values and separate message storage. | These proofs cover the local Pulse table. C maps that table to persistent shell storage. See [table correspondence](PULSE_MIGRATION_INVENTORY.md#m4-table-contract-correspondence). |
| Pulse send candidate (M4) | Sealed buffer, table, context, and control resources track the reserved context through compaction. Non-wrapping generations reject same-session replay. Matching completion removes that context and preserves owned bytes and current shadow values. The implementation backs all predicates. Strict extraction produces a C archive that the send-enabled lane selects. | One pending send per guarded connection. No concurrency or raw-C ownership theorem. Cross-session routing, truthful release, external aliases, and namespace draining remain trusted. Stable descriptor tokens remain in earlier lanes. See DR-0027, DR-0028, and DR-0030. |
| Pulse send C adapter (M4) | `migration/c/ism_pulse_send.c`, native range/phase helpers, metadata correspondence, and idle/pending dispatch remain unverified. Persistent contexts prevent per-call descriptor pointers. Allocation checks handle session and Box failure. Idle reload preserves generations. Tests cover partial cleanup and pending destruction rejection. | Keep the [send ABI contract](PULSE_SEND_C_ABI.md). Supply live, aligned metadata, truthful capacities, and separate byte storage. Preserve full response capacity until truthful release. Serialize calls and drain the callback namespace before destruction. The adapter never frees caller bytes. Generated Box allocation success is not automatic. |
| Pulse send runtime mapping (default and mixed builds) | `shell/pulse_send_adapter.c` and the changed shell, adapter, queue, and MsQuic dispatch paths are unverified C. Retained receipts and opaque generation cookies reject same-session replay. Guarded operations update persistent shadow metadata. Completion imports order and flags without overwriting unrelated live phases. | Keep the [runtime mapping contract](PULSE_SEND_INTEGRATION.md). Shadow correspondence is not a proof over live shell phases. The native 64-bit cookie representation is implementation-defined. Correct routing, truthful release, serialization, live separate buffers, and drained namespaces remain external obligations. Runtime tests supplement review, not proof. |
| Pulse table C adapters / cleanup dispatch (M4) | The shell selects the operation. `shell/pulse_table_adapter.c` and `migration/c/ism_pulse_table.c` inspect and convert the snapshot and apply the result. These C functions and the flag updates remain trusted. The pending send interface rejects `DISPATCH_CLOSE`. | Keep live embedded storage, accurate capacities, exclusive access, immediate flag updates, and serialized callbacks. The runtime controls response lifetime. See [table ABI version 2](PULSE_TABLE_C_ABI.md) and DR-0054. |
| Pulse C marshalers (M3) | The [inline encoder](../shell/pulse_stream_adapter.h), [shell adapter](../shell/pulse_stream_adapter.c), and [Pulse adapter](../migration/c/ism_pulse_stream.c) remain unverified C. They use explicit conversions and fixed layouts. The runtime copies received data into owned storage before synchronous dispatch. | The caller must supply live, separate storage for the context, message, and input. The caller must ensure accurate capacities and exclusive access. Range checks, artifact hashes, and comparison tests cannot prove these [ownership conditions](PULSE_C_ABI.md). |
| Rust capacity pilot | The 32-bit proof covers the reference update and its agreement with the capacity model. The Rust translation, wrapper, and C interface remain trusted for the experiment. | The wrapper supplies one local record for exclusive access. The pilot has no stream buffer or lifecycle. See [the experimental ABI](UNVERIFIED_SHELL.md#pulserust-migration-abi) and DR-0065. |
| Experimental Rust stream | Pulse proves the separate and combined data and FIN contracts. The [safe library](../migration/rust/pulse_stream.rs), compilers, and test drivers remain outside the proof. | Use the public functions. They check slice lengths and phase bounds before dispatch. Direct calls to generated functions can panic on short slices. See DR-0067. |
| Experimental Rust ingress during a send | Pulse proves the reserved ID check for the supplied ID. The [C adapter](../migration/rust/pulse_pending_adapter.c) reads the reservation and updates the target phase. | Trust the C session to supply the correct ID and target and protect all message and response storage. The Rust proof excludes the session update. See [DR-0069](UNVERIFIED_SHELL.md#combined-rust-ingress-during-a-pending-send). |
| Experimental Rust callbacks | The [loopback test](UNVERIFIED_SHELL.md#live-msquic-callbacks-with-rust-ingress) observes the Rust call within the MsQuic callback. The C wrapper and the linker checks remain outside the proof. | Use test credentials on loopback. Trust callback routing, serialization, and buffer lifetime. The test covers one live stream. It simulates a second stream during a pending send separately. |
| Experimental Rust stream ABI | The [Rust adapter](../migration/rust/pulse_stream_ffi.rs) trusts the C layout and converts raw pointers to slices in three unsafe operations. A panic aborts the process. | The caller authenticates the stream and serializes access. Supply separate, initialized buffers with accurate capacities. Numeric checks cannot establish lifetime or exclusive access. See the [C contract](UNVERIFIED_SHELL.md#rust-stream-calls-from-c) and DR-0068. |
| Build reproducibility | The default build checks the F* bundle digest and tool identities. It records compiler and OS versions. The Low* image supplies EverParse and MsQuic. | Base images and system packages can change. Trust the builder and both local input images. |

The response handoff smoke uses a test-only descriptor observer in
`migration/c/pulse_response_handoff_smoke.c` to check context/pointer/length/FIN
arguments. It is not linked into runtime or differential/MsQuic tests and does
not replace the production descriptor implementation or justify its contract.

DR-0036 extends the trusted response adapters with a neutral descriptor output and stable-context ID mapping.
The Pulse proof preserves the owned bytes and returns exact pointer, ID, length, and FIN fields.
The C adapters still establish their own correspondence and caller checks outside F*.
The worker and guarded runtimes use the Pulse descriptor helper.
The test-only worker observer calls the real ABI before checking its output.

No new mock or assumption supports production code.
The Done-code constant remains part of the trusted neutral C mapping.

DR-0037 adds independent shell records and explicit mappings to the trusted C boundary.
The selected worker runtime no longer requires legacy generated shell types.
The earlier lanes retain those types.
The test-only comparison bridge copies fields and bytes before calling the Low* shell.
Its fixtures require valid embedded tables and separate response storage.
It adds no production mock, admission, or ownership axiom.

The independent runtime gate links the actual EverParse wrapper and checks dependencies and symbols.
Its tests retain the existing fake callback API, allocation-failure wrappers, and test-only credentials.
These checks do not establish allocation provenance, C-to-Pulse correspondence, validator equivalence, or asynchronous lifetime safety.

The standalone send allocation smoke uses test-only linker wrappers for malloc, calloc, and free.
They inject failure and count cleanup.
The production send archive contains no test hooks.
Archive guards reject unresolved Pulse primitives and test hooks.
The send archive permits native allocation and generated unreachable-tag abort dependencies.
The stream, table, and response ports remain allocation-free.

The send-enabled lane also uses a fake MsQuic submission function in
`migration/c/pulse_send_runtime_smoke.c`.
Its test-only allocation wrappers inject failure at either metadata allocation.
They do not enter production archives.
The fixture uses the selected shell, adapter, queue, and runtime to test replay and release paths.
The existing live loopback fixture still uses test-only credentials.

The ingress proof introduces no new F* assumption or admission.
Its fragment record carries values, not proof of transport authentication.
The proof requires matching stream identity and separate context, input, and message ownership.
The shell still establishes authentication, truthful lengths, and serialized access.

DR-0039 adds `migration/c/ism_pulse_ingress.c` as a trusted, unverified C adapter.
It checks descriptors and maps named phase constructors before calling the extracted wrapper.
It cannot establish pointer provenance, exclusive access, or authentication.

The stable oracle includes the generated stable bundle in a test-only translation unit.
It calls the actual combined wrapper without replacing its algorithm or adding a production mock.
The stable comparison links the EverParse error callback. It excludes the parser arithmetic helpers.
The candidate archive contains neither the stable wrapper nor the error callback.
See DR-0038, DR-0039, and [the ingress ABI review](PULSE_INGRESS_C_ABI.md).

DR-0040 selects the combined wrapper in a sixth opt-in runtime lane.
Its C adapter, queue fields, receive copies, and FIN tracking remain trusted.
The receive path checks complete input ranges before copying, including separation from the entire send allocation.
The adapter retains the earlier empty-FIN rejection for an inconsistent body state with equal counters.
The new tests observe the real ABI and use a fake MsQuic API only in the callback fixture.
They add no production mock or F* assumption.

Earlier lanes and toolchain pins remain unchanged.
See [the ingress integration review](PULSE_INGRESS_INTEGRATION.md).

DR-0041 adds no assumption, admission, mock, or C adapter.
DR-0042 extends the existing unverified send adapter with guarded ingress.
The adapter selects the first active context and checks full input/output ranges against all session resources.
It updates persistent phase metadata after ingress.
Numeric checks do not prove C ownership, allocation liveness, or truthful capacities.

The operation follows raw combined semantics.
DR-0043 selects the guarded operation in a seventh opt-in lane.
The stricter C mapping checks all active phases and imports only a successful ingress phase.
Send ABI version 3 adds a read-only range check before receive copies into reusable input storage.
The check protects opaque session metadata, control storage, message arrays, and the complete pending response.
It supplies no ownership resource.

The pending compatibility guard rejects inconsistent empty FIN without changing either phase copy.
The idle path retains its earlier Done transition.
The error and byte effects agree, but those inconsistent states do not have full phase equivalence.
DR-0053 moves the code for each phase and the empty FIN predicate into the shared F* model.
The stable proofs establish agreement with the shell codes. The Pulse proofs cover the dispatch results and byte effects.
The trusted C headers `pulse_phase_decode.h` and `pulse_phase_encode.h` convert neutral and generated phase records.
C still selects the guard and decides whether to preserve the pending phase or store Done.
Descriptor validation and external transport obligations remain trusted.
New tests use linker wrappers and a fake send callback only in test fixtures.
No production mock, F* admission, or assumption changes.

## Operational assumptions

All calls touching a shared connection, stream table, cache, event queue, or send slot must be exclusive and serialized, including MsQuic callbacks for different streams. Current callback tests do not establish production synchronization. The shell must hold send storage unchanged until matching completion and must never recycle live contexts. Zero-ID, premature-FIN, or extra-byte failures must close the owning DoQ connection; malformed supported DNS requests may instead receive FORMERR.

Transport address validation and amplification policy belong to MsQuic/configuration, not a local proof. Parser termination and finite buffers do not prevent aggregate denial of service. Test loopback credentials and authentication bypasses must not be deployed.

The TCB includes specifications, proof tools/libraries, generated-wrapper interfaces, extraction, runtime/compiler, C adapters/scheduler, MsQuic/TLS/configuration, OS and hardware. The unresolved items above are not removed by a passing `make verify`.

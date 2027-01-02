# Pulse migration contract and ABI inventory

[M5](#m5-promotion) selects Pulse as the default. The inventory keeps its original column names and the historical results for each milestone.
“Stable” identifies the Low* baseline. “Candidate” identifies the Pulse inputs, including the default build.
Earlier statements about outstanding milestones and previous defaults apply to the revisions under review.

The M1 review used `b51de95` on 2026-09-19. The table tracks current files and build coverage.
The inventory records the [empty interfaces](#empty-interfaces-and-rollback) and [security models](#retired-security-models) with their rollback revisions.
M2–M4 must preserve the written contracts. See [DR-0017](DECISIONS.md#dr-0017-migrate-to-pulse-with-c-extraction-before-updating-the-stable-toolchain)
and the [trusted inventory](THREAT_MODEL.md).

`make migration-inventory-check` checks that **every** F* source/interface under
`src/`, `spec/`, and `migration/` appears exactly once below, and that its gate
agrees with the Makefile lists for Low*, Pulse, and the separate EverParse proofs.
It also records candidate verification and extraction for shared stable modules.
The default build writes the report to `dist/pulse-v2026.09.13/inventory.json`. The standalone image uses `dist/candidate-v2026.09.13/inventory.json`.
Both reports list callers and direct and transitive dependencies on LowStar, HyperStack, and Steel.
The scanner selects the longest matching local module name and includes its interface and implementation.
For example, a reference to `DNS.Worker.FullModel` alone creates no dependency on `DNS.Worker`.
The scanner counts unused imports and cannot resolve names like the F* compiler.
Generated C and external callers need a separate ABI review.
The inventory test fails if a new file or build root lacks a matching row.

The Gate column names the original verification sets. `verify` denotes Low* inputs and `candidate-verify` denotes Pulse inputs.
The default `make verify` selects the latter set.
The suffix `+extract` identifies extraction inputs for that build. Extraction alone does not establish that the linker includes a symbol.
The `everparse-verify` entries identify the eight files in `EVERPARSE_PROOFS`.
EverParse also compiles the nine shared dependencies in `EVERPARSE_MODELS`. The table retains their Low* and Pulse entries.
The inventory rejects an unlisted candidate dependency or a reference to a legacy API.

## Complete source inventory

DR-0065, DR-0066, and DR-0069 add three proof inputs after M5. DR-0072 adds two files for the EverParse header proof.
DR-0073 adds five files for the uncompressed question proof. The current inventory has 95 files.
Pulse verifies 68 files, including 36 that only Pulse verifies. The C extraction sets have the same sizes as in M5.
The historical counts below describe the inputs at each review.

| File | Gate | Contracts and limits to preserve | Migration disposition |
| --- | --- | --- | --- |
| `src/transport/DNS.QUIC.StreamMapping.fst` | verify+extract | Exact shared-model transitions and byte-copy footprint, FIN and zero ID, bounds, mutation footprint; body-fragmentation lemma; caller-owned 65535-byte storage | M2 ABI-preserving bridge; retained baseline and M3 differential oracle; mixed shell uses Pulse ingress/FIN |
| `src/transport/DNS.QUIC.StreamModel.fst` | verify+extract, candidate-verify+extract | Shared framing, FIN, DNS ID, copy plan, exact byte effects, and phase validity. Shell codes and empty FIN agreement. | Both compilers verify and extract the shared model. |
| `src/transport/DNS.QUIC.StreamModel.Tests.fst` | verify, candidate-verify | Framing, invalid and terminal phases, FIN, copy bounds, shell codes, and the empty FIN guard. | Both compilers verify these tests. |
| `migration/DNS.Migration.PulseStream.fst` | candidate-verify+extract | Separate data and FIN dispatch. Exact phase, shell code, and copy effects. Ownership of the context and arrays. | The first five lanes select the extracted dispatch wrappers. The caller supplies a matching stream ID. |
| `migration/DNS.Migration.PulseStream.Tests.fst` | candidate-verify | Split prefix, byte copies, FIN, invalid and terminal phases, dispatch results, and mismatched ID rejection. | Candidate proof tests only. |
| `migration/DNS.Migration.PulseStreamRust.fst` | candidate-verify | Separate buffers, exact copy range, FIN, DNS ID, phase, shell code, and stream ID preservation. | Only the optional Rust test extracts these entry points. See DR-0066. |
| `migration/DNS.Migration.PulseIngress.fst` | candidate-verify+extract | Combined fragment dispatch with optional FIN. Exact phase, shell code, and byte effects. Matching ID and separate ownership. | Ingress ABI version 2 exposes the shared code and guard. Authentication remains external. |
| `migration/DNS.Migration.PulseIngress.Tests.fst` | candidate-verify | Combined dispatch, empty FIN agreement, malformed input, terminal states, and rejected ownership misuse. | Candidate proof tests only. |
| `migration/DNS.Migration.PulseIngressRust.fst` | candidate-verify | Combined dispatch satisfies the Pulse ingress contract. The reserved ID preserves the message. | Only the Rust test extracts these functions. The caller supplies the reservation and selects the target. See DR-0069. |
| `migration/DNS.Migration.PulseShellBoundary.fst` | candidate-verify | Original reference counter with natural numbers. | The 32-bit proof uses this model. |
| `migration/DNS.Migration.PulseShellBoundaryRef32.fst` | candidate-verify | The reference update preserves ownership and agrees with both counters for all 32-bit inputs. | Only the optional Rust test extracts this module. |
| `migration/DNS.Migration.PulseShellBoundaryValue.fst` | candidate-verify+extract | Original pure value capacity counter; no real DoQ lifecycle | Retained candidate C smoke and optional Rust experiment |
| `src/transport/DNS.QUIC.Multiplexer.fst` | verify+extract | Lookup and close select the first matching active slot. Close specifies the swap and count. Allocation preserves other active slots under separation. | The caller initializes all slots. Stable workers retain their internal lookups. |
| `src/transport/DNS.QUIC.TableModel.fst` | verify+extract, candidate-verify+extract | Distinct slots, swap properties, and the first matching active slot or a miss. | Stable and Pulse close proofs use the same predicate. Ghost definitions disappear during extraction. |
| `src/transport/DNS.QUIC.TableModel.Tests.fst` | verify, candidate-verify | Slot reuse, duplicate slots, last slot, empty table, and invalid count. The tests reject removal of a later match. | Both compilers verify these proofs. Extraction excludes them. |
| `migration/DNS.Migration.PulseMultiplexer.fst` | candidate-verify+extract | Owned table and contexts, first match, rejection of duplicate or full allocation, exact updates, and shell close result. Message storage stays separate. | Table ABI version 2 selects the dispatcher. C adapters remain trusted. |
| `migration/DNS.Migration.PulseMultiplexer.Tests.fst` | candidate-verify | Real owned-context allocate/close/reopen, failure and byte-preservation regressions | Candidate imperative proof tests; not extracted |
| `src/transport/DNS.QUIC.ResponseModel.fst` | verify+extract, candidate-verify+extract | Frame length, rejection, prefix round trip, exact payload, and unchanged tail. | Both compilers verify and extract the response model. |
| `src/transport/DNS.QUIC.ResponseModel.Tests.fst` | verify, candidate-verify | Zero/max length, exact/short capacity, uint32 rejection and prefix byte boundaries | Stable and candidate verification-only regressions |
| `migration/DNS.Migration.PulseResponse.fst` | candidate-verify+extract | Real separate array ownership proves exact framing and unchanged source bytes. Pulse also proves exact synchronous descriptor fields and unchanged response bytes. | The worker lane selects both APIs through trusted C. Response-only and send-enabled lanes select framing with stable descriptor preparation. The C mapping remains trusted. |
| `migration/DNS.Migration.PulseResponse.Tests.fst` | candidate-verify | Synchronous descriptor fields and owned-byte preservation join the framing regressions. | Candidate proof clients remain outside extraction. |
| `migration/DNS.Migration.PulseSend.fsti` | candidate-verify+extract | Sealed idle/buffer and guarded connection resources. Non-wrapping generations, descriptor identity, guarded operations, and exact reserved-context completion. | Interface with an implementation, not an axiom. The send-enabled runtime selects its C ABI. The seventh lane selects guarded ingress. The mapping remains trusted. |
| `migration/DNS.Migration.PulseSend.fst` | candidate-verify+extract | Real Box, array, table, and context ownership. Protected generations, first-match begin, guarded operations, and exact reserved-context removal. | Persistent neutral session ABI and an opt-in runtime lane. Shadow mapping, external release, routing, and namespace draining remain trusted. The seventh lane selects guarded ingress. The mapping remains trusted. |
| `migration/DNS.Migration.PulseSend.Tests.fst` | candidate-verify | Framing-to-send, mismatch, completion/drop and ownership reuse regressions | Candidate proof-only clients of the sealed interface |
| `migration/DNS.Migration.PulseSend.Reservation.Tests.fst` | candidate-verify | Unrelated close/reopen during send, reservation guards, moved cursor, duplicate-ID identity and negative context/control ownership regressions | Candidate proof-only interleaving tests; not concurrent execution or C tests |
| `migration/DNS.Migration.PulseSend.Identity.Tests.fst` | candidate-verify | General older-generation rejection, same-ID/context/buffer reuse, mixed completion/drop, idle duplicates, wrong/future identities, exhaustion and negative idle/pending lifecycle tests | Candidate proof-only replay tests scoped to a live slot; not cross-slot routing or runtime callback proofs |
| `migration/DNS.Migration.PulseSend.Ingress.Tests.fst` | candidate-verify | Guarded ingress during a pending send preserves the reservation, pending bytes, and exact fragment effects. | Proof-only clients cover fragmented input, FIN, completion, and forbidden ownership access. Proof clients remain outside extraction. The seventh lane selects the operation. |
| `migration/DNS.Migration.PulseSend.Close.Tests.fst` | candidate-verify | The proof covers duplicate IDs, a missing ID, and a response byte that stays unchanged. | A pending send prevents this operation. |
| `src/transport/DNS.QUIC.MsQuicIngress.fst` | verify+extract | Live storage, matching ID, length bounds, and separation of the message from context and input. Exact phase and bytes after optional FIN. | Stable comparison target for combined ingress. Authentication and borrow tokens remain unit. |
| `src/transport/DNS.QUIC.MsQuicEgress.fst` | verify+extract | Live response buffer, length bound, and exact descriptor pointer, ID, length, and FIN. No runtime completion proof. | Older lanes retain this descriptor handoff. The worker lane selects synchronous Pulse preparation before the separate send reservation. |
| `src/transport/DNS.QUIC.MsQuicSendCompletion.fst` | verify+extract | The descriptor and connection must be live. Both outcomes apply the close contract for the descriptor ID. | Runtime notifications remain trusted. A pending Pulse send requires the reserved context and original notification. |
| `src/concurrency/DNS.Worker.Minimal.fst` | verify+extract | Exact header and question bytes, result lengths, tails, no-write rejection, and conditional selection. Exact copying requires disjoint buffers. | Stable preconditions and executable operations remain unchanged. The Pulse proof slice requires separate arrays. |
| `src/concurrency/DNS.Worker.QuestionModel.fst` | verify, candidate-verify+extract | Bounded name scan, local eligibility, exact question bytes, and response selection conditional on an abstract validator decision. | Shared model with candidate extraction coverage. No DNS-validity theorem for validator success. |
| `src/concurrency/DNS.Worker.QuestionModel.Tests.fst` | verify, candidate-verify | Malformed names, length limits, zero-ID rejection, copying, tails, and conditional result correspondence. | Shared proof-only regressions. |
| `migration/DNS.Migration.PulseWorkerQuestion.fst` | candidate-verify+extract | Separate array ownership, exact scan and question output, source preservation, and conditional selection. Source-preserving validator callback with an explicit window. | Neutral C ABI and actual EverParse bridge. The fifth runtime lane selects the question worker through trusted C. |
| `migration/DNS.Migration.PulseWorkerQuestion.Tests.fst` | candidate-verify | Fixed-result validator clients, malformed requests, capacity limits, exact output, source preservation, and ownership rejection. | Test models only. No runtime-validator equivalence claim. |
| `src/concurrency/DNS.Worker.MinimalModel.fst` | verify, candidate-verify+extract | Exact FORMERR and empty-NOERROR header bytes, result length, rejection, and unchanged tail. | Shared model with candidate extraction coverage. The question selector uses its FORMERR behavior in the fifth lane. |
| `src/concurrency/DNS.Worker.MinimalModel.Tests.fst` | verify, candidate-verify | Length limits, flag masks, counts, rejection, and tail preservation. | Shared proof-only regressions. |
| `migration/DNS.Migration.PulseWorkerMinimal.fst` | candidate-verify+extract | Pulse proves exact header bytes, input and tail preservation, and rejection without writes. | Worker ABI version 3 selects both header builders through the dispatcher. |
| `migration/DNS.Migration.PulseWorkerMinimal.Tests.fst` | candidate-verify | Owned-array success and rejection tests, flag masks, source/tail/frame preservation, and alias rejection. | Proof-only clients. No external validator or runtime integration. |
| `src/concurrency/DNS.ShellBoundary.fst` | verify+extract | Exact data and FIN codes, context updates, data copies, and reset and completion results. Six worker calls share the scheduler contracts. | The stable and Pulse workers share a response model. The Pulse worker shell calls no legacy shell helper. |
| `src/concurrency/DNS.ShellResponseBoundary.fst` | verify+extract | Exact framing, copies, unchanged source and tail, context preservation, and rejection without writes. Direct completion returns 1 and applies the close contract. | Stable fallback and response oracle. The worker lane replaces descriptor preparation without changing send reservation. |
| `src/concurrency/DNS.ShellScheduler.fst` | verify+extract | The data event specifies the exact phase and bytes after the copy and optional FIN. The ready event specifies FORMERR or rejection without writes. Completion specifies the table change. | The caller must serialize events. The stable C shell uses separate helpers. |
| `src/concurrency/DNS.ShellScheduler.Tests.fst` | verify | Proof clients cover a combined frame and FIN, both send outcomes, and first-match success and rejection. | Extraction excludes these clients. |
| `migration/DNS.Migration.PulseShellScheduler.fst` | candidate-verify+extract | Pulse dispatches one fragment, ready event, or send outcome. The postcondition specifies the exact effects for that event. | The standalone C test uses the generated union. See DR-0057. |
| `migration/DNS.Migration.PulseShellScheduler.Tests.fst` | candidate-verify | Proof clients compose the three events and require separate input storage and an unreserved connection. | Extraction excludes these clients. |
| `src/concurrency/DNS.Worker.ReadyModel.fst` | verify, candidate-verify | Shared results for missing and inactive streams, header builders, and the question selector. | Both compilers verify this model. The selector byte contract requires separate buffers. |
| `src/concurrency/DNS.Worker.ReadyModel.Tests.fst` | verify, candidate-verify | Length limits, nonzero ID rejection, exact FORMERR bytes, and unchanged output on rejection. | Both compilers verify these lemmas. |
| `migration/DNS.Migration.PulseWorkerReady.fst` | candidate-verify+extract | First active match, phase test, builder selection, and response bytes. The parser and validator supply separate decisions. | Worker ABI version 3 passes a table snapshot to Pulse. C retains the pending send guard. |
| `migration/DNS.Migration.PulseWorkerReady.Tests.fst` | candidate-verify | Missing IDs, duplicate IDs, and parser failures leave the destination unchanged in these tests. | The proof clients call the production dispatcher and phase handler. |
| `src/concurrency/DNS.Worker.fst` | verify | The first matching stream controls response preparation. Success specifies the descriptor and exact output. Rejection preserves memory. | The loop discards the descriptor. The default root contains test data. |
| `src/concurrency/DNS.Worker.Tests.fst` | verify | Stable proof clients cover a missing stream, a completed first match, and a root query with two buffer capacities. | The stable validator can reject the query. |
| `src/concurrency/DNS.Worker.FullModel.fst` | verify, candidate-verify | The shared model ties the input prefix to the zone response, the serialized bytes, and the unchanged tail. | Both compilers verify the model. |
| `src/concurrency/DNS.Worker.FullModel.Tests.fst` | verify, candidate-verify | Root and A queries, exact response bytes, and capacity limits. | Both compilers verify the examples. |
| `migration/DNS.Migration.PulseWorker.fst` | candidate-verify | Pulse owns the selected request and a separate output buffer. The loop with an explicit root returns the descriptor. | See DR-0058. Extraction excludes the full worker. |
| `migration/DNS.Migration.PulseWorker.Tests.fst` | candidate-verify | Proof clients cover the response bytes, descriptor, alias rejection, short buffers, validator rejection, and first-match lookup. | Fixed validator decisions apply only to these proofs. |
| `src/concurrency/DNS.Cache.Sharded.fst` | verify | The stable wrappers specify first-shard results and memory effects. The Steel permission has type unit. | DR-0059 covers sequential access only. |
| `src/concurrency/DNS.Cache.Sharded.Tests.fst` | verify | The stable caller tests empty tables, insertion, rejection, TTL aging, and expiry. | The caller keeps table and entry storage separate. |
| `src/logic/DNS.Recursive.Cache.fst` | verify | The stable buffer operations implement the first-slot model. Lookup and rejection preserve memory. | Keep the stable API under DR-0059. |
| `src/logic/DNS.Recursive.CacheModel.fst` | verify, candidate-verify | The model specifies insertion, saturated expiry, TTL aging, and preservation of other slots. | Both compilers verify these rules. |
| `src/logic/DNS.Recursive.CacheModel.Tests.fst` | verify, candidate-verify | Test record shape, authority suffix, case folding, time limits, and zero TTL. | Both compilers verify these cases. |
| `migration/DNS.Migration.PulseCache.fst` | candidate-verify | Pulse requires ownership of the table and the first active shard's entries. | DR-0059 excludes extraction and concurrent access. |
| `migration/DNS.Migration.PulseCache.Tests.fst` | candidate-verify | Test two shards, rejected writes, expiry, zero counts, and missing ownership. | Keep the negative ownership test. |
| `src/protocol/DNS.Protocol.Parser.fst` | verify+extract | The stable adapter reads an exact snapshot and calls the selected EverParse validator. | Stable buffer API and validator calls. |
| `src/protocol/DNS.Protocol.ParserModel.fst` | verify+extract, candidate-verify+extract | Pure packet parsing, subset priority, and exact snapshot specification. | Shared by both toolchains. |
| `src/protocol/DNS.Protocol.Payload.fst` | verify+extract, candidate-verify+extract | The constructor specifies the length and value of each byte. | The candidate parser uses a trusted C copy in the tests and the optional server. |
| `migration/DNS.Migration.ParserCall.fst` | candidate-verify+extract | Selects wrapper arguments for the requested subset. | The standalone and loopback tests use the same C bridge. |
| `migration/DNS.Migration.ParserExtraction.fst` | candidate-verify | The extraction root includes the parser and the call descriptor. | The candidate build supplies both tests. |
| `migration/DNS.Migration.PulseParser.fst` | candidate-verify+extract | The adapter preserves array ownership and returns the pure parse result after validator acceptance. | Proof with a caller-supplied validator. |
| `migration/DNS.Migration.PulseParser.Tests.fst` | candidate-verify | Acceptance and rejection clients preserve all input bytes. | Candidate proof clients. |
| `spec/DNS.Protocol.Parser.EverParseRuntime.fsti` | verify+extract | The stable parser and minimal worker require live, bounded input. The byte result has no semantic guarantee. | Keep the stable calls for comparison. Pulse uses a callback and a separate C bridge. |
| `spec/Steel.Memory.fsti` | verify+extract | Only the stable cache imports this interface. The pointer aliases a Low* buffer. The permission has type unit. | Keep the cache permission and the generated `Steel_Memory.h` for compatibility. |
| `src/security/DNS.Security.Context.fst` | verify+extract, candidate-verify | This record has no caller or heap invariant. | Both compilers verify the record. Only the stable build extracts it. |
| `src/protocol/DNS.Name.fst` | verify+extract, candidate-verify+extract | Wire order, original case, bounded construction, ASCII case folding, and reversed tree keys. | Both builds use the same name functions. |
| `src/protocol/DNS.Protocol.fst` | verify+extract, candidate-verify+extract | DNS packet/record types and structural refinements | Reuse pure model |
| `src/protocol/DNS.Constants.fst` | verify+extract, candidate-verify+extract | Protocol constants | Reuse |
| `src/protocol/DNS.RCode.fst` | verify+extract, candidate-verify | Response-code model/mappings | Reuse |
| `src/protocol/DNS.Protocol.OPT.fst` | verify+extract, candidate-verify+extract | The model covers EDNS option structure. | The parser shares the prefix scan. Full EDNS semantics remain open. |
| `src/protocol/DNS.Protocol.Serializer.fst` | verify+extract, candidate-verify | The reference parser reads the exact packet after successful serialization. The serializer rejects opaque compressed names. | The full worker proof uses the serializer. The candidate C build excludes it. |
| `src/protocol/DNS.Protocol.Parser.EverParseGenerated.fst` | verify+extract, candidate-verify | This handwritten model describes the subset. | Keep the generated validators in the separate EverParse build. |
| `src/protocol/DNS.Protocol.Parser.EverParseBoundary.fst` | verify+extract, candidate-verify | The pure boundary agrees with the reference parser on the modeled subset. | Keep the reference lemmas separate from the C validator. |
| `src/protocol/DNS.Protocol.Parser.EverParseAdapter.fst` | everparse-verify | The adapter names the generated validators. | The pinned EverParse compiler verifies this module. |
| `src/protocol/DNS.Protocol.Parser.EverParseHeader.fsti` | everparse-verify | The header contract covers the six words, the consumed length, and the remaining bytes. | The validator contract permits an action error. |
| `src/protocol/DNS.Protocol.Parser.EverParseHeader.fst` | everparse-verify | The proof relates the generated parser to the reference and verifies a call to the generated validator. | The C wrapper remains outside the proof. |
| `src/protocol/DNS.Protocol.Parser.EverParseName.fst` | everparse-verify | The worker scan and the reference parser agree on the name and its length after a successful scan. | Preserve the byte and recursion limits. |
| `src/protocol/DNS.Protocol.Parser.EverParseLabels.fsti` | everparse-verify | The interface hides the generated label representation. | Only the question proof needs access to the implementation. |
| `src/protocol/DNS.Protocol.Parser.EverParseLabels.fst` | everparse-verify | The generated label parser preserves the length and bytes of each label. | The proof uses the generated grammar. |
| `src/protocol/DNS.Protocol.Parser.EverParseQuestion.fsti` | everparse-verify | The contract covers questions that the worker selects. | The validator contract permits an action error. |
| `src/protocol/DNS.Protocol.Parser.EverParseQuestion.fst` | everparse-verify | The proof covers the name, root, QTYPE, QCLASS, and exact consumption. | The C wrapper remains outside the proof. |
| `src/protocol/DNS.Protocol.Parser.Tests.fst` | verify, candidate-verify | Parser, serializer, and subset regression lemmas. | Both builds retain all cases. |
| `src/protocol/DNS.ProofAudit.Tests.fst` | verify | The stable tests include the shared audit cases and exercise the cache and stream adapters. | The candidate tests the same inputs through the shared models. |
| `src/protocol/DNS.ProofAudit.Model.Tests.fst` | verify, candidate-verify | Both compilers verify the audit cases for parser offsets, names, records, and TTL aging. | Keep these tests outside both extraction sets. |
| `src/logic/DNS.Recursive.Security.fst` | verify, candidate-verify | The owner must have the authority suffix after ASCII case folding. | Both compilers verify the suffix rule. The serializer supplies the record shape rule. |
| `src/logic/DNS.Zone.Parser.fst` | verify, candidate-verify | Both compilers verify the binary parser for one zone entry. It enforces A and AAAA lengths. | Keep this parser outside extraction. The full worker receives a zone tree. |
| `src/logic/DNS.Zone.RadixTree.fst` | verify, candidate-verify | Authoritative lookup and response model with a CNAME hop limit and partial wildcard and RRset semantics. | Both compilers verify this model for the full worker. |

## Caller and C ABI review checklist

The generated dependency report enumerates local callers for every row. These
external seams require explicit review as each replacement is integrated:

- [x] M3 stream-only C seam: both shell data entry points and FIN select Pulse;
  explicit phase conversions, unchanged shell context layout/identity, fixed
  message capacity, separated synchronous input ownership and no retained
  pointers. See [PULSE_C_ABI.md](PULSE_C_ABI.md). Broader M4 seams below remain open.
- [x] M4 shell table seam: bounded snapshot/permutation mapping, idempotent open,
  reset/completion close and immediate flag synchronization; no generated context
  casts or moved buffers. See [PULSE_TABLE_C_ABI.md](PULSE_TABLE_C_ABI.md). The C
  adapters are trusted; this is not a full response-lifetime/ownership proof.
- [x] M4 synchronous response framing seam: neutral byte pointers/capacities,
  source/destination/context separation, no retained pointer, exact byte/rejection
  comparisons and stable descriptor/FIN handoff retained. See
  [PULSE_RESPONSE_C_ABI.md](PULSE_RESPONSE_C_ABI.md). Asynchronous storage ownership
  below remains open; two C adapters are explicitly trusted.
- [x] M4 opt-in send integration: persistent session metadata, original notification identity, guarded table operations, allocation failures, and deferred teardown.
  The lane passes both C gates and all six MsQuic gates.
  See [PULSE_SEND_INTEGRATION.md](PULSE_SEND_INTEGRATION.md).
  The shadow mapping and transport obligations remain trusted.
- [x] M4 opt-in question-worker integration: checked table mapping, Processing state, separate storage, pending-send rejection, and queued response handoff.
  Both question-selector shell entry points use the actual EverParse bridge.
  DR-0035 adds all four header-only helpers through ABI version 2 without invoking EverParse.
  See [PULSE_WORKER_INTEGRATION.md](PULSE_WORKER_INTEGRATION.md).
- [x] Review the shell, queue, and MsQuic callbacks for phase codes, lengths, and FIN ordering.
- [x] Trace the stream slots, storage requirements, reset, and reuse.
- [x] Review response framing, descriptor handoff, send identity, and release.
- [x] Compare all 23 EverParse declarations and trace the 19 calls that the parser uses.
- [x] Review security callers, generated headers, and compatibility symbols.
- [x] Remove the three empty interfaces and their imports. Preserve the context and the cache permission.
- [x] Retire the unused security models and their two abstract interfaces. Compare the proof coverage and C symbols.
- [x] Demonstrate a complete candidate build for the selected runtime.
  Preserve all required contracts and regression tests.

See the [M4 inventory review](#m4-inventory-review) for the evidence and limits of each review.

## Toolchain provenance and current gate scope

`migration/toolchain.lock` pins the evaluated F* Linux x86_64 bundle checksum,
compiler commit, bundled KaRaMeL commit, and bundled Z3 versions. The candidate
gate selects the bundled Z3 4.13.3 explicitly, validates tool identities, and
records C compiler/target and OS versions in `toolchain.json`. The baseline
EverParse v2026.03.21 archive and checksum are recorded separately; it continues
to run with its own compiler. The default runtime and mixed comparisons link the generated validator.
The standalone Pulse tests use a separate validator interface.

The base image and OS packages are not digest/version locked; this is a
reproducible **proof-tool selection**, not a fully reproducible binary supply
chain.

The candidate job verifies shared models, Pulse implementations, proof clients, and both original pilots.
It builds C for streams, ingress, tables, responses, sends, minimal workers, the scheduler, the parser, and the value pilot.
The release job runs the [isolated candidate build](#isolated-candidate-and-runtime) before the mixed comparisons.
It tests the independent guarded runtime with the stable compiler paths set to `/missing`.
It also tests the standalone worker with the actual EverParse bridge.
Send C tests also cover allocation failure and cleanup.
The Low* image runs seven mixed comparisons.

- `pulse-integration-check` selects ingress and FIN.
- `pulse-table-integration-check` also selects shell table operations.
- `pulse-response-integration-check` also selects response framing.
- `pulse-send-integration-check` also selects send ownership and retained notification identity.
- `pulse-worker-integration-check` also selects all minimal-response helpers and the actual EverParse bridge for the question selector.
- `pulse-ingress-integration-check` replaces separate data and FIN calls with combined ingress.
- `pulse-guarded-ingress-integration-check` also routes pending ingress through the send session.

DR-0042 adds checked extraction and standalone C tests for guarded ingress during a pending send.

The integration paths share C archives. The parser comparisons and optional server also use candidate C objects.
The two toolchains keep their F* proof files and KaRaMeL intermediate files separate.
The default Pulse build uses the guarded runtime without the Low* comparison objects.
All C adapters remain trusted.
Rust experiments remain separate.

The worker gate also requires `pulse-worker-runtime-check` under DR-0037.
That build uses independent shell records and links no legacy shell, protocol, security, or compatibility objects.
It retains the actual EverParse wrapper and all five candidate archives.
Dependency and symbol checks enforce build separation, not ownership correspondence.

## M4 combined ingress contract correspondence

The stable wrapper processes data before optional FIN.
The new Pulse wrapper follows that order through the existing verified stream operations.
Both operations already use the shared stream model.
The combined Pulse contract describes their composition without a new authentication assumption.

The written guarantees are:

- Matching stream identity and truthful capacities are caller preconditions.
- The context, input array, and message array require separate Pulse ownership.
- The stream ID and message-array identity remain unchanged.
- Input bytes and compatible caller resources remain unchanged.
- The shared copy plan determines every changed message byte, including on rejection.
- FIN uses the copied message bytes and enforces the existing zero-ID behavior.
- Valid initial phases imply valid final phases.

DR-0053 strengthens the stable postconditions without changing the caller requirements.
The stable wrapper specifies the updated context, the exact message bytes, and the phase after optional FIN.
The direct and scheduled data calls return the code for that phase. Separate FIN also returns the code for the updated phase.
The shared model relates the guarded empty FIN result to separate FIN for all representable phases.
The Pulse contracts also preserve the separate input array.
The stable contract does not explicitly require context/input separation.
The Pulse contract does not cover every aliasing pattern that the stable interface permits.
Neither contract proves authentication, callback serialization, or asynchronous lifetime safety.

A matching stream ID is not a DNS transaction ID check.
The stream ID must already match before the call.
The existing FIN operation rejects a nonzero DNS transaction ID in message bytes 0 and 1.

The focused command is `make candidate-ingress-verify` in the pinned candidate image.
The full candidate gate requires this command's two proof roots.
Their outputs use the candidate's separate `ingress` cache directory.
The proof clients stay outside extraction.

DR-0039 extracts the implementation into a separate archive.
The stable implementation retains the same executable behavior.
DR-0040 selects the combined wrapper in the sixth lane.
DR-0043 selects guarded ingress in a seventh opt-in lane.
The raw ABI retains the exact combined contract.
The runtime adapter also preserves the earlier empty-FIN rejection for an inconsistent body state with equal counters.

## M4 minimal-worker contract correspondence

DR-0031 adds a proof-only Pulse port for two header builders.
Both implementations satisfy `DNS.Worker.MinimalModel.response_result`.
The model refers to the initial request and destination bytes.
It does not depend on the later contents of aliased stable buffers.

| Obligation | Stable builder | Pulse builder |
| --- | --- | --- |
| Successful length | Exactly 12 when request length and capacity are at least 12. | Same shared model. |
| Rejection | Returns zero and preserves the heap when either length is below 12. | Returns zero and preserves both owned arrays under the same length condition. |
| Request ID | Copies the first two request bytes, including nonzero IDs. | Same shared model. No new ID policy. |
| FORMERR flags | Writes `0x81/0x01`. | Same shared model. |
| Empty-NOERROR flags | Writes `0x80 \| (request[2] & 0x79)` and `request[3] & 0x10`. | Same shared model. |
| Counts and tail | Clears bytes 4 through 11. Preserves every later destination byte. | Same shared model. |
| Ownership domain | Original preconditions permit byte-buffer aliasing. Output uses the initial request bytes. | Requires separate owned arrays and truthful lengths. Preserves source bytes and compatible caller-framed resources. |
| Runtime scope | Default and earlier lanes retain the Low* worker, including header-only helpers. | The fifth lane selects all six minimal-response helpers. Header-only helpers echo IDs without calling the validator. |

The stable postconditions retain their previous guarantees.
The strengthened contracts add exact bytes and rejection behavior without new preconditions.
Stable source preservation is not unconditional when the byte buffers alias.
The Pulse contract does not cover that aliasing domain.

Shared tests cover length boundaries, flag masks, counts, rejection, and destination tails.
Pulse clients cover source preservation, unrelated framed storage, empty arrays, insufficient lengths, and repeated construction after request changes.
An expected-failure client rejects source/destination aliasing.
The implementation proves general contracts, not only the concrete client cases.
The shared correspondence lemma proves equal result lengths and every output byte for two results with the same initial data.

DR-0032 extends this proof slice to the question-echo selector.
Both implementations use `DNS.Worker.QuestionModel` for the name scan and conditional response bytes.

| Obligation | Stable worker | Pulse worker |
| --- | --- | --- |
| Local eligibility | Zero ID, lengths 17 through 271, one question, no other records, and an exact bounded uncompressed name scan. | Same shared model. Neither local predicate establishes full DNS validity. |
| Validator result | The trusted EverParse wrapper can return any byte. Zero means rejection. | A supplied callback returns a byte under an explicit result relation. No assumed implementation or C call. |
| Validator window | Request offset 12, question length equal to name length plus four, within the request buffer. | Same window values over the owned array. The callback must preserve request bytes. |
| Selection | Invalid ID or short header returns zero. Local or validator rejection selects FORMERR. Acceptance selects question NOERROR. | Same relation, conditional on the validator decision. |
| Question output | Exact request length, masked flags, QDCOUNT one, other counts zero, exact question bytes, and unchanged destination tail. | Same shared model. |
| Capacity rejection | A selected question returns zero if capacity is insufficient. There is no FORMERR fallback. Zero results preserve the heap. | Same selection and unchanged owned arrays. |
| Ownership domain | No new preconditions. Exact copying and source preservation require disjoint byte buffers. | Separate owned arrays and truthful lengths. Source and compatible caller-framed resources remain unchanged. |
| Correspondence | Same initial bytes and same validator decision imply equal lengths and output bytes. | No claim that two external validator calls return the same result. |

The callback type has no assumed implementation.
The callback contract specifies final bytes, not a trace of memory operations.
Its result relation can be unconstrained.
Fixed-result callbacks exist in proof clients and standalone candidate C tests.
They do not implement EverParse or add a DNS-validity assumption.

Shared regressions cover malformed and maximum-length names, result limits, zero-ID rejection, exact copying, and destination tails.
Pulse clients cover both validator outcomes, malformed headers, compression, trailing bytes, capacity limits, source preservation, and unrelated storage.
Expected-failure clients reject aliased source/destination ownership and a validator that changes request bytes.

The focused gate is `candidate-worker-verify`.
It requires the stream and table proofs, the worker models, the implementations, and their proof clients.
The standalone C gate extracts the builders, selector, and dispatcher.
The proof clients and the ready result model stay outside extraction.
The fifth opt-in lane selects all six minimal worker helpers.
Stable verification includes all three shared models and their tests.

The actual EverParse bridge uses the existing callback contract.
Its C mapping remains trusted.
See [the worker ABI review](PULSE_WORKER_C_ABI.md) and DR-0033.
The trusted runtime mapping appears in [the worker integration review](PULSE_WORKER_INTEGRATION.md) and DR-0034.
DR-0057 covers the three shell events separately. The C queue still uses the individual helpers.
The worker bridge does not establish full DNS semantics, runtime-validator equivalence, asynchronous lifetime safety, or toolchain promotion.

## M4 send ownership contract correspondence

DR-0025 adds a checked sealed interface; DR-0026 permits guarded serialized table
operations during a send; DR-0027 adds protected per-slot generation identity.
DR-0028 adds strict standalone C extraction and a persistent neutral session ABI.
DR-0030 selects that ABI in the separate send-enabled runtime lane.
The [integration review](PULSE_SEND_INTEGRATION.md) describes the mapping from shadow metadata to live shell state.

`candidate-send-verify` checks the interface, implementation, and client regressions.
`candidate-check` requires this proof gate and `candidate-send-c-smoke`.
Extraction includes the interface and implementation.
All four client roots remain outside extraction.

| Obligation | Stable/runtime boundary | Pulse send proof API |
| --- | --- | --- |
| Descriptor | Stable egress states exact pointer, ID, length and FIN; code/preconditions unchanged | `begin_send` returns those exact fields plus the first matching context reference and a generation exactly one greater than the previous issued generation; missing ID or exhausted identity space leaves resources unchanged |
| Identity lifecycle | The send-enabled C runtime retains the original receipt across callback and queue dispatch. Its persistent session survives runtime-slot reuse. | Sealed idle ownership hides the generation. Box allocation creates a slot at a chosen floor. Only idle destruction frees it. No reset or reseed API. The maximum generation works once, then begin rejects. |
| Pending storage | Unit borrow tokens do not enforce immutability; shell/runtime responsible | Abstract implemented `pending` owns response bytes; separate `reserved_connection` guards table/context/control ownership and a cursor linked to the reserved context |
| Unrelated operations | Shell supports serialized stream events | Guarded lookup/open/close require no response ownership. Open preserves active contexts and duplicate/full rejection. Close rejects the reserved ID; otherwise first-match close updates the reservation cursor as needed |
| Mismatch/replay | Tested C single-slot rejection; no new runtime theorem | ID and generation must both match. Any mismatch returns false with exactly the same buffer and guarded-connection resources. Older-generation notifications cannot release a newer send, even with the same ID/context/buffer. Idle duplicates return false without changing the issued generation |
| Completion/drop | Stable completion has a weak postcondition; external callback trusted | Matching modeled ID/generation removes the originally reserved context using its current cursor, not a fresh first-ID lookup. Returns bytes/table ownership and sealed idle ownership at that generation; preserves all current context values, including unrelated updates |
| Concurrency/domain | Serialized runtime supports other stream events subject to shell rules | One pending send per guarded connection. Guarded serialized table operations and ingress preserve the reserved context. Arbitrary context writes, worker updates, multiple pending sends, and parallel synchronization remain outside this interface. All contexts that share the reserved ID remain protected from ID-based close. |
| External release/namespace | Truthful MsQuic notification, correct routing and no premature recycling required | Still required: matching identity is not quiescence/authenticity evidence. The proof covers one live slot, not cross-slot or recreated-slot replay. Callbacks must retain their identity, route to their original slot, and be drained/retired before slot destruction |

Positive regressions compose framing with exact descriptor inspection, missing-ID
and mismatched-completion rejection, both outcomes, table permutation, unchanged
contexts/input/tail, unrelated framed storage, and writable response reuse.
Reservation regressions cover close/reopen of another stream while pending,
movement of the reserved context, unchanged descriptor/bytes, full/duplicate/
missing/reserved-ID rejection and a duplicate ID moved ahead of the reservation.
Expected-error clients check that direct response writes, table close and a
second begin cannot consume sealed resources, and that idle resources cannot
complete another send; raw reserved-context/control mutation is also rejected.
Identity regressions cover same-ID/context/buffer reuse with all completion/drop
pairs, general rejection of any older generation, wrong ID, future generation,
idle duplicates, missing-ID non-consumption and the final usable generation
followed by repeated no-wrap rejection. Idle counter mutation and destruction
while pending are also rejected by ownership checking. These are test-only
negative checks, not admissions.
The standalone archive adds one unverified C adapter, `ism_pulse_send.c`, but no
F* axiom or deprecated reference allocator. Persistent session contexts prevent
retained descriptors from pointing into temporary per-call snapshots. The C
adapter checks NULL from generated Box allocation, rejects pending destruction,
and tests partial-allocation cleanup. It does not adopt/free caller byte storage.
See [PULSE_SEND_C_ABI.md](PULSE_SEND_C_ABI.md) for exact limits and requirements.
The send-enabled lane retains original callback and queue receipts through a trusted C mapping.
It leaves the default and older mixed lanes unchanged.
Callback routing, namespace draining, truthful transport release, and end-to-end asynchronous lifetime remain unproved.

### Guarded ingress during a pending send

DR-0041 adds `ingress_while_pending` to the checked sealed implementation.
The operation requires ownership of the pending response, guarded connection, message array, and input array.
The caller must establish the first active context for the fragment ID and its message identity.
Missing streams, allocation, and arbitrary C pointers remain outside this contract.

Reserved-ID rejection returns `None` with unchanged resources.
The guard also rejects duplicate contexts with that ID.
Other IDs return `Some phase` after exact combined data/FIN processing.
Protocol rejection can copy the bounded prefix from the shared model.
The input and complete pending response remain unchanged.

The operation retains the descriptor, generation, reserved context, table order, and connection metadata.
Only the selected context's phase and message bytes can change.
The updated snapshot remains inside the sealed reservation.
Matching completion preserves these unrelated context updates.

The reserved-context guarantee covers the record and its buffer identity.
Other message bytes remain unchanged when the caller retains their separate ownership.

DR-0042 adds checked extraction and send ABI version 2 for this operation.
DR-0043 selects guarded ingress in a seventh opt-in lane.
It adds an input check before receive copies and requires matching phases for all active contexts.
The C mapping remains trusted.
See [the guarded ingress integration review](PULSE_GUARDED_INGRESS_INTEGRATION.md) for the inconsistent empty-FIN exception.
The contract follows raw combined ingress, including representable invalid phases.
The runtime's empty-FIN compatibility check remains separate.

## M4 response framing contract correspondence

DR-0023 establishes shared response framing proofs; DR-0024 extracts and selects
that framing in a separate runtime lane. Neither replaces the descriptor/
completion ownership proofs or the runtime's asynchronous lifetime obligations.

| Obligation | Stable boundary | Pulse response port |
| --- | --- | --- |
| Input ownership | Live buffers, bounded source length and destination capacity; destination disjoint from source/context | Separate fully owned source/destination arrays with bounded length/capacity; compatible resources may be framed |
| Success | `prepare_doq_response_send_for_stream` satisfies shared `framing_result`; exact big-endian prefix and payload, unchanged input/context/tail | `frame_response` satisfies the same byte-level result and preserves source ownership/content |
| Rejection | Length above 65535 or capacity below length + 2 returns zero with no heap mutation | Same result, both arrays unchanged; bound checked before addition |
| Empty response | Returns two with a zero prefix when capacity permits | Identical; neither contract validates DNS response semantics |
| Copy helper aliasing | Existing helper preconditions retained; new snapshot-copy/source-preservation facts apply only when disjoint | Copy primitive requires separated array ownership; no aliased-call equivalence claimed |
| Egress/completion | Existing context/FIN/descriptor and cleanup code retained | Framing is synchronous; the standalone send API is not selected by this runtime lane |
| Extraction/runtime | Shared helpers extracted with the stable response wrapper; default and earlier mixed lanes retain it | Checked response archive and C-only adapters select framing in the response-enabled lane; stable descriptor handoff retained |

`lemma_prefix_roundtrip` relates the emitted prefix to the shared ingress
decoder for every representable protocol length; it does not prove a full
send/receive lifecycle. Pure regressions include uint32 maximum rejection;
imperative tests cover short capacity, empty/maximum payloads, exact copies,
unchanged input/tail and an unrelated owned reference. Large array fixtures take
`SizeT` values refined to their real sizes: this avoids assuming wider-than-16-bit
`SizeT` support and makes those fixtures conditional on representable sizes.
The proof slice adds no admission or platform axiom. DR-0024 adds two unverified
C adapters with explicit caller obligations, range checks, artifact/selection
guards and differential tests; see [response ABI review](PULSE_RESPONSE_C_ABI.md).
Source and destination must remain live and exclusively owned for the call;
immutable response storage until completion remains a separate runtime/proof
obligation. Array proofs do not prove that raw C callers establish ownership.

## M4 table contract correspondence

`DNS.QUIC.TableModel` supplies distinctness, swap preservation and membership
lemmas checked by both compilers. The stable multiplexer delegates its existing
distinctness lemma to this model without changing executable behavior or public
types. `DNS.Migration.PulseMultiplexer` implements actual reference/pointer-array
lookup, slot reservation (called allocation) and close, not a value-only pilot.

| Operation | Candidate postcondition and preserved behavior | Difference / remaining obligation |
| --- | --- | --- |
| Lookup | First matching active index; count sentinel iff absent; all storage unchanged | Legacy returns an option pointer; caller must map a successful index to its context |
| Allocation | Capacity sentinel iff duplicate ID or full; rejection changes nothing; success uses the old-count slot, changes only its ID/phase to `ReadingLength`, retains its buffer, increments count, preserves all other contexts | No memory allocator; preallocated slots and their storage remain caller-owned |
| Close | Swap the first match with the last active slot. Decrease the count by one. Preserve all contexts. A miss changes nothing. | The raw Pulse operation returns a Boolean. The stable wrapper returns unit. Both leave the removed slot available. |
| Shell reset and completion by ID | Return 1 on a match or a miss. Use the same close rule for both send outcomes. | C selects the path and updates active flags. A pending Pulse send requires the separate send interface. |
| Ownership | Separate connection reference, pointer array and distinct pool context references; fixed ghost pool independent of mutable ordering; exact snapshot preservation | Uniform full ownership, including an empty active prefix, is stronger than legacy lookup/close's conditional liveness requirements |
| Message storage | Buffer identity preserved; arbitrary compatible message resources are framed and untouched | Table predicates alone do not establish buffer liveness, 65535-byte capacity or separation needed for ingress |

The pool is a ghost finite sequence with a snapshot mapping each reference to
its value, not a runtime allocation or side table. Recursive take/restore
proofs transfer a single reference resource and reassemble the pool; finite
ghost search obtains its index without a new choice or ownership axiom. Lookup
has a decreasing variant on both hit and miss. Bounds prevent count overflow
and close underflow; executable indices use the checked UInt32-to-SizeT cast.
Duplicate IDs on distinct context pointers are permitted on input; lookup and
close choose the first one, while allocation rejects another copy.

Correspondence here is a reviewed mapping of written contracts on the common
owned-table domain, not a cross-heap bisimulation theorem or proof of arbitrary
raw C callers. Candidate tests compose real imperative operations with owned
stack references/arrays and check allocate, reject, close, reuse, unchanged
other contexts and message bytes. The C oracle uses integer slot identities
and checks generated pointer operations independently over permutations and
mutation sequences. Neither fixture testing nor successful C extraction proves
ABI compatibility or runtime ownership establishment.

`candidate-multiplexer-verify` and `candidate-multiplexer-c-smoke` are required
by `candidate-check`. All four new source roots are inventoried; shared test
lemmas remain verification-only in both lanes. Checked extraction retains
cross-module inlining and the bundled Pervasives helper, rejects F* warning 250
and KaRaMeL warnings 2/4/15, and writes only into the lane's
`pulse-multiplexer/` directory. The generated C contains native pointer/index
operations; ghost pool/snapshot arguments erase (an unused snapshot typedef
may remain in the header), with no heap allocator or replacement runtime shim.

DR-0021's first slice added no C adapter. DR-0022 subsequently integrates the port
through two reviewed, unverified table adapters in the separate table-enabled
lane. They materialize local candidate contexts and map operations back to stable
physical slot identities; no generated context casts or message moves are used.
See [PULSE_TABLE_C_ABI.md](PULSE_TABLE_C_ABI.md) for exact caller obligations and
limits. The original M3 mixed gate retains the stable table.
DR-0056 moves the minimal worker lookup into the Pulse dispatcher.
DR-0058 adds the full worker proofs. Full worker extraction and stable promotion remain open.

## M2 contract correspondence

`DNS.QUIC.StreamModel` has no Low*/HyperStack/Steel dependency. The stable
`StreamMapping` retains its public datatype and uses total, round-trip-proved
conversions to the shared model. Its original phase, context, liveness and
mutation postconditions remain, with a new byte-exact copying postcondition.
The model deliberately has a different constructor order: pinned KaRaMeL merges
enum tag types with identical constructor-name lists, otherwise replacing the
stable public `StreamMapping_*` names. The C audit smoke guards all six stable
constructor tags and their one-byte type. Never cast between the two phase
representations; constructor tags also differ from the shell's 0–4 phase codes.
The Pulse implementation uses that same transition and copy-plan code, with
real `Reference.pts_to` and `Array.pts_to` resources. Its loop proves every
copied byte equals the input slice and all other message bytes remain unchanged.
It preserves the input, stream ID and message-array identity; FIN leaves all
message bytes unchanged. No allocation/free or ownership assumptions are added.

Valid phases have body lengths 12–65535, strictly incomplete `ReadingMessage`
counts, or are prefix/terminal phases. Shared universal lemmas preserve validity
from valid input, establish terminal `Done`, and retain body-fragmentation
equivalence. Stable bridge lemmas and the Pulse postconditions establish model
correspondence for all typed states, not just the regression examples. This
does **not** add sanitization of all invalid states: historically representable
`AwaitingFin 0` is still processed by zero-ID FIN. Raw invalid C phase codes
and ownership establishment by C callers are covered by the M3 adapter review
and its explicit trusted caller requirements, not an F* proof of the C adapters.

Pulse requires separate, fully owned context, message and input storage;
read-only shared input borrowing is not implemented. The stable disjointness
and serialization obligations remain. Rejected fragments may still copy a
bounded body prefix before becoming `Done`, exactly as in the original code.
Candidate proof tests call real imperative operations using stack-owned arrays
and references. These proofs do not establish C integration by themselves; M3
adds the separate extraction/ABI/runtime gates below. Neither milestone proves
full-stream fragmentation equivalence, authentication, whole-runtime race
freedom or full DNS semantics.

The dated evidence below describes each milestone at the time of its tests.
See the [M4 inventory review](#m4-inventory-review) for current coverage and the selected runtime.

## M1 validation evidence (2026-09-19)

- Built `Containerfile.candidate` from the checksum-verified release archive and
  ran its default `make candidate-check` as the unprivileged container user with
  empty candidate artifact directories: both pilot proofs, all 37 inventory
  rows, C extraction and strict `-Wall -Wextra -Werror` compile/link/run passed.
  The generated C smoke covers fitting/oversized input and uint32 boundary
  arithmetic using the generated header; it does not assert DoQ semantics.
- Stable container: `make verify` and `make extract c-compile-smoke c-link-smoke`
  passed. Extraction includes the existing EverParse generation/verification
  gate. Warnings remain: ignored binders/skipped checked-cache writes, F*
  extraction warning 250 for library helpers, KaRaMeL warning 15, and C header
  macro redefinitions. This is not a warning-free baseline; no new source
  admissions or runtime interfaces were added.
- `python3 -m unittest discover -s migration/tests -v`: 15 guard tests pass,
  including wrong tool identities, inventory omissions/build-coverage drift,
  artifact routing, and one-root verification that stops at the first failure.
  Running the candidate tool check in the actual stable image also fails closed.
- Full legacy `make verify` with the candidate compiler now gets past the
  multi-file invocation issue and stops at `DNS.Name`'s missing
  `Prims.op_Addition`. Separately, the earlier direct stream probe established
  the removed HyperStack dependency. Neither failure is hidden by removing a
  root from the baseline gate; resolving them belongs to the port.
- Workflow YAML parses locally; hosted CI and branch-protection settings have
  not been executed or changed from this workspace. Latest-release/Rust checks
  remain optional; they are not evidence for M1 C-path readiness.

## M2 validation evidence (2026-09-20)

- Pinned candidate container: `make candidate-check
  CANDIDATE_LANE=candidate-v2026.09.13-m2-final` passed using fresh lane output
  directories. All six roots verified: shared model and regressions, real
  Pulse stream implementation and imperative regressions, and the two original
  pilots. The 43-row inventory and strict value-only C compile/link/run passed.
  Provenance and inventory are under that lane's `dist/` directory.
- Pulse regressions exercise split prefixes and actual copied bytes, fragmented
  body/excess-byte bounds, unchanged input and unrelated framed storage, FIN,
  repeated FIN, zero/nonzero ID, and terminal/invalid body states. The shared
  pure regressions additionally cover minimum/maximum lengths and uint32
  overflow rejection. These are proof-checked tests, not extracted Pulse tests.
- `python3 -m unittest discover -s migration/tests -v`: all 20 guard tests pass,
  including candidate source omission, build-root coverage, lane isolation and
  required stream tests. Workflow YAML parses locally; hosted CI was not run.
- The first stable C link run exposed cross-module enum-tag deduplication.
  The shared constructor order and explicit conversions now keep its tags
  distinct from the stable ABI; the C audit smoke checks all stable tag names,
  values and width. No C adapter, shell behavior or stable tool pin was changed.
- After that fix, the stable container passed full `make verify` (also required
  by `make extract`), EverParse generation/verification, `make extract`,
  `c-compile-smoke`, `c-link-smoke`, and every `msquic-runtime-*-smoke`: compile,
  link, lifecycle, listener, connection callbacks and live loopback stream.
  These exercise the stable Low* implementation using the shared model, not
  the Pulse port. The public `DNS_ShellBoundary.h`, `DNS_ShellResponseBoundary.h`
  and `DNS_Protocol.h` contents match the pre-refactor generated headers exactly
  after excluding their generation banners.
- Existing warning debt remains: ignored binders/checked-cache writes, F*
  library extraction warning 250, KaRaMeL GC/list warning 15, and redefined
  `KRML_CHECK_SIZE`. No new source admissions or unverified adapters were added;
  passing these gates does not close the remaining trusted boundaries.

## M3 validation evidence (2026-09-22)

- Pinned candidate container: `make candidate-check
  CANDIDATE_LANE=candidate-v2026.09.13-m3-final` passed with fresh candidate
  directories. All six proof roots and the 43-row verification/extraction
  inventory pass. Both value-pilot and real reference/array stream C gates pass.
  Source/product hashes, bundle identities and C target are recorded in that
  lane's `pulse-stream/stream-manifest.json` alongside the generated C/archive.
- Real-port C review found only native pointers/integers, bounded copy loops
  and local context updates: ghost ownership/validity proofs erase, and no heap
  allocator, GC or missing Pulse runtime primitive is linked. Checked extraction
  succeeds with cross-module inlining and the bundled Pervasives helper; the
  executable SizeT casts retain the same proved bounds. No new proof admissions
  or assumptions were introduced. An ignored-binder warning remains; strict
  real-port extraction/KaRaMeL and C warning gates pass.
- Stable container passed `make verify extract c-compile-smoke c-link-smoke`
  and all six `msquic-runtime-*-smoke` gates with the default Low* implementation.
  `make pulse-integration-check` then passed both in the default mixed lane and
  against the fresh `candidate-v2026.09.13-m3-final` archive, with integration
  outputs set to `dist/pulse-integration-v2026.09.13-m3-final` and the matching
  `obj/` directory. This includes stable verification, EverParse generation/
  verification and extraction, archive checks, strict adapter compilation,
  actual shell-object selection checks, all C/audit and MsQuic gates, callback
  tests and live loopback with Pulse ingress/FIN selected.
- The differential executable passes 1071 combinations of typed states,
  fragment lengths/prefixes and FIN ID bytes, comparing phase/result and all
  65535 message bytes, including preserved historical invalid-state behavior.
  Raw unrepresentable states are tested only against the rejecting adapter,
  not invoked outside the old implementation's contract. Standalone C tests
  additionally exercise all minimal-message splits, capacity/alias failures,
  maximum message size, unchanged input and guard bytes.
- The standalone extracted C plus candidate marshaler passes native Clang
  AddressSanitizer/UndefinedBehaviorSanitizer tests. The initial GCC sanitizer
  link could not find the host runtime libraries; Clang's installed runtimes
  supplied this supplemental check. It is not a sanitizer run of the full server.
- All 34 migration guard tests pass, including wrong ABI/pins/target, changed
  source/archive, incomplete manifests, unexpected archive/runtime dependencies
  and missing Pulse/retained legacy ingress selection. Workflow YAML parses and
  `git diff --check` passes. Hosted CI and branch protection were not run/changed.
- Stable public `DNS_ShellBoundary.h`, `DNS_ShellResponseBoundary.h` and
  `DNS_Protocol.h` bodies remain identical to the pre-refactor ABI (excluding
  generation banners). Stable extraction warning 250, KaRaMeL GC/list warning
  15 and `KRML_CHECK_SIZE` redefinition debt remain; no whole-build warning-free
  claim is made. The two new C marshalers are explicitly recorded in the
  [trusted inventory](THREAT_MODEL.md) and [ABI contract](PULSE_C_ABI.md).
  Stable defaults/pins remain unchanged; M4/M5 are not closed.

## M4 first table slice validation evidence (2026-10-01)

- Pinned candidate container: `make candidate-check
  CANDIDATE_LANE=candidate-v2026.09.13-m4-final` passed, initially with fresh lane
  output directories and again after final build-guard edits. All ten proof
  roots and the 47-file inventory pass. Required C gates cover the original
  value pilot, real stream ingress/FIN and standalone table port separately.
- Table proof regressions compose lookup, empty/missing close, successful and
  rejected allocation, first/last close, slot reuse and preservation of other
  contexts and framed message bytes. The sequence test uses explicit SMT fuel
  (`--z3rlimit 100`); it adds no admission or assumption. Shared permutation
  regressions also verify in the stable lane.
- Strict table C compilation/link/run passed 15,520 state/byte comparisons
  covering all four-slot permutations, capacities 0–4, all active prefix
  lengths, duplicate and distinct IDs, missing IDs, first-match behavior and
  chained close/reopen operations. Every check includes the whole pointer
  table, context fields and all four 65535-byte message buffers. Native Clang
  AddressSanitizer/UndefinedBehaviorSanitizer also passed the same tests; this
  is supplemental table-only evidence, not a sanitizer run of the full server.
- Generated table C review found bounded native loops/indexing, context updates
  and pointer swaps; pool/snapshot/ownership proofs erase. No allocation, GC,
  assumed Pulse runtime primitive or new unverified adapter is introduced.
- Stable container: full `make verify`, `make extract` (including EverParse),
  both C smoke gates and all six `msquic-runtime-*-smoke` targets passed. Public
  `DNS_ShellBoundary.h`, `DNS_ShellResponseBoundary.h` and `DNS_Protocol.h` bodies
  match the M3 baseline hashes after excluding generation banners. Existing
  F* extraction warning 250, KaRaMeL warning 15 and C macro redefinition debt
  remain; this is not a warning-free whole-project build.
- Stable-image `make pulse-integration-check
  CANDIDATE_LANE=candidate-v2026.09.13-m4-final` passed against the final archive:
  manifest/selection checks, 1071 ingress/FIN differential comparisons, C smoke
  gates and every MsQuic gate including live loopback. This still selects only
  Pulse ingress/FIN with the stable table; it is not table integration evidence.
- All 36 migration guard tests pass, including new required table proof/C gate
  and verification-only regression coverage checks. Workflow YAML parses and
  `git diff --check` passes; hosted CI and branch protection were not run/changed.

## M4 table integration validation evidence (2026-10-01)

- Pinned candidate `make candidate-check
  CANDIDATE_LANE=candidate-v2026.09.13-table-integration` passed from a fresh lane
  and again after the final ABI/provenance edits. All ten proof roots, the 47-file
  inventory, existing pilot/stream gates, 15,520 direct table comparisons and new
  neutral table ABI tests pass. Both checked archives and manifests are recorded
  under that lane; no F* contract, proof root or tool pin changes in this slice.
- Stable container passed `make verify extract`, both C smoke targets and all six
  MsQuic targets with defaults, then `pulse-integration-check` and
  `pulse-table-integration-check` against those archives. Both mixed lanes pass
  the 1071 ingress/FIN differential comparisons and all C/MsQuic smokes, including
  callback and live loopback tests. Table selection is checked on the exact
  compiled shell/adapter objects used by the table-enabled runtime gates.
- The table-enabled lane passed 32,832 comparisons against the independently
  compiled baseline shell: every four-slot permutation/capacity/prefix, distinct
  and duplicate IDs, lookup/idempotent open, reset, both direct and dispatched
  completion outcomes, chained reuse and complete ingress/FIN/close sequences.
  Comparisons include physical pointer identity, all fields/permutation/flags
  and all message bytes. Invalid descriptors are separately rejected without
  writeback; the baseline is not invoked outside its contract.
- New neutral-ABI tests check null/wrapped/undersized/aliased message descriptors,
  bad permutations/counts/operations/phases, all representable phase tags and
  exact no-write failure behavior. They also pass native Clang AddressSanitizer
  and UndefinedBehaviorSanitizer. This is adapter/table-only sanitizer evidence,
  not a sanitizer run of the whole server.
- All 42 migration guard tests pass, including table manifest source/product
  drift, wrong target, archive/shim checks and missing Pulse/retained legacy
  cleanup selection. Workflow YAML parses and `git diff --check` passes; hosted
  CI and branch protection were not run/changed. The three public stable header
  body hashes remain unchanged. Existing stable warning 250/15 and C macro
  redefinition debt remain; strict new candidate/adapter C compilation passes.
- Two new table adapters and selected cleanup dispatch are explicitly recorded
  in the trusted inventory and table ABI review. No ownership theorem for raw C
  or new completion-lifetime proof is claimed. Default and M3-only behavior/pins
  remain available; the remaining M4 surfaces and M5 promotion are still open.

## M4 response framing proof validation evidence (2026-10-02)

- Pinned candidate `make candidate-check
  CANDIDATE_LANE=candidate-v2026.09.13-response-proof` passed from a fresh lane:
  51 inventoried files, 14 candidate proof roots, and all existing pilot/stream/
  table C gates. Response model/implementation/tests are explicitly candidate
  proof-only, not extracted or runtime-selected. The table gate still passes
  15,520 direct comparisons and neutral ABI checks.
- Shared proof regressions cover empty/max protocol length, short/exact capacity,
  prefix byte boundaries and uint32 overflow rejection. Real Pulse array tests
  check source/tail preservation, no-write rejection and an unrelated owned
  reference. Maximum-size fixtures use actual representable `SizeT` arguments,
  not a new target-width assumption. The universal framing and prefix round-trip
  contracts verify without new admissions or additional SMT resource overrides.
- Stable `make verify extract`, both C smoke gates and all six
  `msquic-runtime-*-smoke` targets passed, including EverParse verification and
  live loopback. The strengthened stable framing wrapper retains every original
  precondition. Its C smoke now checks 120 combinations of payload length,
  capacity and FIN code, comparing all source/output bytes, guards and context
  fields, including 65535-byte success and 65536-byte rejection. These are
  stable generated-C tests, not tests of extracted Pulse response code.
- Stable-image `pulse-integration-check` and `pulse-table-integration-check`
  passed against the new lane's checked archives/manifests. Both passed 1071
  stream differential comparisons and every C/MsQuic gate; the table-enabled
  lane also passed 32,832 baseline shell comparisons. Both retain stable response
  framing. No new runtime selection macro, archive or adapter is introduced.
- Public `DNS_ShellBoundary.h`, `DNS_ShellResponseBoundary.h` and `DNS_Protocol.h`
  body hashes are unchanged (generation banners excluded). C review confirms
  the shared rejection/shift/cast helpers and erased proof snapshots; existing
  recursive stable copying and descriptor construction remain. New helper
  declarations are internal to the stable bundle. Existing stable extraction
  warning 250/15 and C macro redefinition debt remain.
- All 44 migration guard tests pass, including required response proof roots,
  isolated caches, stable model extraction and verification-only candidate
  response coverage. Workflow YAML parses and `git diff --check` passes. Hosted
  CI/branch protection were not run or changed. DR-0023 and the trusted inventory
  distinguish synchronous framing from the still-open descriptor/completion
  lifetime proof; M4/M5 and stable toolchain promotion remain open.

## M4 response framing C integration evidence (2026-10-02)

- Pinned candidate `make candidate-check
  CANDIDATE_LANE=candidate-v2026.09.13-response-integration` passed from a fresh
  lane and again after the final gate edits. All 51 inventoried files, 14 proof
  roots and existing pilot/stream/table C gates remain covered. Shared response
  semantics and `PulseResponse` now have checked C extraction coverage; proof
  tests remain verification-only. All three archives have current manifests.
- Strict response C compilation and direct/neutral-ABI smoke passed 240 complete
  byte comparisons: empty, byte-boundary, near-maximum and maximum payloads,
  short/exact/extra capacity and multiple input patterns. Descriptor checks cover
  null/nonempty input, length/capacity mismatch, overlapping and wrapped address
  ranges, valid adjacent slices and a null empty source. Invalid descriptors are
  never passed directly to generated code outside its verified preconditions.
- Native Clang AddressSanitizer/UndefinedBehaviorSanitizer passed the generated
  response code and candidate adapter tests. The first run encountered the
  sandbox tracing restriction on LeakSanitizer; the same binary passed outside
  the sandbox. This is response/neutral-adapter evidence, not a sanitizer run of
  the stable adapter, mixed runtime or full server.
- Generated C review confirms bound-before-addition rejection, correct shift/
  truncation, a bounded native copy loop, erased proofs and no allocation or
  assumed Pulse runtime shim. The response archive has exactly the generated
  object and neutral adapter, with only the expected generated framing symbol
  as an unresolved cross-object dependency. No new F* precondition or admission.
- Stable `make verify extract`, EverParse, both C smoke gates and all six MsQuic
  gates passed. Public stable shell, response and protocol header body hashes
  remain identical, excluding generation banners. Existing stable extraction
  warning 250/15 and C macro redefinition debt remain.
- Stable-image `pulse-integration-check`, `pulse-table-integration-check` and
  `pulse-response-integration-check` passed against the candidate archives.
  The response lane passed 1,440 comparisons against independently compiled
  baseline shell code: all six phases, zero/max/missing IDs, both FIN values,
  empty/max/oversized payloads and short/exact capacities, all source/output
  bytes, guards and complete connection preservation. Invalid descriptor and
  context-overlap rejection is tested only on the new adapter, not outside the
  baseline's preconditions. Every mixed lane passes 1071 stream comparisons;
  table/response lanes also pass 32,832 table comparisons and all C/MsQuic gates,
  including real callback/live-loopback response submission and completion.
- The required isolated handoff smoke passes against the actual adapter and
  extracted archive: exact context/pointer/framed length, FIN codes 0/1/255,
  empty/nonempty success and no handoff on rejection. Its test-only descriptor
  observer is never linked into the real differential or MsQuic gates.
- All 51 migration guard tests pass, including strict response extraction,
  separate older lanes, manifest source/product drift and ABI/target/pin checks,
  archive/runtime-shim rejection and actual Pulse selection with the stable
  descriptor handoff retained. Workflow YAML parses and `git diff --check`
  passes; hosted CI and branch protection were not run/changed. DR-0024 and the
  trusted inventory record the two new C adapters and the still-open descriptor/
  completion ownership proof. Stable defaults/pins are unchanged; M4/M5 remain open.

## M4 send ownership proof evidence (2026-10-02)

- `candidate-send-verify` passed on the locked native candidate bundle in
  `candidate-v2026.09.13-send-proof`. The interface and its real implementation
  are checked before the client tests. The three new roots are proof-only;
  inventory coverage is now 54 files and 17 candidate proof roots.
- Full pinned-container `make candidate-check
  CANDIDATE_LANE=candidate-v2026.09.13-send-final` also passed from a fresh
  artifact directory: all proof roots and existing pilot/stream/table/response
  extraction and C smokes, including 15,520 direct table comparisons and 240
  response byte comparisons. All three C archive manifests were regenerated.
- All three stable-image mixed integration targets passed against those archives,
  reusing the stable extraction already checked above: 1,071 stream comparisons
  in each lane, 32,832 table comparisons in the table/response lanes, 1,440
  response comparisons and the descriptor handoff spy in the response lane,
  plus both C gates and all six MsQuic gates in each lane. These tests continue
  to select stable send handoff/completion; they do not exercise a Pulse send ABI.
- The positive client composes response framing with missing-ID rejection,
  exact pointer/ID/length/FIN inspection, unchanged pending state on a mismatched
  completion, first-match table close, unchanged input/tail/context values,
  preserved unrelated resources, writable response recovery and a second send
  with zero length and FIN false. Both completion and drop outcomes are checked.
  Chained exact snapshots use the same SMT resource limit of 100 as the existing
  table sequence regressions; production send proofs use the default limit.
- Four expected-error clients require Pulse resource error 228 for writing a
  pending buffer, closing the reserved table, beginning a second pending send,
  and completing from idle ownership. Their diagnostic state dumps are expected;
  successful verification of any of these bad clients fails the test gate.
  No expected-failure definition is extracted or used as a production lemma.
- Stable `make verify extract`, EverParse generation/verification, both C smoke
  gates and all six MsQuic gates passed, including real loopback send/completion.
  The shell, response and protocol public header bodies are unchanged, excluding
  generation banners. Existing extraction warning 250/15 and macro redefinition
  debt remains; the stable egress change only strengthens pointer correspondence.
- All 53 migration guard tests pass, including required implementation-before-
  client checking, isolated proof caches and exclusion of send roots from both
  extraction lanes. Workflow YAML parses and `git diff --check` passes. Hosted
  CI/branch protection was not run/changed; CI job identities are retained.
- DR-0025 and the trusted inventory record the conservative whole-connection
  reservation, unproved external quiescence and same-ID replay obligations.
  No send C code or adapter is selected, and runtime unit borrow tokens are not
  replaced. Per-stream reservation refinement and runtime integration remain next;
  M4/M5 and end-to-end asynchronous lifetime guarantees are not complete.

## M4 per-stream reservation proof evidence (2026-10-03)

- Pinned-container `make candidate-check
  CANDIDATE_LANE=candidate-v2026.09.13-reservation-final` passed, including all
  shared models, pilots, send roots, strict C extraction and stream/table/response
  smokes. Existing C tests retain 15,520 direct table comparisons and 240 response
  byte comparisons; all three handoff manifests were regenerated for this build.
- The checked send interface/implementation and both client modules pass with
  the pinned candidate bundle. `pending` retains response bytes separately from
  `reserved_connection`; table operations require only the latter. Production
  proofs retain the default SMT resource limit; the new interleaving regressions
  use 100, as do the existing send/table sequence tests. No admissions added.
- Existing framing-to-send, mismatch, completion/drop, reuse and four negative
  ownership regressions remain checked. New interleavings cover a reserved last
  slot moving on unrelated close, repeated close/reopen while the send waits,
  full/duplicate/missing/reserved-ID rejection, unchanged descriptor/response,
  exact retirement and preservation of the other stream's updated ID/phase/buffer.
- A three-context regression starts with `[other, reserved, duplicate-ID]`,
  closes `other`, and checks that completion removes `reserved` from
  `[duplicate-ID, reserved, other]`. The duplicate remains active; both completion
  and drop outcomes are verified. This tests exact context identity, not a
  strengthened unique-ID precondition or a fresh first-ID lookup on completion.
- Two additional expected-error clients reject raw reserved-context writes and
  direct reservation-slot mutation. Removing their expected-error annotations in
  temporary audit clients confirms missing reference ownership (error 228), not
  syntax errors. All six negative clients are test-only and never extracted.
- Stable `make verify`, `make extract`, EverParse and both C smoke gates passed.
  Shell/response/protocol public header body hashes remain unchanged, excluding
  generation banners. Existing extraction warning 250/15 and macro redefinition
  debt remains. Neither the extracted multiplexer nor any C adapter was modified.
- All six default MsQuic gates and all three mixed integration lanes passed
  against the regenerated candidate archives, including live loopback send and
  completion. The mixed lanes retain 1,071 stream comparisons each, 32,832 table
  comparisons in the table/response lanes, and 1,440 response comparisons plus
  descriptor handoff checks in the response lane. These exercise existing runtime
  code, not a Pulse send ABI; no new runtime-lifetime guarantee is claimed.
- The inventory covers 55 files and 18 candidate roots. All four send roots are
  required and proof-only; all 53 migration guard tests and `git diff --check`
  pass. DR-0026 records serialized, guarded lifecycle access—not arbitrary context
  writes, new ingress/worker APIs, concurrent synchronization or runtime ownership.
  Notification identity/replay, transport quiescence and send C integration remain
  open; the stable toolchain and runtime selection are unchanged.

## M4 send-notification identity proof evidence (2026-10-06)

- Fresh pinned-container `make candidate-check
  CANDIDATE_LANE=candidate-v2026.09.13-identity-final` passed: all shared/pilot/
  send proofs, inventory, strict C extraction and stream/table/response/value
  smokes. The table gate retains 15,520 comparisons; the response gate retains
  240 direct/ABI byte comparisons. All three C handoff manifests were regenerated.
- The pinned candidate checks the send interface, implementation and all three
  client modules. Production proofs retain the default SMT resource limit;
  lifecycle regression sequences use 100, like the existing send/table tests.
  All five send roots remain proof-only, with implementation verification before
  clients and no new admission, assumed ownership primitive or runtime adapter.
- Generation advancement is a universal begin postcondition, not merely a test
  observation. A checked general client preserves both sealed resources for any
  older generation and either outcome. Concrete traces reuse the same stream ID,
  context and response array, exercise all four completion/drop pairs, reject
  wrong IDs and future generations, and reject duplicates before/after sends.
- Exhaustion tests show that a missing ID does not consume the final generation,
  `UINT64_MAX` can complete/drop normally, and repeated subsequent starts reject
  without wrap, byte mutation or table cleanup. Existing framing, compaction,
  duplicate-ID reordering and unrelated-lifecycle regressions still pass.
- Eight expected ownership-error clients are required. The two new tests forbid
  idle counter mutation and pending-slot destruction. Unannotated temporary
  audit clients fail specifically for missing `Box.pts_to` and `idle` ownership
  (error 228), respectively, not syntax or unrelated inference errors.
- Stable-container `make verify` and `make extract c-compile-smoke c-link-smoke`
  passed, including EverParse generation/verification. Existing extraction
  warning 250, KaRaMeL warning 15 and macro-redefinition debt remain. No stable
  source, C adapter, public ABI, runtime selection or toolchain pin was changed.
- All 53 migration guard tests and `git diff --check` pass. The updated inventory
  covers 56 files and 19 candidate roots, including the new identity regressions;
  guards require the new root and exclude it from both extraction paths.
- DR-0027 records the limited namespace: per live slot, not across slot
  destruction/recreation or misrouted callbacks. Supported Box allocation/free
  replaces the proof-only caller-owned control reference; allocation/failure and
  teardown mapping need C review. Transport quiescence, routing/namespace
  retirement and send integration remain external/open. Mixed-runtime/MsQuic
  suites and hosted CI were not rerun for this proof-only slice.

## M4 standalone send C boundary evidence (2026-10-07)

- Fresh pinned-container `make candidate-check
  CANDIDATE_LANE=candidate-v2026.09.13-send-c-final` passed: all shared/pilot/send
  proofs, inventory, strict extraction and value/stream/table/response/send C
  smokes. The inventory still covers 56 files and 19 candidate proof roots;
  the send interface/implementation now also have extraction coverage. All
  three send proof clients remain verification-only, including the eight
  expected ownership failures. No F* source, contract, admission or pin changed.
- Strict send extraction uses the real Box primitives and standard option
  datatype dependency, without relaxing fatal F* warning 250 or KaRaMeL
  warnings 2/4/15. Generated C uses native persistent records, uint64 identity
  comparisons, guarded increment, bounded table operations and allocation/free;
  there is no unresolved Pulse ownership primitive or handwritten Box shim.
  The adapter handles generated NULL allocation before any dereference and
  guards pending-only functions against the generated impossible-tag aborts.
- Direct generated-C tests passed 25,920 identity/permutation/byte comparisons:
  all four-context permutations, every capacity/active-prefix pair, duplicate
  and distinct IDs, missing/max IDs, ordinary/final/exhausted generation floors,
  both completion outcomes, exact descriptors, mismatch preservation and cleanup.
  Neutral-header-only tests passed ten interleaving/reuse sequences plus invalid
  descriptor, alias, exhaustion, idle/pending dispatch and unchanged-byte checks.
  Link-only allocation fault injection passed both failure points, partial
  cleanup, pending-destruction rejection and balanced normal teardown.
- Host Clang 22.1.8 AddressSanitizer/UndefinedBehaviorSanitizer and leak checks
  passed direct generated-C, neutral-ABI and allocation-failure binaries built
  from the final candidate output and its pinned headers. The candidate GCC
  image lacks sanitizer libraries, so this supplemental check used host Clang.
  Initial sandbox runs hit LeakSanitizer's tracing restriction; the same
  binaries passed outside the sandbox. This is standalone send/adapter evidence,
  not a sanitizer check of the full server or mixed runtime.
- All four C archives have checked manifests. The send manifest covers its
  interface/implementation, proof clients, adapter, neutral/shared headers, C
  tests and build/provenance inputs. Archive checks require exactly the generated
  and adapter objects, allow reviewed native allocator/abort dependencies and
  reject unresolved Pulse primitives or allocation-test hooks. All 60 migration
  guard tests and `git diff --check` pass.
- Stable `make verify extract`, EverParse, both C smoke gates and all six default
  MsQuic gates passed, including live loopback. All three stable-image mixed
  integration targets also passed against the final candidate archives, reusing
  that checked stable extraction with `make -o extract`. Each lane retains 1,071
  stream comparisons and both C/all six MsQuic gates; table/response lanes retain
  32,832 table comparisons, and the response lane retains 1,440 response
  comparisons plus descriptor handoff checks. Existing extraction warning 250/15
  and macro-redefinition debt remains. Hosted CI was not run.
- DR-0028 and [PULSE_SEND_C_ABI.md](PULSE_SEND_C_ABI.md) record persistent context
  identity, sealed counter preservation on idle metadata reload, borrowed byte
  storage, allocation/failure/teardown and caller obligations. The new adapter is
  explicitly unverified TCB. None of the default or mixed runtime lanes links
  the send archive; their tests do not establish runtime send ownership. Original
  callback identity/routing, namespace retirement and truthful transport release
  still require runtime integration/review. M4/M5 and toolchain promotion remain
  open; this slice completes standalone extraction only.

## M4 send runtime integration evidence (2026-10-09)

- The pinned candidate image passed `make candidate-check` in `candidate-v2026.09.13-send-runtime`.
  The gate checked all existing proofs, extracted the C ports, and ran their standalone tests.
  Send extraction retained strict F* and KaRaMeL warning checks.
  No F* source, proof contract, or toolchain pin changed.
- The stable image passed `make verify extract`, both C smoke gates, and all six default MsQuic gates.
  Extraction also ran the EverParse generation checks.
  Existing stable extraction and macro-redefinition warnings remain.
- All four opt-in integration gates passed against the final candidate archives.
  They reused the checked stable extraction with `make -o extract`.
  Each lane passed its C and MsQuic gates, including a live loopback exchange.
  The send lane retained 1,071 stream comparisons, 32,832 table comparisons, and 1,440 response comparisons.
  It also passed the descriptor-handoff check.
- The new runtime fixture passed replay, interleaving, allocation-failure, submission-failure, exhaustion, and teardown tests.
  It covered reused runtime records, old queued receipts, full queues, reserved-phase mismatch, and exact-context cleanup after duplicate-ID compaction.
  The connection fixture retained pending state after early shutdown and closed the slot only after send release.
- Host Clang 22.1.8 passed supplementary AddressSanitizer and UndefinedBehaviorSanitizer runs with leak detection enabled.
  These runs instrumented all four candidate ports, their adapters, the stable generated boundary, and the selected C runtime.
  The runtime fixture and connection fixture passed.
  The build used separate stable and candidate runtime headers for their generated sources.
  These diagnostics supplement the pinned build gates.
- All 62 migration guard tests passed.
  They cover required archive selection, source drift, forbidden legacy completion calls, and separation from existing lanes.
  Workflow YAML parsed, and `git diff --check` passed.
  Hosted CI did not run.
- DR-0030 records the opt-in selection and persistent-session design.
  [PULSE_SEND_INTEGRATION.md](PULSE_SEND_INTEGRATION.md) records shadow correspondence, native cookie representation, original identity, release, and namespace obligations.
  The trust inventory includes the new C mapping and test-only allocation hooks.
  M4 remaining imperative ports and M5 promotion remain open.

## M4 minimal-worker proof evidence (2026-10-12)

The focused candidate gate passes for the shared model, shared tests, Pulse builders, and Pulse clients.
The aliasing client produces its expected proof failure.
Both implementations use the same exact-byte contract.
The shared correspondence lemma proves equal output lengths and equal bytes for equal initial data.

The stable image passes this command:

```bash
make verify extract c-compile-smoke c-link-smoke \
  msquic-runtime-compile-smoke msquic-runtime-connection-smoke \
  msquic-runtime-link-smoke msquic-runtime-lifecycle-smoke \
  msquic-runtime-listener-smoke msquic-runtime-stream-smoke
```

This command includes EverParse generation and verification.
The extraction search path now includes `src/concurrency` for the proof-only dependency.
It does not add a worker-model extraction root.
The generated shell and response C files differ from their prior versions only in the generator-command comment.

The candidate image passes `make candidate-check CANDIDATE_LANE=candidate-v2026.09.13-worker-proof`.
This gate includes the worker proofs and all existing candidate proof, extraction, and standalone C gates.
The candidate gate does not run Rust.

All four mixed gates pass in the stable image:

```bash
make -o extract pulse-integration-check pulse-table-integration-check \
  pulse-response-integration-check pulse-send-integration-check \
  CANDIDATE_LANE=candidate-v2026.09.13-worker-proof
```

These gates reuse the successful stable extraction.
Each lane passes both C gates and all six MsQuic gates.
The send-enabled lane retains 1,071 stream comparisons, 32,832 table comparisons, and 1,440 response comparisons.
Its replay, interleaving, failure, and teardown fixture also passes.
These gates test existing ports, not runtime integration of the new Pulse worker.
Hosted CI did not run.

The local guard suite passes all 63 tests.
The source-inventory gate also passes.
The new guard requires all four proof roots, separate proof caches, and exclusion from extraction and runtime selection.

Local proof options use fuel 4 and solver limit 30 for the new imperative proofs.
The stable builders also split queries explicitly.
The proofs use no new admission, axiom, lax verification flag, or solver-warning suppression.
Stable extraction retains its existing pipeline and warning debt.
Protocol GC/list warnings and the EverParse macro redefinition remain outside this slice.

The new prose passes the STE linter.
This result does not establish full ASD-STE100 compliance.
The skill does not include the official approved-word dictionary.

## M4 worker C/ABI and EverParse evidence (2026-10-17)

The pinned candidate image passed `make candidate-check` in `candidate-v2026.09.13-worker-c`.
This includes all worker proofs, strict worker extraction, and all existing candidate gates.
KaRaMeL required `-fparentheses` for strict C compilation.
No warning suppression or assumed Pulse primitive was necessary.

The direct generated-API test passed 93,954 comparisons.
The neutral ABI test passed another 93,954 comparisons.
These tests use callback results zero, one, and 255.
They check exact bytes, source and tail preservation, callback arguments, invocation counts, capacity failures, and invalid descriptors.

The pinned stable image passed `make verify`, `make extract`, and all C/MsQuic smoke gates.
It also passed `pulse-worker-everparse-check` against the candidate archive.
The actual EverParse comparison passed 31,318 cases against the extracted stable worker.
Separate bridge tests checked real validator rejection and source preservation.
All four existing mixed runtime gates passed.
They still select the stable worker.

Native Clang address and undefined-behavior sanitizer tests passed for the direct API, neutral ABI, and actual EverParse comparison.
The builds used separate headers from the pinned candidate and stable images.
The candidate image lacks sanitizer runtime libraries.
The native tests are supplementary evidence, not new CI requirements.

All 71 migration guard tests passed.
The inventory gate and `git diff --check` passed.
The stable generated shell-boundary and response-boundary C files retain their previous hashes.
Existing stable extraction and macro-redefinition warnings remain.
Hosted CI was not run during this task.

DR-0033 records the ABI and trust limits.
Runtime integration remains the next worker item.

## M4 worker runtime integration evidence (2026-10-18)

The pinned candidate image passed `make candidate-check CANDIDATE_LANE=candidate-v2026.09.13-worker-runtime`.
The pinned stable image passed `make verify`, `make extract`, both C smoke gates, and all six MsQuic smoke gates.
The actual EverParse bridge gate passed 31,318 comparisons.

All five mixed gates passed against the final candidate manifests:

```bash
make pulse-worker-everparse-check pulse-worker-integration-check \
  pulse-integration-check pulse-table-integration-check \
  pulse-response-integration-check pulse-send-integration-check \
  CANDIDATE_LANE=candidate-v2026.09.13-worker-runtime
```

The new shell differential passed 62,674 comparisons across both question-selector entry points.
It checked exact output, unchanged source and metadata, tails, stream phases, missing IDs, duplicate IDs, and compaction.
Negative tests checked invalid tables, numeric ranges, aliases, ABI mismatch, retirement, and pending sends.
The runtime test passed 20 combinations of request, capacity, completion/drop, and submission outcomes.
A separate scenario checked reset before response preparation.

Queued tests checked fragmented ingress, FIN, ready events, response bytes, pending-buffer protection, and notification replay.
The new lane also passed all earlier differential tests and C/MsQuic gates, including live loopback.
Compiled-object checks required the worker ABI and actual EverParse bridge.
The default lane and earlier four lanes retained their previous selection.

Native Clang AddressSanitizer and UndefinedBehaviorSanitizer runs passed for both new test binaries.
These builds instrumented all five candidate ports, their adapters, stable generated C, and the selected shell/queue path.
They used separate headers from the pinned candidate and stable images.
These native tests supplement CI and are not new CI requirements.

All 74 migration guard tests passed.
The stable generated shell-boundary and response-boundary C files retained their previous hashes.
Existing stable extraction and macro-redefinition warnings remain.
Hosted CI was not run during this task.

DR-0034 records the narrower direct-call domain during pending sends.
The new adapter remains trusted C.
This evidence does not establish external-validator equivalence, asynchronous ownership correspondence, or full DNS semantics.
Remaining M4 ports and M5 promotion remain open.

## M4 header-only worker integration evidence (2026-10-18)

The pinned candidate image passed `make candidate-check CANDIDATE_LANE=candidate-v2026.09.13-worker-headers`.
The final worker gate also passed after the guard-test cleanup.
Strict extraction emits separate header and question objects.
The direct generated-API test passed 297,990 comparisons.
The neutral ABI test passed another 297,990 comparisons.

The pinned stable image passed `make verify`, `make extract`, both C smoke gates, and all six MsQuic smoke gates.
The stable shell-boundary and response-boundary C files retained their previous hashes.

All five integration lanes passed against the final manifests:

```bash
make -o extract pulse-worker-everparse-check pulse-worker-integration-check \
  pulse-integration-check pulse-table-integration-check \
  pulse-response-integration-check pulse-send-integration-check \
  CANDIDATE_LANE=candidate-v2026.09.13-worker-headers
```

This command reused the completed stable extraction.
The artifact guard first rejected a stale send manifest after a test-file cleanup.
The final candidate run regenerated all manifests before the successful integration run.

The actual EverParse bridge comparison passed 33,110 cases.
The shell differential passed 198,774 comparisons across all six response helpers.
It checked nonzero IDs, exact header masks, source and tail preservation, capacities, phases, first-match lookup, and rejection.
The header helpers made no validator calls.
Pending-send tests covered both reserved and unrelated stream IDs.
Runtime tests protected the full borrowed buffer and permitted header preparation after matching completion.

Native Clang AddressSanitizer and UndefinedBehaviorSanitizer runs passed for four binaries:
the direct generated API, neutral ABI, shell differential, and queued runtime tests.
These supplementary runs used separate headers from the pinned candidate and stable images.
The shell tests instrumented all five candidate ports, their adapters, and stable generated C.

All 76 migration guard tests, the inventory check, and `git diff --check` passed.
Existing stable extraction and macro-redefinition warnings remain.
Hosted CI was not run during this task.

DR-0035 records ABI version 2 and the explicit aliasing and pending-send restrictions.
No F* implementation, contract, admission, or proof root changed.
The C adapters remain trusted.
M4 and M5 remain open.

## M4 synchronous descriptor integration evidence (2026-10-19)

The pinned candidate image passed `make candidate-check CANDIDATE_LANE=candidate-v2026.09.13-shell-egress`.
The final response gate also passed after the ABI-comment and error-message cleanup.
The new Pulse function proves exact pointer, ID, length, and FIN fields while preserving the owned array.
Its proof client checks arbitrary IDs and FIN codes, empty descriptors, full descriptors, and unrelated resources.
Strict extraction exports the generated function and its neutral ABI wrapper.

The pinned stable image passed `make verify`, `make extract`, both C smoke gates, and all six MsQuic smoke gates.
The stable shell-boundary and response-boundary C hashes remain unchanged.

All five integration lanes and the actual EverParse bridge passed:

```bash
make -o extract pulse-worker-everparse-check pulse-worker-integration-check \
  pulse-integration-check pulse-table-integration-check \
  pulse-response-integration-check pulse-send-integration-check \
  CANDIDATE_LANE=candidate-v2026.09.13-shell-egress
```

This command reused the completed stable extraction.
The final artifact checks accepted all five manifests.
Compiled worker objects import neither legacy shell helper.
The response adapter imports only the three neutral response functions.
Earlier lanes retain their previous helper selection.

The descriptor tests cover 3,840 cases per API across three IDs, five lengths, and all 256 FIN codes.
They also reject malformed bounds, wrapped ranges, output aliases, null storage, and misaligned outputs without writes.
The framing tests retain 240 direct/ABI comparisons.
The shell differential checks 1,440 cases for each of direct and framed preparation.
It checks complete connection and byte preservation, every phase, missing IDs, and full-table rejection through both data entry points.
The handoff observer calls the real Pulse ABI and checks exact metadata and ABI-mismatch rejection.

Native Clang AddressSanitizer and UndefinedBehaviorSanitizer runs passed for four test binaries:

- Direct and neutral response APIs.
- The response adapter handoff.
- The shell response differential.
- The worker queue runtime.

The integration sanitizer builds instrument all five candidate ports and the selected shell adapters.
They use separate headers from the pinned stable and candidate images.
All 79 migration guard tests, the inventory check, and `git diff --check` passed.
The prose linter reported no findings in the new prose.
Existing stable extraction and macro-redefinition warnings remain.
Hosted CI was not run during this task.

DR-0036 records the synchronous scope and trusted C mapping.
No send generation, replay rule, or completion behavior changed.
Generated-type dependencies, remaining M4 ports, and M5 promotion remain open.

## M4 independent shell representation evidence (2026-10-20)

The pinned candidate image passed `make candidate-check CANDIDATE_LANE=candidate-v2026.09.13-neutral-shell`.
This task changes no F* source, contract, or verification root.
The final candidate run includes the corrected callback fixture link inputs.
All five manifests include the independent shell headers, runtime build configuration, dependency guard, and baseline bridge.

The pinned stable image passed `make verify`, `make extract`, both C smoke gates, and all six MsQuic smoke gates.
The stable shell-boundary and response-boundary C hashes remain unchanged.
The actual EverParse bridge and all five integration lanes passed with the same candidate lane.
These integration commands reused the completed stable extraction through `-o extract`.

The worker lane uses phase tags 16 through 21 and a distinct record layout.
The default and earlier four lanes retain their original generated types through aliases.
The test-only baseline bridge maps fields and physical slots without casting connection types.
It invokes the actual default shell and requires valid embedded tables with separate response storage.

The required `pulse-worker-runtime-check` passed:

- Strict C compilation without legacy shell headers or KaRaMeL include paths.
- Dependency and symbol checks without legacy shell, protocol, security, or compatibility objects.
- The actual EverParse wrapper and all five checked candidate archives.
- Shell regressions, send replay and failure cases, and worker queue tests.
- Fake callback tests and the live MsQuic exchange.

The separate mixed worker gate retained these baseline comparisons:

- 1,071 stream state, byte, and FIN comparisons.
- 32,832 table comparisons.
- 1,440 direct and framed response cases per preparation API.
- 198,774 worker comparisons.
- 33,110 comparisons against the actual EverParse bridge in its separate gate.

Native Clang AddressSanitizer and UndefinedBehaviorSanitizer runs passed for seven binaries.
These include three independent runtime binaries and four baseline differential binaries.
The sanitizer builds instrument all five candidate ports and the selected shell code.
The baseline objects use stable headers in separate translation units.
The independent runtime objects use neutral headers and the actual EverParse headers.
They require no legacy F* headers or candidate-generated headers.

All 85 migration guard tests, the inventory check, and `git diff --check` passed.
The prose linter reported no findings in the new prose.
The linter does not establish full ASD-STE100 compliance.
Existing stable extraction and macro-redefinition warnings remain.
Hosted CI was not run during this task.

DR-0037 records the representation change and trusted test bridge.
C-to-Pulse correspondence, validator equivalence, asynchronous ownership, remaining M4 ports, and M5 promotion remain open.

## M4 combined ingress proof evidence (2026-10-21)

The pinned candidate image passed both focused and complete gates:

```bash
make candidate-ingress-verify CANDIDATE_LANE=candidate-v2026.09.13-ingress
make candidate-check CANDIDATE_LANE=candidate-v2026.09.13-ingress
```

The new wrapper proves the combined data-then-FIN contract for arbitrary caller-owned storage that meets its preconditions.
Its tests call the actual wrapper through a checked helper that maps ownership to the fragment record.
Seven positive clients cover these cases:

- Split prefixes and combined final data/FIN.
- Complete data without FIN, followed by empty FIN and repeated FIN.
- Copied nonzero DNS transaction IDs.
- Empty fragments and premature FIN before a complete prefix or body.
- Invalid declared lengths with the existing bounded copy.
- Excess body bytes, closed states, completed states, and invalid progress.
- The maximum 65535-byte message length.

The tests also check unchanged input, untouched message bytes, context identity, and an unrelated caller resource.
Three expected-failure clients reject aliased input/message storage, mismatched stream IDs, and input lengths beyond capacity.
These clients add no production assumption.

The stable image passed `make verify`, `make extract`, `make c-compile-smoke`, and `make c-link-smoke`.
The stable shell-boundary and response-boundary C hashes remain unchanged.
The complete candidate gate retained all existing proof roots and C extraction tests.
Neither new ingress root enters extraction or runtime selection.
This task did not repeat the mixed runtime or live MsQuic gates.
Hosted CI was not run.

All 87 migration guard tests, the inventory check, and `git diff --check` passed.
The inventory reports no direct or transitive legacy dependencies for either new module.
The prose checker flagged the required inventory label `candidate-verify` as word variation.
That machine-readable identifier remains unchanged.
The linter does not establish full ASD-STE100 compliance.
Existing extraction warnings remain.

DR-0038 records the stronger separation requirements and external authentication obligation.
Combined-wrapper extraction, C ABI review, and runtime integration remain the next steps for this wrapper.
Remaining M4 ports and M5 promotion remain open.

## M4 combined ingress C/ABI evidence (2026-10-22)

The pinned candidate image passed these gates:

```bash
make candidate-ingress-c-smoke CANDIDATE_LANE=candidate-v2026.09.13-ingress-abi
make candidate-check CANDIDATE_LANE=candidate-v2026.09.13-ingress-abi
```

Checked extraction selected the combined wrapper without changing its F* source or contract.
The existing seven positive and three expected-failure proof clients remain required and do not enter extraction.
The candidate gate retains all previous proof roots, C ports, and pilots.

Both standalone C binaries passed 6208 cases, plus invalid-descriptor checks.
The direct binary compared the neutral interface with the actual generated wrapper.
The neutral binary compiled without a candidate generated header.
The tests cover these conditions:

- Split prefixes, split bodies, and combined final data/FIN.
- Complete data followed by empty FIN, repeated FIN, and premature FIN.
- Copied zero and nonzero DNS transaction IDs.
- Malformed declared lengths, bounded copies on rejection, and excess input.
- Terminal states, representable invalid phases, and maximum-size messages.
- Full input preservation, full message effects, guards, and context identity.
- Invalid IDs, FIN values, phase representations, capacities, null pointers, address overflow, and overlapping ranges.
- Empty input descriptors and separate adjacent arrays.

The pinned stable image passed these gates:

```bash
make verify
make pulse-ingress-differential-check CANDIDATE_LANE=candidate-v2026.09.13-ingress-abi
make c-compile-smoke c-link-smoke
```

The comparison gate includes `make extract`, stable verification, and EverParse generation.
All 6208 candidate/stable comparisons passed.
The stable test calls the actual private combined wrapper from the generated stable bundle.
It retains the existing compatibility stubs and EverParse error callback for unrelated linked code.
These helpers do not enter the candidate archive.

The first stable comparison failed to link because the test omitted the existing EverParse error callback.
The corrected link recipe passed.
The stable shell-boundary and response-boundary C hashes remain unchanged.
Existing stable extraction and macro-redefinition warnings remain.

All 93 migration guard tests, the inventory check, the workflow YAML parse, and `git diff --check` passed.
The ingress manifest passed with exact archive members, exports, source/product hashes, locked provenance, and the native C target.
The inventory marks the wrapper as extracted and its clients as proof-only.
The wrapper and clients still have no lexical legacy dependencies.

The generated bundle contains local records, native integers, and a bounded copy loop.
Its archive needs no allocator or unresolved Pulse runtime primitive.
These checks supplement the conditional source proof.
They do not prove the adapter correct or establish complete C ownership correspondence.

Address/undefined-behavior sanitizer compilation failed to link because the candidate image lacks `libasan` and `libubsan`.
No sanitizer run passed.
This task did not repeat mixed runtime or live MsQuic gates.
Hosted CI was not run.
CI now requires the standalone stable comparison, without changing the existing runtime lanes.

The prose checker flagged the required inventory identifier `candidate-verify+extract` as word variation.
That machine-readable identifier remains unchanged.
The new ABI document and comments passed the available prose checks.
The linter does not establish full ASD-STE100 compliance.

DR-0039 records the new trusted C adapter and separate-storage domain.
Runtime selection and toolchain pins remain unchanged.
Combined-wrapper runtime integration, remaining M4 ports, and M5 promotion remain open.

## M4 combined ingress runtime evidence (2026-10-23)

DR-0040 adds the sixth opt-in lane without changing the default, five earlier lanes, or toolchain pins.
The new lane selects the combined archive instead of the separate stream archive.
The existing F* source, proof contracts, and proof clients remain unchanged.

The pinned candidate image passed this gate:

```bash
make candidate-check CANDIDATE_LANE=candidate-v2026.09.13-ingress-abi
```

The pinned stable image passed these gates:

```bash
make pulse-ingress-integration-check CANDIDATE_LANE=candidate-v2026.09.13-ingress-abi
make pulse-integration-check pulse-table-integration-check pulse-response-integration-check pulse-send-integration-check pulse-worker-integration-check CANDIDATE_LANE=candidate-v2026.09.13-ingress-abi
make c-compile-smoke c-link-smoke
make -o extract pulse-ingress-differential-check CANDIDATE_LANE=candidate-v2026.09.13-ingress-abi
```

The integration and baseline C gates ran stable verification, extraction, and EverParse generation.
The final standalone comparison reused that extraction and passed all 6208 cases.
The candidate's direct and neutral standalone binaries also passed 6208 cases each.

The new integration lane passed these baseline comparisons:

- Stream state, bytes, and FIN: 1071 comparisons.
- Table state and bytes: 32832 comparisons.
- Response framing: 1440 comparisons.
- Minimal-response worker: 198774 comparisons.

The new lane and all five earlier lanes passed their C and live MsQuic gates.
The new lane also passed the independent runtime gate without legacy generated shell headers, objects, or compatibility stubs.
Compiled-reference checks selected the combined path.
Dependency and symbol checks rejected legacy dependencies and the separate stream implementation.

The dedicated callback test observed the actual combined ABI.
It passed every split position for the query, final-fragment FIN, empty FIN, duplicate FIN, and input-preservation checks.
It also passed protocol rejection, ABI mismatch, queue rejection, pre-copy overlap, pending-send protection, submission failure, and completion replay checks.
The fake MsQuic API and observation wrappers remain test-only.

The first integration run exposed a difference for an inconsistent ReadingMessage state with equal current and expected counts.
The combined empty-data step advanced that state before FIN, while the earlier separate FIN rejected it.
An explicit C compatibility check now retains the earlier rejection.
Both the dedicated regression and unchanged baseline comparisons passed after this correction.
The standalone ABI and shared model retain their original behavior.

All 96 migration guard tests, the inventory check, the workflow YAML parse, and `git diff --check` passed.
The artifact manifests matched the final source and product hashes.
The stable shell-boundary and response-boundary C hashes remain unchanged.
Existing extraction and macro-redefinition warnings remain.

This task did not run sanitizers or hosted CI.
CI now requires all six integration lanes.
The C checks do not prove pointer provenance, callback synchronization, authentication, or complete C-to-Pulse ownership correspondence.
See [the integration review](PULSE_INGRESS_INTEGRATION.md) for caller obligations.

The prose checker flagged the required inventory identifier `candidate-verify+extract` as word variation.
That machine-readable identifier remains unchanged.
The new integration review passed the available prose checks.
The linter does not establish full ASD-STE100 compliance.
Remaining M4 ports and M5 promotion remain open.

## M4 guarded ingress proof evidence (2026-10-25)

The pinned candidate image passed this gate:

```bash
make candidate-check CANDIDATE_LANE=candidate-v2026.09.13-guarded-ingress
```

The sealed implementation and five positive proof clients passed.
The clients cover these cases:

- Split prefixes with combined FIN or later empty FIN.
- Duplicate FIN, exact copied bytes, unchanged input, and unchanged message tails.
- Reserved-ID rejection, including a different context with the same ID.
- Ingress after table compaction and stream allocation.
- Malformed-length rejection with the required bounded copy.
- Stale completion rejection and both matching completion outcomes.
- Preservation of unrelated context updates and the complete pending response after release.

Seven expected-failure clients passed their rejection checks.
They cover direct context access, false reserved-ID success, pending-response writes, wrong context selection, input aliases, and excessive fragment length.
Each client also failed without its annotation in a separate temporary module.
The diagnostics identified the intended ownership, target, bounds, or reserved-ID condition.

The full candidate gate retained all earlier proof roots, C tests, allocation tests, and pilots.
Strict send extraction excluded the new operation and its specification helpers.
The new archive check rejects their exports.
The generated send C source and header differ from the previous versions only in the recorded build-path comment.
This is not a claim of identical object files or reproducible binary builds.

The pinned stable image passed these gates:

```bash
make verify
make extract
make c-compile-smoke c-link-smoke
```

The stable shell-boundary and response-boundary C hashes remain unchanged.
Existing extraction and macro-redefinition warnings remain.
All 98 migration guard tests, the inventory check, and `git diff --check` passed.
The send manifest includes the ingress dependency and new proof clients.

This task did not repeat the mixed runtime or live MsQuic gates.
It did not run sanitizers or hosted CI.
No C ABI, runtime code, toolchain pin, proof assumption, or trusted adapter changed.
The operation requires a proven first active match and separate owned storage.
Missing-stream handling and allocation remain outside the new contract.

The prose checker flagged the required inventory label `candidate-verify+extract` as word variation.
That machine-readable identifier remains unchanged.
The new decision and correspondence prose passed the available checks.
The linter does not establish full ASD-STE100 compliance.

DR-0041 records the proof-only scope.
Extraction and runtime selection of guarded ingress remain separate tasks.

## M4 guarded ingress C boundary evidence (2026-10-26)

DR-0042 adds checked extraction and send ABI version 2.
The candidate lane was `candidate-v2026.09.13-guarded-abi`.
The build used `localhost/verified-dns-server:pulse-candidate` for candidate checks and `localhost/verified-dns-server:latest` for stable and mixed checks.

The following checks passed:

- `make candidate-check CANDIDATE_LANE=candidate-v2026.09.13-guarded-abi`
- `make verify extract c-compile-smoke c-link-smoke`
- `make -o extract pulse-send-integration-check pulse-ingress-integration-check CANDIDATE_LANE=candidate-v2026.09.13-guarded-abi`
- `python3 -m unittest discover -s migration/tests -q` with 99 tests.
- `git diff --check`

The mixed gates reused the completed stable extraction.
They exercised the existing send and combined-ingress paths, including live MsQuic exchange in the combined-ingress runtime.
They did not select the new guarded operation at runtime.

Both guarded ingress test builds passed 1,475 fragment and descriptor checks.
One build compared the neutral adapter with direct generated calls on separate persistent fixtures.
The other build included only neutral headers.
The existing send tests retained 25,920 identity/permutation/byte comparisons, lifecycle checks, and allocation-failure cleanup.
The candidate gate also retained all earlier port, pilot, and proof-client checks.

The stable compiler also built the neutral guarded ingress client against the candidate archive.
That client passed all 1,475 checks.
The final artifact guard and both compiled runtime selection checks passed after the export-guard update.

Generated code compares the reserved ID before calling private combined ingress.
The adapter supplies first-match context membership and separate buffer ownership as C obligations.
The generated connection and explicit message arguments have no executable use in this operation.
The archive contains only the generated send object and neutral adapter object.
The archive exports both guarded entry points and no ingress helper.
The artifact checks cover the changed contract, adapter, tests, and build inputs.

The stable shell boundary and response boundary C hashes remain unchanged.
The stable build retained its existing `KRML_CHECK_SIZE` redefinition warnings.
No sanitizer or hosted CI run forms part of this evidence.
The C adapter, live-shell shadow mapping, authentication, serialization, truthful release, and callback routing remain trusted.
Runtime integration and M5 promotion remain open.

The documentation retains the literal inventory label `candidate-verify+extract`.
The prose linter flags this label as synonym rotation.
This exception preserves the machine-readable inventory value.
Passing the other prose checks does not establish full ASD-STE100 compliance.
Remaining M4 ports and M5 promotion remain open.

## M4 guarded ingress runtime evidence (2026-10-26)

DR-0043 adds the seventh opt-in runtime lane and send ABI version 3.
The candidate build reused the `candidate-v2026.09.13-guarded-abi` lane with current source hashes.
No F* source changed.
The build logs date from 2026-10-26.
The final review of those logs completed on 2026-12-09.

The following checks passed:

- `make candidate-check CANDIDATE_LANE=candidate-v2026.09.13-guarded-abi`
- `make extract c-compile-smoke c-link-smoke`
- `make -o extract pulse-guarded-ingress-integration-check CANDIDATE_LANE=candidate-v2026.09.13-guarded-abi`
- All six earlier integration gates with the same candidate artifacts and completed stable extraction.
- `python3 -m unittest discover -s migration/tests -q` with 102 tests.
- `git diff --check`

The new independent runtime test passed 132 comparisons.
It observed real guarded ABI calls while checking descriptor identity, full pending-response preservation, and input preservation.
Its scenarios cover split requests, deferred response creation, completion/drop, stale notifications, compaction, reopen, and phase mismatches.
It also compared exact phase and message effects with standalone combined ingress.
The inconsistent empty-FIN case checks error code 3 and unchanged phase copies separately.

Receive rejection tests covered opaque session storage, response/send storage, connection storage, nonempty queues, ABI mismatch, and injected input-check failure.
The existing callback fixture also selected guarded ingress for unrelated pending input.
The compiled selection and runtime dependency checks passed.
The runtime used the actual EverParse bridge and passed live MsQuic exchange.

CI now requires all seven integration gates and retains their output directories.
This local run does not establish a hosted CI result.
The candidate gate retained its proof clients and standalone C comparisons.
The stable shell and response boundary C hashes remain unchanged.
Stable builds retained the existing extraction and `KRML_CHECK_SIZE` redefinition warnings.
No sanitizer run forms part of this evidence.

The input check and live/session correspondence remain trusted C.
The pending empty-FIN exception preserves rejection and bytes but does not preserve the earlier Done transition for inconsistent states.
Authentication, exclusive access, truthful capacities, transport release, callback routing, and namespace retirement remain external obligations.
The prose review retained the machine-readable `candidate-verify+extract` label despite the linter's synonym warning.
Remaining M4 ports and M5 promotion remain open.

## M4 parser buffer proof

Both pinned toolchains checked all 284 regressions in `DNS.Protocol.Parser.Tests`.
The candidate also checked the Pulse adapter and its two validator clients.
The stable worker proof checked the exact response packet, including its answer payload.

`make candidate-parser-verify` and `make migration-inventory-check` passed.
The stable image passed `make verify extract c-compile-smoke c-link-smoke`.
KaRaMeL reported garbage-collected list types. The C compiler reported a redefinition of `KRML_CHECK_SIZE`.
DR-0045 adds the validator bridge and C extraction for the parser. The full worker still has [extraction limits](#full-worker-extraction-limits).

## M4 parser comparison through EverParse

The candidate and stable executables run in separate processes.
Both extracted parsers agreed on 79 fixtures.
The tests observed successful calls to all 19 EverParse wrappers used by the parser.
The comparison covers wrapper arguments, validator results, packet fields, and the entire input allocation.
The trusted stable interface reads the wrapper result as a byte. Its boolean helper returns true for a nonzero result.

The test allocator owns all temporary nodes and payload bytes until the comparison ends for that input.
Allocation failure stops the test. The test supplies no production memory limit or stack bound.
See DR-0045.

The separate workspace comparison checks 54 additional cases, including inputs of 65,535 bytes.
The reviewed 2 MiB workspace covers all accepted lengths on x86-64 Linux. Smaller workspaces can still exhaust storage.
See DR-0051 and [the parser resource contract](PULSE_PARSER_RESOURCES.md).

A separate local run compiled both extracted parsers and the EverParse wrappers with Clang 23 and the pinned headers.
AddressSanitizer, LeakSanitizer, and UndefinedBehaviorSanitizer reported no errors on the 79 fixtures and 54 workspace cases.

## M4 Pulse parser in the guarded MsQuic loopback server

The optional `pulse-parser-runtime-check` target passed on x86-64 Linux. The worker test passed 33,110 comparisons.
The live server accepted one 33-byte query and the client received the expected response.
The linked parser bound was 31,160 bytes. The worker ABI version 3 run reported 8,361,776 bytes available after the reserve.
The C adapter releases the packet before the minimal worker builds the response.
Full worker integration and deployment tests remain open. See DR-0052 and [the loopback assessment](PULSE_PARSER_RESOURCES.md#live-msquic-loopback).

## M4 shell ingress results

DR-0053 adds proofs for the shell codes and the empty FIN guard. Both compilers verify all six phases.
The stable direct and scheduled data contracts specify the phase, code, and message bytes.
Pulse requires separate input storage and preserves its contents. A negative proof test rejects a mismatched stream ID.

The stream comparison passed 1,071 cases. The combined ingress comparison passed 6,208 cases.
The guarded runtime passed 133 comparisons, including a simulated version 1 response during a pending send.
C still converts phase records, selects the guard, and controls pending state.
See [the ingress ABI](PULSE_INGRESS_C_ABI.md) and [the guarded runtime review](PULSE_GUARDED_INGRESS_INTEGRATION.md).

## M4 reset and send completion by stream ID

The stable shell and Pulse dispatcher use the same close predicate under their respective ownership requirements.
A match removes exactly the first active slot with that ID. A miss preserves the count and order.
Both outcomes return 1 to the shell. The raw close operation still reports whether it removed a slot.
These statements apply before C updates the flags and resets inactive contexts.

The proof tests reject a later match, ignore a matching ID outside the active prefix, and preserve a separate response byte.
A negative Pulse test requires the compiler to reject dispatch with a pending send.
The C send interface also rejects the new table operation. The original notification still controls completion.

The direct C test passed 19,840 state and byte comparisons.
All six builds with the Pulse table passed 32,832 shell comparisons each.
These builds cover the table, response, send, worker, combined ingress, and guarded ingress paths.
The test records calls to operation 3 and simulates a version 1 table library.
The trusted C adapters still control the mapping between the two heaps.
See DR-0054 and the [table ABI review](PULSE_TABLE_C_ABI.md).

## M4 worker results for ready streams

DR-0055 relates the stable `ProcessingReady` event and six shell wrappers to the worker models.
The event specifies the FORMERR bytes even though it discards the length.
The stable proof clients cover empty tables, short capacity, a completed first match, and a successful 12-byte header.
Both compilers verify rejection without writes. The Pulse client also exercises duplicate IDs on separate contexts.

The worker, combined ingress, and guarded ingress builds each passed 198,816 shell comparisons.
The tests include a short or completed first match followed by a ready stream with the same ID.
After a reset changes the order, the tests compare the selected request, result length, and response bytes at four capacity limits.
The three public C headers stayed identical. The [worker review](PULSE_WORKER_INTEGRATION.md) lists the remaining C obligations.

DR-0056 replaces the proof-only dispatch example with an extracted implementation.
The production worker uses the same lookup proof as the table. The C adapter passes all four slots in a snapshot.
The dispatcher tests the phase and selects the builder. The optional parser reports its decision to Pulse.
The new proof tests cover successful selection of the second slot and rejection of a parser that changes the request.

## Shell events in Pulse

DR-0057 covers the three events from `DNS.ShellScheduler.dispatch_shell_event`.
Run `make candidate-scheduler-verify` to verify the dispatcher and its proof clients.
Run `make candidate-scheduler-c-smoke` to include extraction and the standalone C test.
The aggregate target `candidate-check` includes both steps.

- `AuthenticatedStreamData` preserves the input and specifies the exact copy and phase.
  FIN uses the DNS ID in the message buffer after the copy.
- `ProcessingReady` selects the first matching active stream and requests FORMERR.
  A miss, a different phase, or insufficient capacity leaves the output unchanged.
- `ResponseSendFinished` closes the first matching stream on completion or drop.
  It preserves the descriptor bytes. A missing ID leaves the table unchanged.

The proof clients compose all three events and verify the response flags and slot order.
Pulse must reject an input that aliases the message and a close that uses a reserved connection.
The C test runs 60 sequences across all 15 split positions of a 14-byte frame, two DNS ID cases, and both send outcomes.
It also tests duplicate stream IDs, missing IDs, and short buffers.
The Pulse ready event requires separate storage for the selected message and the response.
The stable contract permits some aliases. The Pulse proof covers only callers that meet its ownership requirements.
The test does not establish queue correctness or notification identity. The runtime retains the existing send path.

## Full worker proofs

DR-0058 covers one call to the sequential worker.
Run `make candidate-full-worker-verify` to verify the Pulse worker with its dependencies.
The aggregate target `candidate-check` includes this proof. The C build still uses the minimal worker.

Both workers use [the shared model](../src/concurrency/DNS.Worker.FullModel.fst).
The parser model uses the supplied request prefix. The zone function builds a response from the parsed packet.
The serializer can fail. On success, the reference parser reads the same response from the output prefix.
The copy preserves bytes outside the selected range.
The descriptor identifies the stream, output buffer, exact length, and FIN flag.

The stable parser contract allows rejection even for supported input.
The Pulse worker uses the decision from the validator callback and requires separate request and response storage.
A missing stream, a first match outside `Processing`, a rejected request, or insufficient capacity leaves the output unchanged.
The default loop discards the descriptor. The Pulse loop with an explicit root returns it.

The proofs cover the following cases.

- A 17-byte query for the root produces a 17-byte response when the validator accepts it.
  Capacity 16 leaves the output unchanged.
- The second active slot holds a 33-byte A query for `www.example.com` with a zero DNS ID.
  The test zone produces a 64-byte answer with address `127.0.0.1` and TTL 60.
- A completed first match blocks a later duplicate. A missing ID preserves the output.
- Pulse rejects a call that uses the request as the response buffer.

These proofs do not establish validator equivalence, complete zone semantics, or a stack bound for the full worker.
The worker prepares DNS message bytes. Framing, transport submission, and send reservations remain separate operations.

## Sequential cache proofs

Run `make candidate-cache-verify` to verify the Pulse cache and its proof clients.
The aggregate target `candidate-check` includes these proofs.
The stable target `make verify` covers the Low* cache, the shard wrappers, and their proof clients.
Both builds use [the shared model](../src/logic/DNS.Recursive.CacheModel.fst). Neither build extracts the cache.

The stable functions `concurrent_get` and `concurrent_add` require serialized calls despite their names.
They retain the original table and entry bounds. Their contracts now specify the results and memory effects.
The [Pulse functions](../migration/DNS.Migration.PulseCache.fst) require exclusive ownership of the table and the first active shard's entry array.
The caller retains ownership of separate storage for other shards.
An empty table requires no entry array. A zero capacity or an empty table causes a miss and prevents insertion.

Insertion requires a matching authority suffix and a record that satisfies `well_formed_record`.
The suffix rule uses the owner name and ignores the query argument.
Insertion replaces slot zero and caps expiry at the largest unsigned 64-bit time.
Rejection preserves the previous contents. Lookup compares owner names after ASCII case folding and requires a time strictly before expiry.
The returned TTL is the smaller of the original TTL and the remaining lifetime.

The proofs cover these cases.

- A record with TTL 60 enters the cache at time 10. A lookup at time 20 returns TTL 50.
  The same lookup at time 70 misses. A zero TTL expires immediately.
- A clock reading before insertion cannot increase the TTL above 60. The caller must still supply monotonic time.
- Near the time limit, expiry saturates. One tick before expiry, the result has TTL 1.
- An empty first slot prevents a hit in the second slot or shard.
  A malformed A record and an answer outside the authority zone leave the previous entry intact.
- Pulse rejects an insertion when the caller owns only the table of a nonempty cache.

DR-0059 covers sequential operations only. The proof excludes eviction, negative caching, concurrency, and complete recursive answer validation.

## M4 inventory review

DR-0060 covers the December 2026 review. After DR-0063 the inventory includes 85 files.
Run `make migration-inventory-check` to regenerate the caller and dependency report.
The table counts source files and interfaces separately. A build can verify a file without emitting C.

| Build coverage | Files | Extraction inputs |
| --- | ---: | --- |
| Both compilers | 32 | 14 stable, 11 candidate |
| Stable only | 19 | 12 stable |
| Candidate only | 33 | 13 candidate |
| Separate EverParse build | 1 | The generator supplies the validator C files. |

The scanner found no LowStar, HyperStack, or Steel imports among the 65 candidate files.
It counts 19 files with direct or transitive legacy imports in the stable build.
Both compilers verify the pure security context. Only the stable build extracts it.
The pinned EverParse compiler verifies the separate adapter.
The inventory compares both sets of roots and follows local dependencies through interfaces and implementations.
The compiler and linker still determine which code runs.

### Isolated candidate and runtime

DR-0063 selects guarded ingress with the minimal question and FORMERR worker for M4.
The M4 review used the Low* compiler by default. [M5](#m5-promotion) promotes Pulse.

1. Run `make candidate-isolated-check` in the candidate image.
2. In the same checkout, run `make FSTAR_HOME=/missing KRML_HOME=/missing pulse-guarded-ingress-runtime-check` in the stable image.

The first command checks the inventory against the full checkout.
It copies only the current candidate F* inputs, build files, and C sources into a temporary directory.
The directory starts without checked modules, extraction products, or stable-only F* sources.
The build uses the pinned candidate compiler and its bundled KaRaMeL.
It runs the same proof, extraction, and standalone C targets as `candidate-check`.
The gate requires a nonempty checked file for each input, including both files for the sealed send module.
It rejects unexpected checked files in the proof directory.
The manifest tools still hash the original comparison sources. These hashes detect changes to the comparison baseline.
F* compiles only the candidate inputs. The temporary directory separates build inputs but provides no security sandbox.

The second command checks the archives and builds the runtime without the stable F* and KaRaMeL installations.
EverParse still uses its own pinned tools. Its separate adapter has a dedicated `everparse-verify` target.
The runtime links the combined ingress, table, response, send, and worker archives.
The dependency and symbol tests cover seven binaries, including the MsQuic connection and stream tests.
Those two binaries also exclude the `link_*` test objects. The link test still exercises the shell and callback tests.

| Target or contract | M4 disposition |
| --- | --- |
| `verify`, `extract`, C and MsQuic smoke tests | Keep the stable default for comparison and rollback. Use the same tests in the mixed builds. |
| `pulse-ingress-differential-check` and `pulse-worker-everparse-check` | Compare the combined ingress and minimal worker with the stable implementations. Keep the validator bridge and error callback. |
| `pulse-integration-check` and six other integration targets | Keep each selection test and the stable comparison code. The last three variants also run independent worker, ingress, and guarded ingress tests. |
| `pulse-parser-everparse-check` | Compare both parser implementations and validator calls. Keep the stable parser and arithmetic helpers for this test. |
| Optional `pulse-parser-runtime-check` | Keep the separate resource tests. Measure the stack again for each deployment target. |
| Scheduler, full worker, and sequential cache | Both proof builds cover all three. Test the extracted dispatcher separately. The live runtime uses separate shell helpers and excludes the full worker and cache. |

The tests use the [guarded ingress contract](PULSE_GUARDED_INGRESS_INTEGRATION.md), including its pending-send exception.
The existing caller obligations for authentication, storage, serialization, and notification handling still apply.
Neither archive hashes nor loopback tests establish equivalence between EverParse and the pure parser.

**Evidence from the December 2026 review**

The stable and standard candidate builds passed. The stable build reused checked files.
F* detected stale entries and repeated the affected verification.
The isolated build started with an empty proof directory and verified all 65 candidate inputs.
The independent guarded runtime passed with the isolated archives and both stable compiler paths set to `/missing`.
The mixed tests and optional parser used the standard candidate build.

The six archives exposed the same symbols in both builds.
The eight generated C files and their headers matched after normalization of the build paths.
The archives contained different timestamps. The send object also contained a different source path for an error message.
The disassembly and relocations for that object matched.

All 134 migration tests, both stable C tests, the six MsQuic tests, and all seven mixed builds passed.
The comparison programs passed 6,208 ingress cases and 33,110 worker comparisons.
Both parser implementations agreed on 79 fixtures and all 19 validator calls.
The optional parser server passed the live test with the same 31,160-byte bound on x86-64 Linux.

The symbol review covered 75 mixed binaries, 18 independent binaries, six stable binaries, and two comparison programs.
None contained the parser arithmetic helpers.
Stable F* still reported warning 250 for `mgcmalloc_of_list_partial`, `filter_map`, and `index`.
The stable C compiler still reported the `KRML_CHECK_SIZE` redefinition.
The candidate parser still had nine recursion warnings, 175 warnings about types and operations outside Low*, and three Boolean rewrites.
These counts match the previous candidate build. The [M5 review](#m5-promotion) covers warnings and resource limits.

### Shell and parser buffers

The following groups account for the 12 stable extraction inputs outside candidate verification.

| Stable inputs | Count | Disposition |
| --- | ---: | --- |
| Stream mapping, multiplexer, MsQuic ingress, egress, and completion | 5 | Retain the comparison implementations. Pulse has stream, table, ingress, response, and send contracts. |
| Minimal worker, scheduler, and both shell boundaries | 4 | Retain the stable ABI. The independent worker uses Pulse through C adapters. The event dispatcher has a standalone C test. |
| Buffer parser and EverParse runtime interface | 2 | Retain the stable parser for comparisons. The optional parser server uses the Pulse callback. |
| Steel interface | 1 | Preserve the generated permission type. Only the stable cache needs the F* interface. |

Seven stable files cover the full worker and its tests, the sequential cache and its tests, scheduler tests, and adapter audit cases.
The candidate verifies their shared models, Pulse operations, and proof clients.
The original reference and value pilots remain experiments. Neither supplies a runtime operation.

**Receive and reuse.** The [shell](../shell/ism_shell.c) initializes four slots with separate 65,535-byte arrays.
The [table adapter](../shell/pulse_table_adapter.c) verifies the slot permutation, active flags, and message pointers.
The [neutral records](../shell/ism_shell_neutral.h) use 64-bit stream IDs, 32-bit counts and lengths, and byte tags.
The shell maps both length states to 0, body to 1, processing to 2, done to 3, and awaiting FIN to 4.
These codes differ from the internal tags. Reset restores the slot metadata without erasing the message array.

The [receive callback](../shell/msquic_runtime.c) copies into separate storage before synchronous [queue dispatch](../shell/ism_event_queue.c).
Combined ingress attaches FIN to the last nonempty buffer. An empty FIN uses the same dispatcher with a zero length.
The guarded path protects the entire pending send allocation.
The [connection runtime](../shell/msquic_connection_runtime.c) defers slot release while a send remains in flight.
Callers must supply aligned, live, disjoint storage and serialize access across callbacks.

**Response and completion.** [The adapter](../shell/msquic_adapter.c) requests a minimal response and a separate send buffer.
A payload of length `n` needs `n + 2` bytes for DoQ framing. The maximum payload needs 65,537 bytes.
The descriptor carries the stream ID, pointer, length, and FIN. Preparing it does not reserve a send.
The send path reserves the buffer before submission. A failed submission follows the drop path.
The runtime compares the completion cookie and retains a pending reset until release.
The caller must preserve the allocation until the matching release and drain callbacks before reuse.
See [send ownership](PULSE_SEND_INTEGRATION.md) and [worker selection](PULSE_WORKER_INTEGRATION.md).

**Parser.** The stable interface declares 23 byte results with a buffer and a 32-bit length.
The [comparison test](../migration/parser_smoke.py) compares aliases, parameter order, widths, and result types with the generated header.
The [Pulse bridge](../migration/c/parser_everparse.c) calls 19 wrappers.
It skips the header, root question, single-label question, and two-label question wrappers.
The uncompressed question call skips the 12-byte header. The other 18 calls use the packet base.
A nonzero byte means acceptance. The C functions must preserve the input.
The Pulse proof relates the result to the supplied decision on the exact prefix.
It cannot establish that the generated validator and reference parser agree.

The [optional server](../migration/c/parser_worker.c) releases its parser workspace before the minimal worker builds the response.
Resource failure returns an unavailable result. The caller can retry the ready stream without starting a send.
The [parser bounds](PULSE_PARSER_RESOURCES.md#live-msquic-loopback) apply to the measured x86-64 Linux binary.
They exclude zone lookup and response serialization.

### Compatibility and security callers

The stable shell uses `DnsprotocolCheckDnsUncompressedQuestion`.
The stable protocol and two shell objects have no undefined references to the arithmetic compatibility functions.
The optional parser server links [the compatibility file](../shell/link_krml_compat_stubs.c) through `PARSER_SUPPORT`.
The release parser object references ten of the eleven functions. The stable parser also calls `FStar_UInt32_v`.
DR-0063 removes `Prims_op_Multiply`. Neither parser calls it.
Only the parser targets link these functions. The stable shell, mixed tests, and minimal Pulse runtime exclude the compatibility file.
The optional parser still uses the payload and integer adapters in `migration/c/parser_support.c`.
The release object references `DNS_Protocol_Payload_bytes_of_prefix`, `FStar_Bytes_empty_bytes`, `FStar_Int_mul`, `Prims_op_Division`, `Prims_op_Modulus`, and `FStar_Int_Cast_uint8_to_uint32`.
The generated header also declares `DNS_Protocol_Payload_bytes_of_payload`. The server symbol test requires that adapter.
The release object has no reference to `FStar_UInt8_uint_to_t`. The name model still uses that conversion for ASCII case changes.
These C functions have no F* implementation proof.
Keep the parser helpers outside the minimal worker.

No local F* caller uses the security context. The independent runtime excludes the security and Steel symbols.
MsQuic supplies TLS in the live test. The [retirement record](#retired-security-models) describes the removed contracts.
Only the cache shard permission uses `vprop`. Its unit value gives no concurrency guarantee.

### Empty interfaces and rollback

At `068aab6`, the four modules below imported both `Steel.Memory` and `Steel.ST.Util` without using their definitions.

- `DNS.Worker`
- `DNS.Worker.Minimal`
- `DNS.QUIC.Multiplexer`
- `DNS.QUIC.StreamMapping`

DR-0061 removes those imports and the two imports in `DNS.Security.Context`.
The stable build drops three empty interfaces from verification and extraction.

| Retired interface | Previous callers | Contract effect |
| --- | --- | --- |
| `Steel.ST.Util` | Both workers, the multiplexer, and stream mapping | The interface imported `Steel.Memory` and declared no operations. |
| `EverCrypt.Helpers` | The context | The interface imported `FStar.Bytes`. The context already names `FStar.Bytes.bytes` directly. |
| `Spec.Agile.Cipher` | The context | The interface declared no algorithm or contract. The context defines both algorithm choices. |

The three interfaces supplied no proof, assumption, or executable function.
The stable build still verifies the cache and passes `Steel.Memory` to KaRaMeL for header compatibility.
At this step the gateway and handshake still depended on their abstract interfaces.
DR-0061 preserved the candidate build and runtime selection.

The stable build used fresh directories for proofs, extraction, and EverParse.
All 11 generated KaRaMeL C files and headers matched the previous build except for the invocation comments.
The six stable smoke binaries retained the same global symbol names and types according to `nm -g`.
These comparisons cover the repository builds. External F* clients that import a retired module must remove the import or use the earlier revision.

The candidate build passed with its existing proof cache. All 126 migration tests passed.
Both parsers agreed on 79 fixtures and all 19 validator calls.
Both C tests, all six stable MsQuic tests, and all seven integration paths passed.
The stable build still reports warning 250 for `mgcmalloc_of_list_partial`, `filter_map`, and `index`.
The compiler also reports the existing `KRML_CHECK_SIZE` redefinition.

To reproduce the earlier build, use a separate worktree.

1. Run `git worktree add --detach ../ism-before-import-removal 068aab6` from the repository root.
2. Enter that worktree.
3. Run `make migration-inventory-check`.
4. Run `make verify extract c-compile-smoke c-link-smoke` in the [stable container](../README.md).
5. Compare the inventory and the generated C files with the current build.

Keep the earlier worktree separate from the current proof cache and generated files.

### Retired security models

DR-0062 removes two stable modules and their abstract interfaces. The previous build used `3e6b5f3`.
Neither module had an F* caller. Each interface had exactly one caller.
The stable build retains `DNS.Security.Context` and the separate `DNS.Recursive.Security` model.

| Retired module | Abstract call | Proof obligations that left the stable build |
| --- | --- | --- |
| `DNS.Security.Gateway` | `EverCrypt.AEAD.decrypt_authenticated` | Given live buffers and sufficient space, `decrypt` preserved output liveness and the length bound. |
| `DNS.Security.Handshake` | `EverCrypt.Cipher.validate_client_hello` | Given a live input and a valid length, `verify_client_hello` and `process_crypto_frame` established `modifies_none`. |

For nonempty input, `decrypt_and_validate` allocated a buffer and copied the bounded ciphertext range.
F* verified the call preconditions for the copy, the abstract operation, and the parser on the success branch.
The function had postcondition `True`. The abstract result established no relationship between the output bytes and authenticated plaintext.
The handshake model could enter `Connected` on a single Boolean result. Its contract specified no TLS state transition or identity policy.

The stable build drops from 55 to 51 verification inputs and from 30 to 26 extraction inputs.
At DR-0062 the candidate retained all 64 verification inputs and 24 extraction inputs. DR-0063 adds the security context to verification. EverParse verifies its adapter separately.
The shell continues to rely on MsQuic and its TLS provider for authentication.
The unit values at the stable ingress boundary provide no authentication evidence.

**C and linkage.** The previous KaRaMeL output included two headers that declared external functions.

| Removed header | Removed declaration |
| --- | --- |
| `EverCrypt_AEAD.h` | `EverCrypt_AEAD_decrypt_authenticated` |
| `EverCrypt_Cipher.h` | `EverCrypt_Cipher_validate_client_hello` |

Neither model emitted a C function in the earlier build.
All three C files and the six remaining headers matched byte for byte after excluding the KaRaMeL invocation comments.
The six stable smoke binaries retained identical symbol names and types under `nm -a`.
The comparison ignores addresses. It says nothing about external clients or the behavior of shared libraries.

The [build test](../migration/check_retired_security.py) scans the C files and headers in KaRaMeL's `Makefile.include`.
Extraction removes the two obsolete headers first to prevent stale copies in incremental builds.
The link, connection, and stream tests inspect the binary symbols before execution in both stable and mixed builds.
The independent Pulse runtime retains its separate dependency tests.

**Build results.** The stable build used fresh output directories. The candidate reused its proof cache.
Both builds, all 129 migration tests, both stable C tests, all six stable MsQuic tests, and all seven integration paths passed.
The 42 mixed smoke binaries also retained the same symbol names and types.
Both parsers agreed on 79 fixtures and 19 validator calls.
The stable build still reports warning 250 for `mgcmalloc_of_list_partial`, `filter_map`, and `index`.
The compiler still reports the `KRML_CHECK_SIZE` redefinition.
The incremental build also passed and removed both obsolete headers from `dist/`.

**Rollback.** External F* imports of the retired modules and C includes of the removed headers require changes.
To reproduce the earlier interfaces, use the following procedure.

1. Run `git worktree add --detach ../ism-before-security-retirement 3e6b5f3` from the repository root.
2. Enter that worktree.
3. Run `make migration-inventory-check`.
4. Run `make verify extract c-compile-smoke c-link-smoke` in the [Low* image](../README.md#low-rollback-and-mixed-comparisons).
5. Compare `dist/Makefile.include` and the output of `nm -a dist/c-link-smoke` between builds.

Keep each build's headers, proof cache, generated C files, and binaries together.

### Full worker extraction limits

The following experiments used the candidate compiler and temporary output directories.
The input set combined `PARSER_MODEL_MODULES`, `CANDIDATE_WORKER_MODULES`, the response and parser modules, the zone tree, the serializer, and the full worker.
F* treated warning 250 as an error. KaRaMeL used the parser flags and one worker bundle.
The experiments kept the repository sources and the normal extraction lists unchanged.

| Input | Result |
| --- | --- |
| Complete Pulse worker | F* emitted `out.krml`. KaRaMeL reported 12 zone initializers and stopped at warning 9. A library caller would need `krmlinit_globals()`. |
| Temporary copy without the default `worker_loop` | The explicit root removed the test zone. The wildcard label still required global initialization. |
| Same copy with `inline_for_extraction` on `wildcard_label` | KaRaMeL emitted C. The C compiler rejected the list field `hd` because `DNS_Zone_RadixTree_tree_node` was incomplete. |

KaRaMeL also reported recursion in the serializer and zone filter, list allocation, and mathematical integer operations.
The next extraction experiment needs an explicit root and a C representation for recursive children.
It also needs a storage lifetime for zone and response data, an allocation failure policy, and a stack bound.
Keep the full worker and sequential cache outside runtime selection.
Full worker deployment extends the current minimal responder and remains separate from preserving its existing contract.

## M5 promotion

On 2026-12-28, DR-0064 selected Pulse for the sequential minimal runtime on x86-64 Linux.
The [build instructions](../README.md#build-and-test) specify the images, tool versions, and commands.
The release image takes the compiler bundle from `Containerfile.candidate` and only EverParse and MsQuic from `Containerfile.lowstar`.
It compares the toolchain lock, compiler and solver identities, the EverParse compiler revisions, and the three MsQuic header digests.
The Low* recipe checks the EverParse archive, MsQuic source revision, and headers.
The build trusts the local input images and system packages.

### Contract and integration evidence

The clean Pulse build passed `make check`. Its 65 proof outputs matched the inventory, including the sealed send interface.
The isolated build verified the same 65 inputs without the Low* sources.
The Low* build passed the same public targets with its 51 inputs.
The [M4 table](#m4-inventory-review) accounts for all 85 inputs across both compilers and the separate EverParse adapter.
Pulse extraction covers 24 inputs. Low* extraction covers 26.
The generated C files and headers for all six Pulse archives matched between the clean and isolated builds after output path normalization.
The six sets of exported symbols also matched.

The release tests check both the standalone stream archive and the combined ingress archive.
The minimal runtime links combined ingress, table, response, send, and worker archives.
The stream implementation for separate data and FIN calls stays outside the linked runtime.
The build checks input and product hashes before it compiles the shell.
Object checks cover the selected adapters. Dependency and symbol checks cover the seven runtime test binaries before execution.
The isolated archives also passed the guarded runtime tests with both Low* tool paths set to `/missing`.

All 139 migration tests, the seven mixed comparisons, and the six MsQuic tests passed.
The comparison programs passed 6,208 ingress cases and 33,110 worker comparisons.
Both parsers agreed on 79 fixtures and all 19 validator calls.
The live test exchanged a query and response over loopback with test credentials.
The optional parser server also passed on the [reviewed library build](PULSE_PARSER_RESOURCES.md#library-calls-and-assumptions).
The new Low* image used glibc `2.43-10.fc44`. The optional stack evidence applies only to the reviewed build.

The [guarded ingress exception](PULSE_GUARDED_INGRESS_INTEGRATION.md#compatibility-and-failure) still applies to an inconsistent body count and empty FIN.
Both paths reject that input. During a pending send the guard preserves the phase. The idle path stores Done.
Pulse requires separate owned arrays and exclusive calls.
The C adapters must preserve the mapping of live and reserved contexts, storage, and notification identities.
The transport must report release accurately and drain old callbacks before reuse.
See the [trusted boundary](THREAT_MODEL.md) for authentication and lifetime obligations.
Neither the comparison tests nor the proofs establish external validator equivalence, concurrent safety, or full DNS semantics.

### Warnings and resource use

The clean Pulse run reported F* warning 331 for an ignored name in `DNS.QUIC.StreamModel`.
The runtime archives treat F* extraction warning 250 and KaRaMeL warnings 2, 4, and 15 as errors.
The separate parser still reported nine recursion warnings, 175 warnings about types and operations outside Low*, and three Boolean rewrites.
The minimal runtime excludes the full parser and its arithmetic helpers.
The Low* baseline still reported three extraction warnings for `mgcmalloc_of_list_partial`, `filter_map`, and `index`.
It also reported nine KaRaMeL warnings about list types and the C macro redefinition for `KRML_CHECK_SIZE`.
Two Low* verification conditions succeeded after query splitting in the serializer and parser tests.

Run `make -f migration/measure.mk measure-runtime` in each runtime image to repeat the [local measurements](../migration/c/measure_runtime.c).
Both builds use GCC 16.2.1 at `-O2`. The package revisions and glibc versions differ.
The table gives sizes in bytes and median process CPU times from nine samples of one million operations each.

| Measurement | Low* | Pulse |
| --- | ---: | ---: |
| Shell connection with four stream buffers | 262,320 | 262,408 |
| Queue event | 32 | 72 |
| MsQuic stream slot | 128 | 168 |
| MsQuic connection runtime record | 48 | 48 |
| Header, separate FIN, and reset | 47.9 ns | 321.6 ns |
| Question, response after validation, and reset | 63.9 ns | 293.2 ns |

The header case uses a 14-byte frame. The question case uses a 35-byte frame and a 128-byte response buffer.
Pulse handles the question and FIN in one call. Low* uses separate calls.
Both tests reuse one connection with one active stream at a time.
The tests exclude network I/O, TLS, send submission, completion, and contention.
Pulse used about 4.6 times the CPU time for the question case on this host.
The result includes the C adapters. It does not isolate a compiler cost or predict server throughput.
The [CPU profile](#runtime-cpu-profile) separates phase encoding, other table operations, and range checks.

The Pulse send session and its control record require two allocations of 376 and 64 bytes on this build, excluding allocator overhead.
The send tests exercise allocation failure, teardown, and replay.
GNU `size` reported 148,390 bytes across text, data, and BSS for the Pulse stream test and 187,760 bytes for Low*.
Those binaries use different compiler flags and tests. Neither size bounds heap or stack use.

### Runtime CPU profile

At commit `498321c`, the phase encoder accounted for about 26% of header samples and 29% of question samples.
Range checks inside the [table decoder](../migration/c/pulse_table_decode.h) accounted for about 7% in each case.
These figures describe the Pulse workloads above. They do not measure how much time an optimization would save.

| CPU samples from five runs | Header | Question |
| --- | ---: | ---: |
| Phase encoding for snapshots and ingress | 12,850 (25.87%) | 13,628 (29.28%) |
| Rest of the table snapshot | 5,878 (11.84%) | 5,820 (12.50%) |
| Table decoding outside the range helpers | 3,258 (6.56%) | 3,297 (7.08%) |
| Range helpers in the table decoder | 3,390 (6.83%) | 3,184 (6.84%) |
| Range helpers outside the table decoder | 180 (0.36%) | 550 (1.18%) |
| Other code in the executable | 24,103 (48.53%) | 20,057 (43.09%) |
| Outside the executable | 7 (0.01%) | 6 (0.01%) |
| Total | 49,666 | 46,542 |

Each request takes three [snapshots](../shell/pulse_table_adapter.c).
The shell takes the first snapshot when it opens the stream and the last when it closes the stream.
The middle snapshot supports the separate FIN in the header case or the response in the question case.
Each snapshot encodes all four slots, including unused slots. That gives 12 phase conversions per request before we count the calls from ingress.
The initial lookup misses, so allocation requires another decode of the first snapshot.
Each of the four decodes checks the table against four buffers and checks all six buffer pairs for overlap.
The tests keep the input and ownership checks. Neither workload has a pending send. The separate send tests cover replay.

The [profiler](../migration/profile_runtime.py) counts each user CPU sample once.
It uses GNU `addr2line` to identify inlined calls to the [range helpers](../migration/c/pulse_response_ranges.h) and their [ingress equivalents](../migration/c/ism_pulse_ingress.c).
Those counts exclude separate capacity and alignment checks.
The host did not permit call stack capture. The phase row combines all calls to `ism_pulse_phase_to_wire`.
Compiler optimizations and the delay between an event and its sample limit the accuracy of source locations.

#### Repeat the profile

Use commit `498321c` for the original profile. Build the guarded runtime with debug information in a separate directory.
GCC 16.2.1 compiled the test at `-O2`. The host used an Intel Core Ultra 7 155H.

```sh
podman run --rm --userns=keep-id -v "$(pwd):/workspace:z" \
  localhost/verified-dns-server:latest make -j3 -f migration/measure.mk \
  BUILD_LANE=m5-confirm CC="cc -g" check measure-runtime
```

Use a Linux host with Python 3, GNU `nm`, GNU `addr2line`, and permission to sample `cpu-clock:u` with `perf`.
The profiler requires a fixed-address, little-endian 64-bit ELF executable.
Run this command five times on the host.

```sh
python3 migration/profile_runtime.py dist/m5-confirm/measure-runtime
```

Each run samples `header` and `question` separately at a requested frequency of 3,997 Hz.
The JSON output includes the binary digest, sample counts, percentages, and median CPU time per operation.
Check that the digests match. For each workload, add the counts across runs before you calculate the percentages.

### Inline phase encoding

The [shell encoder](../shell/pulse_stream_adapter.h) now uses C11 inline semantics.
GCC removed the encoder call from the snapshot loop and the pending send guard.
The [stream adapter](../shell/pulse_stream_adapter.c) still supplies one external definition.
The snapshot function grew from 568 to 665 bytes. Each request still encodes all 12 slot phases across three snapshots.

The [snapshot test](../migration/c/pulse_send_runtime_smoke.c) checks eight cases in each of the four physical slots.
It compares the snapshot and the external encoder with fixed field values for all six tags, an unknown tag, and an excessive length.
The decoder rejects both invalid cases even in inactive slots.
The stream and table manifests now cover the shared header and the C file that supplies the external definition.
The change leaves ownership, input, and replay checks intact. The C conversions remain outside the proofs.

| Median per request | Header at `498321c` | Header with inline encoder | Question at `498321c` | Question with inline encoder |
| --- | ---: | ---: | ---: | ---: |
| Process CPU time | 651.85 ns | 488.30 ns | 578.80 ns | 485.85 ns |
| User CPU cycles | 1,122.8 | 870.0 | 1,042.3 | 823.4 |
| User instructions | 3,717 | 3,476 | 4,084 | 3,843 |

The inline build used 22.5% fewer median CPU cycles for headers and 21.0% fewer for questions.
Both workloads used fewer cycles in every pair. Each request saved about 241 instructions.

We used logical CPU 2 of the same Intel Core Ultra 7 155H for both builds.
The table gives medians across six pairs of runs per metric.
For each workload, each program reports nine CPU times for one million requests each. We used the median from each run.
The inline build used less CPU time in five header pairs and all six question pairs.
In the first pair, the inline build took 0.4% longer for headers. CPU frequency varied during the measurements.
Compare the two builds within this experiment. The earlier M5 times came from a separate run.
The cases exclude pending sends and network I/O. They cannot predict server throughput.

To repeat the comparison, use the [profile build command](#repeat-the-profile) at `498321c`.
Repeat the command in the same workspace with the inline encoder and `BUILD_LANE=phase-inline`.
Wait for the builds to finish. Run six pairs. Reverse the order of the two builds after each pair.

```sh
taskset -c 2 dist/m5-confirm/measure-runtime
taskset -c 2 dist/phase-inline/measure-runtime
```

For the hardware counters, run each workload separately in another six pairs.
Use `question` in place of `header` for the second workload.
Divide each count by nine million. These counts include process startup and output.
The event names depend on the host.

```sh
taskset -c 2 perf stat -e cpu_core/cycles/u,cpu_core/instructions/u -- dist/m5-confirm/measure-runtime header
taskset -c 2 perf stat -e cpu_core/cycles/u,cpu_core/instructions/u -- dist/phase-inline/measure-runtime header
```

### Rollback

Build [Containerfile.lowstar](../Containerfile.lowstar) and run `make check` in that image on the same checkout.
The image sets `ISM_BACKEND=lowstar` and uses F* `v2026.03.24` with KaRaMeL `11bb8e1ac2f720fb7144b9b768c7251526caa149`.
The original output paths remain available. Use a fresh checkout for a clean rollback test.
Keep all translation units on the same shell layout. Do not mix proof caches or generated headers across compilers.
Revision `564a067` contains the complete build configuration before promotion.

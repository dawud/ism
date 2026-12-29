# Pulse parser resource contract

The standalone C entry point implements workspace allocation and packet release for the Pulse DNS parser.
DR-0046 defines the production limits. The standalone parser fits the native stack limit under the reviewed build conditions.
The workspace covers accepted inputs through 65,535 bytes. See [workspace coverage](#workspace-coverage-on-x86-64-linux) and DR-0051.

## Limits for one parse

| Resource | Ceiling | What counts |
| --- | ---: | --- |
| DNS input | 65,535 bytes | The message body, excluding the two-byte stream length prefix |
| Parser workspace | 2,097,152 bytes (2 MiB) | All temporary storage and packet storage outside the native stack, including metadata and alignment padding |
| Native stack | 65,536 bytes (64 KiB) | Maximum simultaneous stack use from parser entry through its deepest callee, including validators and error hooks |

The input limit matches `ISM_SHELL_STREAM_BUFFER_SIZE` in [the shell limits](../shell/ism_shell_limits.h).
The caller owns the input buffer separately.
The workspace ceiling leaves 1 MiB beyond the current maximum input snapshot on x86-64.
The stack ceiling is a design limit for the entire call.
The caller must provide this much available stack in addition to its own frames and the platform reserve.

## Ownership and failure

1. The caller supplies live input storage, its actual capacity, and an exclusive workspace aligned for `max_align_t`.
2. The adapter checks the length against the capacity and the input limit before reading any bytes.
3. The input, workspace, and output descriptor must occupy separate storage. The parser and validators preserve the entire input.
4. The parser uses only its workspace for dynamic storage. This includes list nodes, decoded names, payload copies, and explicit traversal frames.
5. The allocator checks each size and alignment adjustment against the remaining capacity before advancing its cursor.
6. On success, the caller borrows one read-only packet. Every nonempty name, record list, and payload belongs to that workspace.
7. The caller releases the packet before it reuses the workspace. The parser retains no input pointer after return.
8. If a started parse fails, the adapter publishes no packet and restores its workspace for reuse.

The ABI must distinguish invalid arguments, ordinary parser rejection, and resource exhaustion.
The adapter rejects invalid arguments before changing caller storage.

The caller can supply a smaller workspace. Reaching either its capacity or the design ceiling returns resource exhaustion.
An exhausted pool also returns resource exhaustion. The shell must not translate that result into a malformed DNS message.
A valid call must return normally on allocation failure, without a fallback allocator or a partial packet.
Returning a null node to generated list code does not establish this property.

A runtime must bound the total number of reserved workspaces before it admits calls.
For a pool of `N` full workspaces, the arena budget is `N × 2 MiB`.
Count idle reservations and outstanding packet borrows against the same pool.
Overlapping calls require independent workspaces. The four stream slots per connection do not bound process-wide usage.

## Standalone workspace API

Initialize one `ism_parser_workspace` descriptor with the storage address and capacity. Set its other fields to zero.
Use live, aligned storage suitable for generated C objects, such as a block from `malloc`.
Keep the descriptor and storage under exclusive ownership. A copied descriptor cannot track a live borrow.
Pass the actual input capacity and the message length to `ism_parser_parse`. [C interface](../migration/c/parser_workspace.h)

On success, `packet` points into the workspace and `used` includes the packet root and alignment padding.
Treat the entire packet graph as read-only. Call `ism_parser_release` before another parse with that descriptor.
Release clears the borrow and resets the cursor. The caller retains the storage.
Ordinary rejection and exhaustion leave an empty descriptor. Invalid arguments preserve its previous state.

The generated allocation hook has no context argument. A thread-local pointer selects the active synchronous call.
The adapter restores the previous pointer on every return path. On exhaustion, `longjmp` returns directly to that call.
All allocations since entry belong to the workspace. The generated code never receives a null node on exhaustion.
This recovery assumes that no intervening function acquires a resource that needs separate cleanup.
The validator and error hook must return synchronously and preserve caller storage. [Adapter](../migration/c/parser_workspace.c)

On x86-64, the single-answer test needs 2,920 bytes, including the packet root.
The test exercised every smaller capacity, then reused the storage with exactly 2,920 bytes.
A second packet remained readable after release and reuse of the first workspace.
The test also checked exhaustion during the input copy at the maximum legal message length.
The stable comparison uses the same 79 fixtures and 19 validator calls with the workspace adapter.

## Workspace coverage on x86-64 Linux

The full 2 MiB workspace covers **every accepted packet through 65,535 bytes** under the reviewed extraction and allocation rules.
Here, acceptance means that the Pulse parser with the actual EverParse validators returns a packet when storage suffices.
The largest conservative bound is **1,340,200 bytes**, leaving at least 756,952 bytes free.
This calculation assumes that the compiler preserves the reviewed allocation sites and object sizes. F* does not prove this native memory bound.

The bound applies to successful parses. It does not establish a bound for every malformed input.
Keep the separate exhaustion result for insufficient capacity. A caller can supply a smaller workspace.

### Allocation rules

The [calculation and tests](../migration/parser_workspace.py) use the following byte counts for the current generated C.
The allocator retains every allocation until release or failure. Each allocation starts at a multiple of 16.
Round each size up to that alignment except for the final 56-byte packet root.

| Operation | Workspace bytes |
| --- | ---: |
| Input snapshot of `n` bytes | `16 × (n + 1)` |
| Split a prefix of `k` bytes, including both empty nodes | `S(k) = 32 × (k + 1)` |
| Decode a name of expanded wire length `q` with `l` labels | `D(q,l) = 32 × (q + l)` |
| Scan an uncompressed question or owner and append its offsets | `B(l) = 32 × l + 48` |
| Scan a two-byte pointer and append its offset | 48 |
| Question list node, including an empty node | 32 |
| Resource record list node, including an empty node | 64 |
| Check TXT strings or OPT options | 0 |
| Store a payload of length `p` in the packet | `A(p)` |

`A(p)` rounds the payload up to a multiple of 16, with `A(0) = 0`.
A name allocates one split per label and one name node per label plus an empty node.
The wire scan skips labels and record data in the original list. It allocates one 16-byte node per offset and one empty node.
The append operation copies each offset once. The root or pointer contributes one final offset.
The [workspace test](../migration/c/parser_workspace_test.c) checks the structure sizes, alignment, and resource limits.

### Accepted packets through 1,100 bytes

This range covers all question-only packets, two-A answers, and records with names in their data.
A question or owner occupies at most 255 uncompressed bytes. A wire name with a final pointer can occupy 256 bytes.
Even an SOA answer with two such names and 20 timer bytes fits this range.

The question-only validator ignores the header counts. Its question occupies the entire body and ends with four bytes.
If the question count is zero, a record parser would see the same uncompressed name but would need ten more bytes.
If the count exceeds one, the parser cannot complete another question. Thus acceptance requires one question and no records.
The other selectors require exact section counts.

The following conservative sum gives **1,189,032 bytes** at `n = 1100`.

- The snapshot uses `16 × (n + 1)` bytes. Each decoded name needs at most `D(255,127) = 12,224` bytes.
- Allow 70 name decodes. The five compressed data selectors, general answer selector, and validator dispatch each inspect at most six names.
  This includes repeated SOA parsing. Allow two more names for the owner trial.
  Only the two SOA selectors can both inspect further names for the same record type.
  Allow five further names per selector and five for dispatch. Semantic parsing adds at most four names.
  The other section counts select shorter paths.
- Allow ten scans of the complete message. The owner trial can cause one scan.
  The two SOA selectors can cause four, dispatch can cause two, and semantic parsing can cause three.
  Each scan costs at most `24 × n + 512`. The scan does not split the payload or the labels.
  At most one SOA record or two A records can occur. Thus a scan visits at most four names.
  An SOA scan can copy each offset twice after it creates the original node.
  Each nonterminal offset costs at most 48 bytes and consumes at least two input bytes.
  The terminal offset and the empty node need at most 64 bytes per name.
  The 512 extra bytes cover four terminals and the empty offset lists.
- Reserve 8,192 bytes for short prefix splits and pointer lists.
  The five compressed data selectors can inspect the general fields and then inspect the question again.
  Allow 16 prefix splits of up to 12 bytes, plus 32 temporary pointer nodes of 16 bytes each.
- Reserve `34 × n + 1024` bytes for payloads, lists, and the packet root.
  A record with names in its data can require one split for validation. A split costs 32 bytes per payload byte plus 32 bytes.
  Packet storage costs one byte per payload byte plus at most 15 bytes of padding per record.
  Allow two records, two question nodes, five record nodes, and the packet root.

### Exact conditions for larger accepted packets

For `n > 1100`, only opaque or TXT answers and OPT packets can succeed.
Here an opaque answer means a record whose parser stores its payload without type-specific shape checks.
The packet fits exactly when the applicable sum below is at most the supplied capacity.
The formulas count both selector evaluation and the later [validator dispatch](../migration/DNS.Migration.ParserCall.fst).
They apply to the [current selector order](../src/protocol/DNS.Protocol.ParserModel.fst) and [wire scans](../src/protocol/DNS.Name.fst).

**Single answer.** Let `p` be the payload length and `Q` the decoded question cost.
An answer with no owner pointer consumes 26 bytes plus the two wire names and its payload.
A compressed owner consumes two bytes. Its target must be an earlier question boundary in this packet class.
Start with `16 × (n + 1) + 376 + A(p)`.
The 376 bytes cover two question nodes, four record nodes, and the packet root.
TXT and opaque answers have the same storage cost. The number of TXT strings does not affect the allocation count.

- **Compressed owner.** Let `T` be the decoded cost of the target suffix of the question.
  Let `Bq` be the cost to scan the question. Add `2 × (S(4) + 48) + 3 × (Q + T + Bq + 48 + 32)`.
  Selection, dispatch, and semantic parsing each decode the question and owner and scan the complete message.
  Each scan includes a question offset list, the owner pointer, and two empty offset lists.
- **Uncompressed owner.** Let `O` be its decoded cost. Let `Bq` and `Bo` be the costs to scan the question and owner.
  One scan costs `W = Bq + Bo + 32`.
  Add `8 × (S(4) + Q + O) + Q + 48 + W`.
  Seven inspections and semantic parsing decode both names. The owner trial also decodes the question.
  Its tentative length uses bytes 10 and 11 from the start of the owner, counting from zero, in network order.
  If that length equals the bytes after this pair, add another `W`.
  In that case also add 32 for a root owner or 64 for a first label of length one.

**OPT.** Let `p` include all option headers. Start with `16 × (n + 1) + 344 + 3 × 32 + 48 + 32 + A(p)`.
The parser decodes the root three times. It stores the complete option payload once.
If the packet includes a question, add `32 + 3 × Q + 2 × S(4) + Bq`.

### Coverage through the input limit

The calculation sets `n = 65,535` and allows a payload as large as the entire message.
It allows each decoded name to use 12,224 bytes and each question or owner scan to use 4,112 bytes.
The uncompressed case allows both owner scans and the largest extra charge of 64 bytes.
For OPT, the bound includes the question. Each term increases or stays constant as the corresponding length or count increases.

| Accepted class | Upper bound in bytes |
| --- | ---: |
| Any accepted message through 1,100 bytes | 1,189,032 |
| Larger answer with an uncompressed owner | 1,340,200 |
| Larger answer with a compressed owner | 1,200,824 |
| Larger OPT packet | 1,155,768 |

The largest test uses two 255-byte names. The question has 127 one-byte labels.
The owner starts with four one-byte labels, then a three-byte label and 121 one-byte labels.
Bytes 10 and 11 of the owner hold the tentative length inside the three-byte label. This causes the extra scan.
Both compiler profiles exercise the 65,535-byte packet under the 64 KiB stack limit.

### Reproduce the workspace checks

Run `make candidate-parser-extract` in the candidate image. Then run `make pulse-parser-everparse-check` in the Low* image.
The comparison covers 79 existing fixtures and 54 additional workspace cases.
The test allocator counts the aligned demand of the unrestricted Pulse extraction, including the final root on success.
It excludes its own tracking metadata. The test compares packet fields and validator calls with the stable parser.
Every test packet must fit the full workspace. The test also checks exact capacity and one byte less.
It checks the input, workspace guard, and empty output on failure.
A smaller workspace can exhaust storage before the validator runs.

| Input | Message bytes | Required bytes | Result with 2 MiB |
| --- | ---: | ---: | --- |
| TXT that exceeded 2 MiB before DR-0051 | 17,021 | 514,616 | Success |
| TXT with 127 labels in each name | 65,535 | 1,331,352 | Success |
| TXT with an extra scan and 64,999 empty strings | 65,535 | 1,339,352 | Success |
| Compressed TXT with 126 labels | 65,535 | 1,200,264 | Success |
| Opaque answer with root names | 65,535 | 1,116,472 | Success |
| OPT with one option or 16,378 empty options | 65,535 | 1,114,616 | Success |
| Oversized CNAME with a compressed owner | 65,535 | 1,055,768 | Rejection |
| Truncated final TXT string | 65,535 | 1,241,320 | Rejection |
| Truncated final OPT option | 65,535 | 1,048,632 | Rejection |
| All zero bytes | 65,535 | 1,048,576 | Rejection |
Check the allocation formulas after changes to the selector order, generated layouts, allocator, or payload checks.

## Evidence from the current extraction

The candidate builds the input list before it selects a validator.
For an input of length `n`, `read_range` makes `n + 1` allocations, including the empty list node.
The x86-64 build uses 16 bytes per node. The largest snapshot alone therefore needs 1,048,576 bytes before allocator overhead.
The [test allocator](../migration/c/parser_smoke_support.c) also keeps a global allocation list and calls `abort()` on allocation failure.

The extracted loop builds the suffix from the last byte toward the first.
GCC 16.2.1 reported one 48-byte static frame for `DNS_Migration_PulseParser_read_range` on x86-64 at `-O1`.
The object calls only the allocator from this function. The frame size excludes the allocator and the rest of the parser.
The earlier recursive copy used 32 bytes per frame and reached 2 MiB at the input ceiling.

Both standalone parsers use `DNS.Name.byte_length` for executable byte counts.
F* proves that the accumulator returns the initial count plus the standard list length.
KaRaMeL emits a loop with `-ftail-calls`. GCC 16.2.1 reported one 16-byte frame for the candidate length traversal on x86-64 at `-O1`.
With the full workspace, the parser rejected a 65,535-byte all-zero input under a 256 KiB process stack limit.

F* proves that `DNS.Name.split_bytes` returns the same prefix and suffix as `L.splitAt` for every count and input.
The split collects the prefix in reverse order. A second loop restores byte order.
Both standalone parsers extract these traversals as loops. The candidate split and reversal use fixed frames of 48 and 32 bytes respectively.
The workspace holds both copies of each split prefix until release. Name decoding still uses this operation.

The [wire scan](../src/protocol/DNS.Name.fst) uses an end position and skips bytes in the original list.
F* proves that a scan of a bounded prefix gives the same offsets as a scan of a separate prefix list.
On success it preserves the remaining bytes, including the suffix beyond the end position. On failure both scans return `None`.
This proof covers the names in record data, including both SOA names and the check for 20 timer bytes.
F* also proves equality of the complete ordered offset lists for every input. The original scan remains a proof model only.
The regression test checks that an incomplete pointer or label cannot use the next record to complete a name.

F* proves that the [TXT scan](../src/protocol/DNS.Protocol.ParserModel.fst) gives the same result as the original string validator.
The [OPT scan](../src/protocol/DNS.Protocol.OPT.fst) succeeds exactly when the original option parser returns an option list.
Both scans use the declared prefix and preserve the original fuel limits. The standalone parser does not build the option list.
Both compiler profiles use fixed frames of 48 bytes for TXT and 64 bytes for OPT.
The call graph check rejects a path from either scan to the workspace allocator.

The record parser checks the declared length before it calls the [payload adapter](../migration/c/parser_support.c).
F* proves that the new parser returns the same payload and remaining input as the original split.
The [F* definition](../src/protocol/DNS.Protocol.Payload.fst) specifies a prefix of the list.
The trusted C implementation copies exactly that prefix into contiguous storage. It can leave later records in the source list.
The two-answer test overwrites the original input and checks both returned payloads.

A compressed name can consume at most 256 wire bytes. A final pointer can occupy two bytes in place of a one-byte root.
F* proves this limit and the resulting limits of 258 bytes for MX, 262 for SRV, and 532 for SOA.
The parser rejects impossible lengths before it splits data for name validation. F* proves agreement with the previous shape checks.
Tests cover the maximum valid length, one byte more, and oversized payloads for NS, CNAME, PTR, MX, SRV, and SOA.

The comparison gate also tests the input copy directly with a 256 KiB process stack limit.
It checks an empty range at the end, an interior range, and all 65,535 bytes.
It compares each list element and the entire input allocation, including both guard bytes.

## Stack bound for the standalone workspace parser

The standalone parser fits the 64 KiB limit under the build and library conditions below.
The largest upper bound at `-O2` is **31,160 bytes** from entry at `ism_parser_parse`. This leaves **34,376 bytes**.
The calculation includes validator rejection, both error callbacks, and recovery from workspace exhaustion.
It combines a manual review of the recursion limits and library code with GCC frame reports.
F* does not prove the native stack bound. The release check covers the parser module on x86-64 Linux.

| Packet class | Maximum question frames | Maximum record frames | Project bytes at `-O1` | Release bound at `-O2` (bytes) |
| --- | ---: | ---: | ---: | ---: |
| No matching subset | 2 | 2 | 23,960 | 23,984 |
| Question only | 52 | 24 | 29,816 | 31,160 |
| One answer, including every supported compression variant | 2 | 2 | 24,184 | 24,272 |
| Two A answers | 2 | 3 | 24,440 | 24,560 |
| OPT without a question | 1 | 2 | 24,184 | 24,272 |
| OPT with a question | 2 | 2 | 24,184 | 24,272 |

Each depth includes the last call, even if it rejects the input.
The question and record columns bound both wire scans and section parsers. Only the scans apply when no subset matches.
The one-answer class includes uncompressed answers, compressed owners, and compressed name, MX, SOA, and SRV record data.

### Recursion depths

| Recursive function | Bytes at `-O1` | Bytes at `-O2` | Maximum simultaneous frames |
| --- | ---: | ---: | --- |
| `dns_name_length` | 32 | 32 | 128 |
| `parse_qname_bounded` | 96 | 112 | 129 |
| `parse_qname_compressed_bounded` | 144 | 144 | 129 |
| `scan_wire_name_until` | 96 | 112 | 129 |
| `scan_wire_questions` | 80 | 80 | Question column above |
| `scan_wire_records` | 192 | 192 | Record column above |
| `parse_questions_bytes` | 112 | 128 | Question column above |
| `parse_resource_records_bytes_at` | 256 | 288 | Record column above |
| `FStar_List_Tot_Base_append__krml_checked_int_t` | 48 | 48 | 257 |

Each size covers one recursive frame. At `-O2`, GCC splits some functions into a wrapper and a recursive part.
The calculation counts each wrapper separately and applies the depth limit to the recursive part.

Name parsing and scanning start with 128 units of fuel. Each recursive call consumes one unit, including a compression pointer hop.
A decoded name occupies at most 255 bytes. Each label needs at least two bytes, and the root needs one.
Thus the length traversal visits at most 127 labels and the empty tail.

Under the 64 KiB limit, both builds accept a compressed owner that refers to 126 one-byte labels.
The pointer, labels, and root consume all 128 units of fuel. Both builds reject the same packet with one more label.

A successful wire scan returns at most 128 offsets per name. The append operation recurses only on its first list.
An SOA record can supply two names, so this list has at most 256 offsets.
Offsets from later records occur in the second list. [Name and offset traversals](../src/protocol/DNS.Name.fst)

The question-only selector accepts at most 271 bytes and does not check the section counts.
After the 12-byte header, each recursive step consumes at least five bytes per question or eleven per record.
This gives at most `1 + floor(259 / 5)` question frames or `1 + floor(259 / 11)` record frames.
These limits hold even when the header overstates a count.

The other selectors check the exact section counts.
During selection, only compressed single-answer classifiers can start a section scan. They first require one question and one answer.
If no subset matches, the parser skips validation and semantic section parsing.
For each selected class, the calculation allows all wrapper branches and combines independent depth limits conservatively. [Selection and section parsers](../src/protocol/DNS.Protocol.ParserModel.fst)

### Compiled call chains

The candidate image used GCC 16.2.1 for the extracted parser. The Low* image used GCC 16.1.1 for the adapters, validators, and shell hook.
Both targeted x86-64 Linux. The release check uses the Pulse runtime compiler flags at `-O2` with `-pthread`.
The assessment multiplies each recursive frame size by its depth and adds the largest child bound.
It counts bounded dynamic frames at their maximum and adds 128 bytes once for the x86-64 red zone.

The release check compares the linked calls and jumps in `objdump` with the GCC reports for 104 reachable functions.
Both compiler profiles require the wire scan to call `DNS_Name_skip_bytes`.
The [check](../migration/parser_stack.py) rejects calls from the scan to the byte split or reversal helpers.
GCC merged `u16_from_be0` with `u16_from_be`. The check requires a common address before it counts one frame for both names.
It checks the callback arguments in the C source. The review assumes that the compiler preserves those arguments and emits local switch tables.

At `-O2`, the largest sum includes 24 record parser frames, 52 question scans, 24 record scans, and 129 name scans.
The other 904 bytes cover the adapter, Pulse entry point, record data check, wrappers, and allocator.
The calculation is `24 × 288 + 52 × 80 + 24 × 192 + 129 × 112 + 904 + 128 = 31,160` bytes.
This sum allows the individual depth limits to coincide. Actual stack use can be lower.

At `-O1`, the largest sum includes 24 record frames, 129 compressed name frames, and 128 name length frames.
The calculation is `24 × 256 + 129 × 144 + 128 × 32 + 872 + 128 = 29,816` bytes.

The workspace adapter supplies `ism_parser_validate`, which can call 19 wrappers. The EverParse wrappers supply `DefaultErrorHandler` to the validators.
On a recorded error, the wrapper calls [the shell hook](../shell/everparse_error.c) and returns the rejection status.
The hook performs no I/O, allocates no storage, and calls no other function.
At `-O2`, the project frames total at most 1,112 bytes for the default handler and 872 bytes for the shell hook.
These callback totals exclude the red zone. A different hook needs its own bound, including its callees.

### Library calls and assumptions

Both assessment binaries use `-Wl,-z,now` to resolve library symbols before parser entry.
The release check requires eager binding, a single direct dependency on `libc.so.6`, and the reviewed build ID.
The reviewed library is `glibc-2.43-4.fc44.x86_64`, build ID `79bea8ccf296ed42137a854a0cb75020bb783545`.
The M5 rebuild of the Low* image used glibc `2.43-10.fc44`.
Use the reviewed image for the optional test or repeat the library review before changing the expected build ID.
For images from before M5, add `ISM_BACKEND=lowstar` to each Low* Make command.
Use standard library bindings without interposition, profiling, or audit hooks.

The release check adds the following costs from the library disassembly to the corresponding project frames.

- `_setjmp` disables signal mask storage. Its tail jumps through `__sigsetjmp` and `__sigjmp_save` need only the eight-byte return address.
  The bound is `320 + 8 = 328` bytes.
- `longjmp` uses 32 bytes including its return address. `_longjmp_unwind` restores its frame before it jumps to `__pthread_cleanup_upto`.
  That routine uses another 48 bytes including its return address. The later `__longjmp` restores the saved stack pointer.
  The bound is `31,032 + 32 + 48 = 31,112` bytes. Neither path increases the largest bound.

No function between the recovery point and the allocator registers a cleanup handler. The library therefore calls no handler during recovery.
The workspace test registers a caller cleanup handler before parser entry. It checks exhaustion and rejection of an OPT record with a nonroot owner.
The handler runs once when the caller removes it. Keep asynchronous cancellation and signal handling outside this budget.

The calculation assumes that extraction preserves F* semantics and that the caller meets the workspace contract.
These assumptions exclude the diagnostic calls to `__assert_fail`, `fprintf`, `printf`, and `exit` for the following reasons.

- The generated match failures require an invalid constructor or an invalid validator kind. On exhaustion, the allocator jumps directly to the recovery point.
- The flags calculation uses nonnegative values and positive divisors. The largest checked product is `255 × 256`.
- The [record parser](../src/protocol/DNS.Protocol.ParserModel.fst) supplies at least the declared number of list elements to the prefix adapter.

The standalone calculation excludes the caller, the comparison executable, and its tracing wrappers.
The release check rejects unexpected library calls, callback targets, and changes to the reviewed recovery bindings.

### Repeat the assessment

Run these targets on the same checkout, in order.

1. Run `make candidate-parser-stack-frames` in the pinned candidate image.
2. Run `make pulse-parser-release-check` in the pinned Low* image.
3. For the optional assessment of project frames at `-O1`, run `make pulse-parser-stack-assess` in the Low* image.

Each stable target checks the candidate hashes. It links the measured objects and runs the workspace test under a 64 KiB process stack limit.
The script rejects unknown frames, unexpected recursion, and bounds above 64 KiB.
Review the depth limits again after changes to fuel, section guards, callback targets, or offset lists.
Repeat the measurements and library review after changes to the compiler, target, flags, or runtime.
Check the final server binary and the stack available at the call site before deployment.
[Stack calculation](../migration/parser_stack.py) and [build targets](../migration/parser.mk)

The frame reports and call graphs use the `.su` and `.ci` suffixes.
Read the `read_range` entry in the resulting `.su` file. Inspect its call targets with `objdump -dr`.
Inspect the loops for the byte count, split, reversal, and skip in the same object.
Measure the node with `sizeof(Prims_list__uint8_t)` from the generated `DNS_Protocol_Payload.h`.

## Live MsQuic loopback

The [optional build](../migration/parser_runtime.mk) checks the parser in the executable that runs both sides of the DoQ exchange.
Run these commands in order on one checkout.

1. In the candidate image, run `make candidate-parser-stack-frames candidate-check`.
2. In the Low* image, run `make pulse-parser-runtime-check`.

The stable target first checks the standalone release parser and the guarded ingress runtime.
It links the measured parser, validators, arithmetic helpers, and shell error hook with the checked Pulse archives.
The new executable uses `ISM_USE_PULSE_PARSER=1`. Its files are in `dist/pulse-parser-runtime-v2026.09.13/`.
The default build and the independent guarded ingress check keep their existing worker.

### Admission and response

The [worker adapter](../shell/pulse_worker_adapter.c) rejects an invalid connection or a pending send before it supplies a table snapshot.
Pulse finds the first matching stream. It calls the parser only for a ready stream in parser mode.
The [parser callback](../migration/c/parser_worker.c) reserves one slot per process with an atomic flag.
It allocates 2 MiB on the heap. It passes the logical message length as both the input size and the read limit.
It releases any packet and frees the storage before it clears the flag. The reservation covers only parser storage.
The callback returns a status code. The [Pulse dispatcher](PULSE_WORKER_C_ABI.md#table-dispatch) selects the response.

| Parser outcome | Worker action |
| --- | --- |
| Acceptance | Run the existing minimal worker with its own question checks and EverParse callback. |
| Rejection | Request FORMERR only for a complete header with a zero ID. |
| Invalid arguments, insufficient stack, unknown stack bounds, busy slot, allocation failure, or exhaustion | Return zero without writing a response or starting a send. |

The minimal worker still checks the response capacity. It can return FORMERR for an accepted packet outside its question subset.
For example, the worker test parses a 65,535-byte OPT packet and checks the 12-byte error response.
This path uses the parser result for selection. It does not answer from a zone or cache.
A caller can retry a ready stream after a resource failure. The loopback server has no automatic retry policy.

### Stack at the call site

The adapter obtains the current thread's stack range and guard size from pthread.
It checks the range for overflow and reads `%rsp` on x86-64 Linux.
It subtracts the low address and the guard size from the stack pointer. This conservatively excludes the guard even on a separate mapping.
Admission requires at least 81,920 bytes, including the 64 KiB parser budget and a 16 KiB platform reserve.
The reserve is a local design choice. The worker needs enough stack for allocation and pthread calls before the measurement.
The check assumes a continuous thread stack and excludes alternate stacks, asynchronous cancellation, and signal handlers.

The [binary check](../migration/parser_stack.py) repeats the parser call graph comparison on `stream-smoke`.
It checks for a single direct parser call in the worker and the reviewed stack comparison before that call.
The linked instructions use the same stack pointer from measurement to the call.
The check also requires the guarded ingress symbols. It permits the six reviewed `DNS_Protocol` helpers from the parser objects.
The executable uses eager binding, the reviewed glibc build, and MsQuic v2.5.9 at `/opt/msquic/lib/libmsquic.so.2`.
The MsQuic build ID is `af8aa2a43f3a538d9811dc87ba22762210653213`. Review changes to either library before accepting a new build.

The [worker test](../migration/c/parser_worker_test.c) checks 33,110 combinations of inputs and capacities.
It also checks refusal on a 64 KiB thread stack, concurrent admission, unavailable stack information, allocation failure, and exhaustion during parsing.
The test retries the same ready stream and checks send completion. Its linker wrappers apply only to `worker-test`.

The repository supplies a loopback executable. Deployment checks remain open for the final server and each target.
Repeat the review with the deployed caller, library builds, compiler flags, thread configuration, and platform reserve. See DR-0052.

### Measurements for each executable

Use the [loopback build](#live-msquic-loopback) with the reviewed Low* image.
Run `make ISM_BACKEND=lowstar pulse-parser-runtime-check PARSER_MEASURE_RUNS=3` for three exchanges.
The [measurement tool](../migration/measure_parser_target.py) combines the [stack bounds](../migration/parser_stack.py) with the live samples.
The build saves the report in `dist/pulse-parser-runtime-v2026.09.13/stack.json`.
A report with the `loopback` flag set to `true` covers the test server only.

On 2026-12-29, the x86-64 Linux test used the reviewed glibc and MsQuic builds above.
The file `stream-smoke` contained 230,952 bytes. Its SHA-256 digest was `d04163a8738ad9f99217038ad5715d6d02b87d2bd08586683c8991e9ec6f870c`.
Each of the three runs accepted one 33-byte query and returned the expected response.
Each callback reported 8,361,776 bytes available after the 16 KiB reserve.
The largest calculated bound was 31,160 bytes. This leaves 34,376 bytes within the 64 KiB parser budget.

For a separate deployment, run the tool on each x86-64 Linux target with the actual executable.
Use only trusted binaries. The tool uses `ldd` and runs the binary.
Use the reviewed library builds and binding rules. Keep the executable symbols for the binary checks.
Use the GCC `.ci` files from that build. Keep their source paths accessible from the working directory.
Different libraries, compiler settings, stack layouts, or call paths require a new review.

1. Select the stream callback that MsQuic uses in the final server.
   Use `ism_msquic_runtime_stream_callback` or a wrapper that calls it directly.
2. Use a test mode that exits after the exchange. Keep the deployment threads and stack settings.
   Use the worker that calls `ism_parser_worker_observe` after parser acceptance.
   Print one line per sample on standard output in the [loopback format](../shell/msquic_stream_smoke.c).
   Send logs to standard error. Exit with status zero only after a successful exchange.
3. Supply the executable, callback, test arguments, and matching reports to the tool.
   Use a distinct target name and output file for each configuration.
   The example uses shell variables for the target, executable, and callback.
   The Bash array `reports` contains the GCC reports for the parser, workspace, helpers, validators, and error hook.
   Replace `--arg=--self-test` with the arguments for the executable.

```bash
python3 migration/measure_parser_target.py --target "$target" --binary "$server" \
  --callback "$callback" --arg=--self-test --runs 3 "${reports[@]}" > "$target.json"
```

Check the exit status before you use the JSON report. The default timeout is 120 seconds per run.
It records the file size, SHA-256 digests, library build IDs, stack bounds, and available stack after the reserve.
The tool compares the binary and report digests before and after the static checks and after each run.
It rejects changes, a failed run, a run without samples, or a sample below 65,536 bytes.
In loopback mode it requires the test callback and one accepted 33-byte query per run.

The tool checks the named callback in the linked code. It cannot prove which callback MsQuic registered or which path produced a sample.
Review registration, the observer, compiler reports, workload, and thread settings for each target.
The digests identify the files. They cannot establish that the reports came from the same build.
A sample cannot guarantee stack availability for later calls. The runtime still checks each call.

## Conditions for runtime integration

- Bound the deepest reachable call chain for each release target with the actual compiler flags.
  Include indirect calls, validator error paths, recursion depth, and dynamic stack allocations.
  An unresolved call or frame size leaves the stack check open.
- Exercise allocation failure throughout a parse. Check input preservation, empty output, immediate workspace reuse, and independence between two live packet borrows.
- Exercise exact capacity, one byte below the required capacity, and the maximum legal input length.
  Record peak workspace use. Compare successful packets and ordinary rejections against the stable parser with the same validators.
- Before claiming stable acceptance coverage, show that every supported input fits the budget or document the precise restriction.
  Fixture agreement alone cannot establish that property.

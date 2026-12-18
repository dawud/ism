# Pulse parser resource contract

The standalone C entry point implements workspace allocation and packet release for the Pulse DNS parser.
DR-0046 defines the production limits. The standalone parser fits the native stack limit under the reviewed build conditions.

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

On x86-64, the single-answer test now needs 3,240 bytes, including the packet root. The earlier split needed 2,440 bytes.
The test exercised every smaller capacity, then reused the storage with exactly 3,240 bytes.
A second packet remained readable after release and reuse of the first workspace.
The test also checked exhaustion during the input copy at the maximum legal message length.
The stable comparison uses the same 79 fixtures and 19 validator calls with the workspace adapter.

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
The workspace holds both copies of the prefix until release. The test parsed an 8 KiB opaque record and checked every payload byte.

F* proves that the EDNS traversal returns the same ordered options or rejection as the original parser for every input and fuel value.
Both standalone parsers extract the traversal and its final reversal as loops. The original parser serves as a proof model only.
GCC reported fixed candidate frames of 96 bytes for the traversal and 64 bytes for the reversal.
Both lists occupy the workspace until release. The workspace test accepted an OPT record with 1,024 options under a 64 KiB process stack limit.
It checked every returned payload byte.

The comparison gate also tests the copy directly with a 256 KiB process stack limit.
It checks an empty range at the end, an interior range, and all 65,535 bytes.
It compares each list element and the entire input allocation, including both guard bytes.

## Stack bound for the standalone workspace parser

The standalone parser fits the 64 KiB limit under the build and library conditions below.
The largest upper bound is **29,816 bytes** from entry at `ism_parser_parse`. This leaves **35,720 bytes**.
The calculation includes validator rejection, both error callbacks, and recovery from workspace exhaustion.
It combines a manual review of the recursion limits with GCC frame reports. F* does not prove the native stack bound.

| Packet class | Maximum question frames | Maximum record frames | Project stack bound (bytes) |
| --- | ---: | ---: | ---: |
| No matching subset | 2 | 2 | 23,960 |
| Question only | 52 | 24 | 29,816 |
| One answer, including every supported compression variant | 2 | 2 | 24,184 |
| Two A answers | 2 | 3 | 24,440 |
| OPT without a question | 1 | 2 | 24,184 |
| OPT with a question | 2 | 2 | 24,184 |

Each depth includes the last call, even if it rejects the input.
The question and record columns bound both wire scans and section parsers. Only the scans apply when no subset matches.
The one-answer class includes uncompressed answers, compressed owners, and compressed name, MX, SOA, and SRV record data.

### Recursion depths

| Recursive function | Bytes per frame | Maximum simultaneous frames |
| --- | ---: | --- |
| `dns_name_length` | 32 | 128 |
| `parse_qname_bounded` | 96 | 129 |
| `parse_qname_compressed_bounded` | 144 | 129 |
| `scan_wire_name` | 96 | 129 |
| `scan_wire_questions` | 80 | Question column above |
| `scan_wire_records` | 176 | Record column above |
| `parse_questions_bytes` | 112 | Question column above |
| `parse_resource_records_bytes_at` | 256 | Record column above |
| `FStar_List_Tot_Base_append__krml_checked_int_t` | 48 | 257 |

Name parsing and scanning start with 128 units of fuel. Each recursive call consumes one unit, including a compression pointer hop.
A decoded name occupies at most 255 bytes. Each label needs at least two bytes, and the root needs one.
Thus the length traversal visits at most 127 labels and the empty tail.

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

The candidate image used GCC 16.2.1 for the extracted parser. The stable image used GCC 16.1.1 for the adapters, validators, and test hook.
Both targeted x86-64 Linux at `-O1`. The assessment multiplies each recursive frame size by its depth and adds the largest child bound.
It counts bounded dynamic frames at their maximum and adds 128 bytes once for the x86-64 red zone.
The call graph contains 106 reachable project functions. A check with `objdump -d` matched their direct calls to the GCC reports.

The largest sum includes 24 record frames, 129 compressed name frames, and 128 name length frames.
The other 872 bytes cover the workspace adapter, Pulse entry point, record data check, compressed name wrapper, byte counters, and integer addition.
The calculation is `24 × 256 + 129 × 144 + 128 × 32 + 872 + 128 = 29,816` bytes.
This sum allows the individual depth limits to coincide. Actual stack use can be lower.

The workspace adapter supplies `ism_parser_validate`, which can call 19 wrappers. The EverParse wrappers supply `DefaultErrorHandler` to the validators.
On a recorded error, the wrapper calls `DNSProtocolEverParseError`. The standalone test supplies an empty hook.
Including the callback frame, the project frames total at most 1,048 bytes for the default handler and 824 bytes for the test hook.
These callback totals exclude the red zone. A different hook needs its own bound, including its callees.

### Library calls and assumptions

The script reports the project frames up to each library call. The following manual check covers the stable image with `LD_BIND_NOW=1`.
This setting resolves library symbols before parser entry. The check assumes the standard library bindings and no intervening thread cleanup handlers.
The reviewed library is `glibc-2.43-4.fc44.x86_64`, build ID `79bea8ccf296ed42137a854a0cb75020bb783545`.

- `_setjmp` disables signal mask storage. Its tail jumps through `__sigsetjmp` and `__sigjmp_save` need only the eight-byte return address.
  The bound is `320 + 8 = 328` bytes.
- `longjmp` uses 32 bytes including its return address. `_longjmp_unwind` restores its frame before it jumps to the thread cleanup routine.
  That routine uses another 48 bytes including its return address. The later `__longjmp` restores the saved stack pointer.
  The bound is `27,888 + 32 + 48 = 27,968` bytes. Neither path increases the largest bound.

The calculation assumes that extraction preserves F* semantics and that the caller meets the workspace contract.
These assumptions exclude the diagnostic calls to `__assert_fail`, `fprintf`, `printf`, and `exit` for the following reasons.

- The generated match failures require an invalid constructor or an invalid validator kind. On exhaustion, the allocator jumps directly to the recovery point.
- The flags calculation uses nonnegative values and positive divisors. The largest checked product is `255 × 256`.
- The record and option parsers supply lists of exactly the declared length to the payload adapter.
  [Record parser](../src/protocol/DNS.Protocol.ParserModel.fst) and [option parser](../src/protocol/DNS.Protocol.OPT.fst)

The production check still requires a review of library bindings, cleanup handlers, and the actual error hook.
The standalone calculation excludes the comparison executable and its tracing wrappers.

### Repeat the assessment

Run these targets on the same checkout, in order.

1. Run `make candidate-parser-stack-frames` in the pinned candidate image.
2. Run `make pulse-parser-stack-assess` in the pinned stable image.

The stable target checks the candidate hashes. It links the measured objects and runs the workspace test under a 64 KiB process stack limit.
The script rejects unknown frames, unexpected recursion, and project bounds above 64 KiB. It checks project code only.
Review the depth limits again after changes to fuel, section guards, callback targets, or offset lists.
Repeat the measurements and library review after changes to the compiler, target, flags, or runtime.
[Stack calculation](../migration/parser_stack.py) and [build targets](../migration/parser.mk)

The frame reports and call graphs use the `.su` and `.ci` suffixes.
Read the `read_range` entry in the resulting `.su` file. Inspect its call targets with `objdump -dr`.
Inspect the loops for the byte count, split, and reversal in the same object.
Measure the node with `sizeof(Prims_list__uint8_t)` from the generated `DNS_Protocol_Payload.h`.

## Conditions for runtime integration

- Bound the deepest reachable call chain for each release target with the actual compiler flags.
  Include indirect calls, validator error paths, recursion depth, and dynamic stack allocations.
  An unresolved call or frame size leaves the stack check open.
- Exercise allocation failure throughout a parse. Check input preservation, empty output, immediate workspace reuse, and independence between two live packet borrows.
- Exercise exact capacity, one byte below the required capacity, and the maximum legal input length.
  Record peak workspace use. Compare successful packets and ordinary rejections against the stable parser with the same validators.
- Before claiming stable acceptance coverage, show that every supported input fits the budget or document the precise restriction.
  Fixture agreement alone cannot establish that property.

# Pulse parser resource contract

The standalone C entry point implements workspace allocation and packet release for the Pulse DNS parser.
DR-0046 defines the production limits. The full native stack check remains open.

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

The full parser still exceeds 64 KiB on the measured x86-64 build.
During OPT record validation, `parse_edns_options_bytes` retains one 80-byte frame per option before it constructs the result list.
The supported OPT grammar permits enough options to exceed the stack ceiling. Other parser paths and validator calls still require review.

The comparison gate also tests the copy directly with a 256 KiB process stack limit.
It checks an empty range at the end, an interior range, and all 65,535 bytes.
It compares each list element and the entire input allocation, including both guard bytes.

To repeat the frame measurement, compile the candidate parser object with `-fstack-usage` added to `PARSER_CFLAGS` in [the parser build](../migration/parser.mk).
Read the `read_range` entry in the resulting `.su` file. Inspect its call targets with `objdump -dr`.
Inspect the loops for the byte count, split, and reversal in the same object. Include allocator and validator calls in any full-parser bound.
Measure the node with `sizeof(Prims_list__uint8_t)` from the generated `DNS_Protocol_Payload.h`.
Repeat these checks when the compiler, target, or flags change.

## Conditions for runtime integration

- Account for all remaining recursion, including name traversal, parser selection, packet construction, and library calls.
- Bound the deepest reachable call chain for each release target with the actual compiler flags.
  Include indirect calls, validator error paths, recursion depth, and dynamic stack allocations.
  An unresolved call or frame size leaves the stack check open.
- Exercise allocation failure throughout a parse. Check input preservation, empty output, immediate workspace reuse, and independence between two live packet borrows.
- Exercise exact capacity, one byte below the required capacity, and the maximum legal input length.
  Record peak workspace use. Compare successful packets and ordinary rejections against the stable parser with the same validators.
- Before claiming stable acceptance coverage, show that every supported input fits the budget or document the precise restriction.
  Fixture agreement alone cannot establish that property.

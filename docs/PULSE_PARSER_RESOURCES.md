# Pulse parser resource contract

This contract applies to a future synchronous C entry point for the Pulse DNS parser.
The standalone comparison uses a different allocator. DR-0046 records the decision.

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

## Evidence from the current extraction

The candidate builds the input list before it selects a validator.
For an input of length `n`, `read_range` makes `n + 1` allocations, including the empty list node.
The x86-64 build uses 16 bytes per node. The largest snapshot alone therefore needs 1,048,576 bytes before allocator overhead.
The [test allocator](../migration/c/parser_smoke_support.c) also keeps a global allocation list and calls `abort()` on allocation failure.

The extracted loop builds the suffix from the last byte toward the first.
GCC 16.2.1 reported one 48-byte static frame for `DNS_Migration_PulseParser_read_range` on x86-64 at `-O1`.
The object calls only the allocator from this function. The frame size excludes the allocator and the rest of the parser.
The earlier recursive copy used 32 bytes per frame and reached 2 MiB at the input ceiling.

The comparison gate also tests the copy directly with a 256 KiB process stack limit.
It checks an empty range at the end, an interior range, and all 65,535 bytes.
It compares each list element and the entire input allocation, including both guard bytes.

To repeat the frame measurement, compile the candidate parser object with `-fstack-usage` added to `PARSER_CFLAGS` in [the parser build](../migration/parser.mk).
Read the `read_range` entry in the resulting `.su` file. Inspect its call targets with `objdump -dr`.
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

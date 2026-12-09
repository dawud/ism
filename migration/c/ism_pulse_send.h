#ifndef ISM_PULSE_SEND_H
#define ISM_PULSE_SEND_H

#include "ism_pulse_table.h"

#define ISM_PULSE_SEND_ABI_VERSION 3U
#define ISM_PULSE_SEND_REJECTED 0U
#define ISM_PULSE_SEND_ACCEPTED 1U
#define ISM_PULSE_SEND_INVALID UINT32_MAX
#define ISM_PULSE_SEND_COMPLETED 0U
#define ISM_PULSE_SEND_DROPPED 1U

/* Candidate-only persistent metadata; no generated type crosses this ABI. */
typedef struct ism_pulse_send_session_s ism_pulse_send_session;
typedef struct ism_pulse_send_notification_s {
  uint64_t stream_id;
  uint64_t generation;
} ism_pulse_send_notification;
typedef struct ism_pulse_send_descriptor_s {
  ism_pulse_send_notification notification;
  const uint8_t *data;
  uint32_t length;
  uint32_t physical_slot;
  uint8_t fin;
} ism_pulse_send_descriptor;

_Static_assert(sizeof(ism_pulse_send_notification) == 16 &&
               sizeof(ism_pulse_send_descriptor) == 40 &&
               offsetof(ism_pulse_send_descriptor, data) == 16 &&
               offsetof(ism_pulse_send_descriptor, fin) == 32,
               "send ABI requires reviewed native x86_64 layout");

uint32_t ism_pulse_send_abi_version(void);

/* Copies metadata; borrows four separate live message allocations with truthful
 * capacities. NULL means invalid input or allocation failure, with no transfer.
 * floor reserves generations through floor; zero is the normal fresh value.
 * Identity is scoped to this live session, not across destruction/recreation. */
ism_pulse_send_session *ism_pulse_send_create(const ism_pulse_table *table, uint64_t floor);

/* Requires a live, exclusively accessed session from create. Pending => REJECTED.
 * Before successful destruction, caller MUST drain/retire its callback namespace.
 * No function can validate dangling/forged session pointers or transport release. */
uint32_t ism_pulse_send_destroy(ism_pulse_send_session *session);

/* Idle-only metadata refresh; never resets the generation. Busy => REJECTED.
 * The snapshot is copied into persistent contexts; its buffers remain borrowed.
 * The caller may retire replaced message storage after successful idle load. */
uint32_t ism_pulse_send_load_table(ism_pulse_send_session *session, const ism_pulse_table *table);
uint32_t ism_pulse_send_snapshot(ism_pulse_send_session *session, ism_pulse_table *out);

/* On ACCEPTED, the entire response allocation must remain live and immutable
 * until a matching truthful completion/drop. It must be disjoint from message
 * buffers, session storage and out. Zero length/capacity still requires a nonnull
 * live pointer. fin must be 0/1. REJECTED = busy, missing ID or exhausted counter.
 * INVALID or REJECTED preserves all state/bytes and leaves out unchanged. */
uint32_t ism_pulse_send_begin(ism_pulse_send_session *session, uint8_t *response,
                            size_t capacity, uint32_t length, uint64_t id,
                            uint8_t fin, ism_pulse_send_descriptor *out);
uint32_t ism_pulse_send_inspect(ism_pulse_send_session *session, ism_pulse_send_descriptor *out);

/* Pending-only guarded operations, with the table ABI's index/sentinel results.
 * Idle/invalid operation => INVALID. These never touch borrowed byte storage. */
uint32_t ism_pulse_send_table_apply(ism_pulse_send_session *session, uint32_t operation, uint64_t id);

/* Pending-only input check for callers that copy bytes before ingress.
 * This operation reads metadata without reading or writing input bytes.
 * ACCEPTED means the complete range is separate from session storage, messages, and the pending response.
 * Idle returns REJECTED. Invalid descriptors return INVALID.
 * The caller still supplies a live session, truthful capacity, and exclusive access. */
uint32_t ism_pulse_send_check_input(ism_pulse_send_session *session, uint8_t *input, size_t capacity);

/* Pending-only combined ingress selects the first active context for id.
 * Idle or missing ID returns REJECTED. The reserved ID returns REJECTED.
 * Invalid descriptors return INVALID. Rejection preserves state, bytes, and out.
 *
 * ACCEPTED writes the resulting phase to out. Done can follow a bounded copy.
 * The caller supplies live input and aligned output storage with truthful capacities.
 * Both must be separate from session storage, all message arrays, and the full pending response.
 * Input and output must also be separate. Input bytes remain unchanged.
 *
 * For len zero, the adapter ignores the input descriptor and uses local storage.
 * FIN must be zero or one. Calls require exclusive access and external authentication.
 * The operation uses raw combined semantics, including empty FIN on inconsistent body states.
 * The adapter retains no input or output pointer. */
uint32_t ism_pulse_send_ingress(ism_pulse_send_session *session, uint64_t id,
                              uint8_t *input, size_t input_capacity, uint32_t len,
                              uint8_t fin, ism_pulse_phase *out);

/* Route the ORIGINAL notification to its ORIGINAL live session. Both ID and
 * generation must match. No authentication or quiescence proof is implied.
 * Idle/mismatch => REJECTED, invalid outcome => INVALID; neither changes state.
 * ACCEPTED releases the response borrow and removes precisely its reserved
 * context. Caller may then reuse response storage. All calls are serialized. */
uint32_t ism_pulse_send_finish(ism_pulse_send_session *session,
                             ism_pulse_send_notification notification, uint32_t outcome);

#endif

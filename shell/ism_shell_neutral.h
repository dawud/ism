#ifndef ISM_SHELL_NEUTRAL_H
#define ISM_SHELL_NEUTRAL_H

#include <stdbool.h>
#include <stdint.h>
#include "ism_shell_limits.h"
#include "ism_pulse_send.h"

/* These types belong to the shell, not to either F* compiler.
 * The phase tags differ from the generated tags and the neutral ABI tags.
 * Conversions must use named cases. */
#define ISM_NEUTRAL_LENGTH 16U
#define ISM_NEUTRAL_LENGTH_HIGH 17U
#define ISM_NEUTRAL_BODY 18U
#define ISM_NEUTRAL_AWAITING_FIN 19U
#define ISM_NEUTRAL_PROCESSING 20U
#define ISM_NEUTRAL_DONE 21U

typedef struct {
  uint8_t tag;
  uint8_t case_ReadingLengthHigh;
  struct { uint32_t fst, snd; } case_ReadingMessage;
  uint32_t case_AwaitingFin;
  uint32_t case_Processing;
} ism_neutral_phase;

typedef struct {
  uint64_t sc_id;
  ism_neutral_phase sc_phase;
  uint8_t *sc_buf;
} ism_neutral_stream_context;

typedef struct {
  ism_neutral_stream_context **cc_active;
  uint32_t cc_num;
  uint32_t cc_capacity;
} ism_neutral_connection_context;

typedef struct {
  ism_neutral_stream_context ctx;
  uint8_t message_buffer[ISM_SHELL_STREAM_BUFFER_SIZE];
  bool active;
} ism_neutral_shell_stream;

typedef struct {
  ism_neutral_connection_context ctx;
  ism_neutral_stream_context *active[ISM_SHELL_MAX_STREAMS];
  ism_neutral_shell_stream streams[ISM_SHELL_MAX_STREAMS];
  ism_pulse_send_session *send_session;
  ism_pulse_send_descriptor send_descriptor;
  bool send_pending;
  bool send_retired;
} ism_neutral_shell_connection;

#endif

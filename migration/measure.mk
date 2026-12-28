include Makefile

.PHONY: measure-runtime
MEASURE_BINARY = $(DIST_DIR)/measure-runtime
ifeq ($(ISM_BACKEND),pulse)
measure-runtime: pulse-runtime-compile
	$(CC) $(PULSE_RUNTIME_FLAGS) migration/c/measure_runtime.c \
	  $(PULSE_RUNTIME_CALLBACK_OBJECTS) $(PULSE_RUNTIME_ARCHIVES) -o $(MEASURE_BINARY)
else
measure-runtime: extract
	$(CC) $(C_SMOKE_CFLAGS) $(MSQUIC_CFLAGS) -O2 -DISM_ENABLE_MSQUIC=1 -I shell \
	  -I "$$($(KRML_HOME)/krml -locate-include)" -I "$$($(KRML_HOME)/krml -locate-krmllib)/dist/minimal" \
	  migration/c/measure_runtime.c shell/msquic_connection_runtime.c shell/msquic_runtime.c \
	  shell/ism_event_queue.c shell/msquic_adapter.c shell/ism_shell.c \
	  $(C_COMPILE_SMOKE_SOURCES) -o $(MEASURE_BINARY)
endif
	$(MEASURE_BINARY)

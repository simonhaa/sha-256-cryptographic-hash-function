# ---------- Paths ----------
SRC_DIR   := src
FUNC_DIR  := $(SRC_DIR)/round_functions

SIM_DIR   := sim
MODEL_DIR := model
BUILD     := build

# ---------- Tools ----------
IVERILOG := iverilog
VVP      := vvp
PYTHON   ?= python3          # on Windows: make PYTHON=python
IVFLAGS  := -g2005 -Wall

# ---------- Files ----------
# Design files
SRCS := $(wildcard $(FUNC_DIR)/*.v) \
        $(SRC_DIR)/round_core.v \
		$(SRC_DIR)/message_schedule.v \
		$(SRC_DIR)/k_rom.v \
		$(SRC_DIR)/hash_state.v \
		$(SRC_DIR)/padding.v \
		$(SRC_DIR)/sha256.v \
		$(SRC_DIR)/uart_tx.v \
		$(SRC_DIR)/uart_rx.v \
		$(SRC_DIR)/uart_loopback.v \
        $(SRC_DIR)/uart_wrapper.v


# Testbenches: sim/<name>.v, run with "make run-<name>"
TBS := 	round_functions_tb round_core_tb message_schedule_tb k_rom_tb hash_state_tb padding_tb padding_schedule_tb sha256_tb uart_tx_tb uart_rx_tb tx_tb rx_tb loopback_tb

# Python-generated test data
MODEL_PY := $(MODEL_DIR)/sha256.py $(MODEL_DIR)/gen_trace.py
TRACE    := $(SIM_DIR)/trace_0.hex

.DEFAULT_GOAL := test
.PHONY: test traces clean help
.SECONDARY:

# ---------- Targets ----------
help:
	@echo "make              run all testbenches"
	@echo "make run-<tb>     run one testbench (e.g. run-round_core_tb)"
	@echo "make traces       regenerate Python trace files"
	@echo "make clean        delete build output and traces"

test: $(addprefix run-,$(TBS))

traces: $(TRACE)

# One run of gen_trace.py writes all trace_N.hex files
$(TRACE): $(MODEL_PY)
	$(PYTHON) $(MODEL_DIR)/gen_trace.py

$(BUILD):
	mkdir -p $(BUILD)

# Compile: build/NAME.vvp from sim/NAME.v plus all design files
$(BUILD)/%.vvp: $(SIM_DIR)/%.v $(SRCS) | $(BUILD)
	//$(IVERILOG) $(IVFLAGS) -o $@ $< $(SRCS)
	$(IVERILOG) $(IVFLAGS) -s $* -o $@ $< $(SRCS)

# Run: make run-NAME. Fails the build if the output contains FAIL
run-%: $(BUILD)/%.vvp
	@$(VVP) $< | tee $(BUILD)/$*.log
	@if grep -q FAIL $(BUILD)/$*.log; then exit 1; fi
	
# Testbenches that read the trace files need them first
run-round_core_tb: $(TRACE)
run-message_schedule_tb: $(TRACE)

clean:
	rm -rf $(BUILD) $(SIM_DIR)/trace_*.hex

SRC_DIR := src
SIM_DIR := sim
BUILD   := build

# Design files. Add new modules here as you write them.
SRCS := $(SRC_DIR)/rotr.v \
        $(SRC_DIR)/ch.v \
        $(SRC_DIR)/maj.v \
        $(SRC_DIR)/sigma0.v \
        $(SRC_DIR)/sigma1.v \
        $(SRC_DIR)/big_sigma0.v \
        $(SRC_DIR)/big_sigma1.v

IVERILOG := iverilog
IVFLAGS  := -g2005 -Wall

.PHONY: test clean
.SECONDARY:

# Default: run the round-function testbench
test: run-round_functions_tb

# Create the build folder
$(BUILD):
	mkdir -p $(BUILD)

# Compile any testbench: build/NAME.vvp from sim/NAME.v plus all design files
$(BUILD)/%.vvp: $(SIM_DIR)/%.v $(SRCS) | $(BUILD)
	$(IVERILOG) $(IVFLAGS) -o $@ $< $(SRCS)

# Run a compiled testbench: make run-NAME
run-%: $(BUILD)/%.vvp
	vvp $<

clean:
	rm -rf $(BUILD)
// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Logic that folds values into two bits, alternately, which it gave a constant first, holds no
// state, so its library is not evaluated again for unchanged inputs. Similar logic that may hold
// state is.

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// A library of one kind. The real output is so that its caller does not reuse its results.
`define LIBRARY(name, kind) \
  module name ( \
      input [199:0] left, \
      input [199:0] right, \
      input [2:0] tag, \
      output [5:0] sum, \
      output real level \
  ); \
    /*verilator hier_block*/ \
    folder #(kind) core (.*); \
    assign level = $itor(sum) / 4.0; \
  endmodule
// verilog_format: on

typedef enum int {
  // Folded as described
  PROVEN,
  // Not, but defined by the inputs
  OTHER_BIT,
  OTHER_VARIABLE,
  WIDER,
  MODULUS,
  OFFSET,
  READ_EARLY,
  WRITTEN_LATE,
  COUNTER,
  // Not, and may keep state
  NO_CONSTANT,
  ONE_BIT,
  CONDITION,
  WHOLE,
  OLD_VALUE,
  OLD_SHIFTED
} kind_t;

module folder #(
    parameter kind_t KIND = PROVEN
) (
    input [199:0] left,
    input [199:0] right,
    input [2:0] tag,
    output [5:0] sum
);

  // What step 'n' folds in
  `define TERM(n) ((left[2*(n)+:2] == right[2*(n)+:2]) ^ (tag[1] & right[n]))

  localparam int STEPS = 100;  // Too many to unroll the loop
  logic [2:0][1:0] acc;  // The two bits, below others of the inputs
  logic [1:0] spare;
  assign acc[2:1] = {tag, right[0]};
  assign sum = acc ^ {4'd0, spare};

  if (KIND == PROVEN) begin : gen_proven
    assign spare = 0;
    always_comb begin
      acc[0] = 2'b10;
      for (int n = 0; n < STEPS; ++n) acc[0][n%2] = acc[0][n%2] ^ `TERM(n);
    end
  end
  else if (KIND == OTHER_BIT) begin : gen_other_bit
    assign spare = 0;
    always_comb begin
      acc[0] = 2'b10;
      for (int n = 0; n < STEPS; ++n) acc[0][n%2] = acc[0][1-n%2] ^ `TERM(n);
    end
  end
  else if (KIND == OTHER_VARIABLE) begin : gen_other_variable
    always_comb begin
      acc[0] = 2'b10;
      spare = left[199:198];
      for (int n = 0; n < STEPS; ++n) acc[0][n%2] = acc[0][n%2] ^ spare[n%2] ^ `TERM(n);
    end
  end
  else if (KIND == WIDER) begin : gen_wider
    assign spare = 0;
    always_comb begin
      acc[0] = 2'b10;
      for (int n = 0; n < STEPS; ++n) acc[0][n%2] = (^acc[0]) ^ `TERM(n);
    end
  end
  else if (KIND == MODULUS) begin : gen_modulus
    assign spare = 0;
    always_comb begin
      acc[0] = 2'b10;
      for (int n = 0; n < STEPS; ++n) acc[0][n%3] = acc[0][n%3] ^ `TERM(n);
    end
  end
  else if (KIND == OFFSET) begin : gen_offset
    assign spare = 0;
    always_comb begin
      acc[0] = 2'b10;
      for (int n = 0; n < STEPS; ++n) acc[0][(n+1)%2] = acc[0][(n+1)%2] ^ `TERM(n);
    end
  end
  else if (KIND == READ_EARLY) begin : gen_read_early
    always_comb begin
      acc[0] = left[1:0];
      spare = acc[0];
      acc[0] = 2'b10;
      for (int n = 0; n < STEPS; ++n) acc[0][n%2] = acc[0][n%2] ^ `TERM(n);
    end
  end
  else if (KIND == WRITTEN_LATE) begin : gen_written_late
    assign spare = 0;
    always_comb begin
      acc[0] = 2'b10;
      for (int n = 0; n < STEPS; ++n) acc[0][n%2] = acc[0][n%2] ^ `TERM(n);
      acc[0][0] = acc[0][0] ^ left[199];
    end
  end
  else if (KIND == COUNTER) begin : gen_counter
    assign spare = 0;
    always_comb begin
      acc[0] = 2'b10;
      for (int n = 0; n < STEPS; ++n) begin
        acc[0][n%2] = acc[0][n%2] ^ `TERM(n);
        if (n == 41 && tag[2]) n = n + 1;
      end
    end
  end
  else if (KIND == NO_CONSTANT) begin : gen_no_constant
    assign spare = 0;
    always_comb begin
      for (int n = 0; n < STEPS; ++n) acc[0][n%2] = acc[0][n%2] ^ `TERM(n);
    end
  end
  else if (KIND == ONE_BIT) begin : gen_one_bit
    assign spare = 0;
    always_comb begin
      acc[0][1] = 1'b1;
      for (int n = 0; n < STEPS; ++n) acc[0][n%2] = acc[0][n%2] ^ `TERM(n);
    end
  end
  else if (KIND == CONDITION) begin : gen_condition
    assign spare = 0;
    always_comb begin
      if (tag != 5) acc[0] = 2'b10;
      for (int n = 0; n < STEPS; ++n) acc[0][n%2] = acc[0][n%2] ^ `TERM(n);
    end
  end
  else if (KIND == WHOLE) begin : gen_whole
    assign spare = 0;
    always_comb begin
      acc[0] = 2'b10;
      for (int n = 0; n < STEPS; ++n) acc[0][n%2] = (^acc) ^ `TERM(n);
    end
  end
  else if (KIND == OLD_VALUE) begin : gen_old_value
    assign spare = 0;
    always_comb begin
      acc[0] = acc[0] | 2'b10;
      for (int n = 0; n < STEPS; ++n) acc[0][n%2] = acc[0][n%2] ^ `TERM(n);
    end
  end
  else if (KIND == OLD_SHIFTED) begin : gen_old_shifted
    assign spare = 0;
    always_comb begin
      acc[0] = {acc[0][0], 1'b1};
      for (int n = 0; n < STEPS; ++n) acc[0][n%2] = acc[0][n%2] ^ `TERM(n);
    end
  end
endmodule

`LIBRARY(lib_proven, PROVEN)
`LIBRARY(lib_other_bit, OTHER_BIT)
`LIBRARY(lib_other_variable, OTHER_VARIABLE)
`LIBRARY(lib_wider, WIDER)
`LIBRARY(lib_modulus, MODULUS)
`LIBRARY(lib_offset, OFFSET)
`LIBRARY(lib_read_early, READ_EARLY)
`LIBRARY(lib_written_late, WRITTEN_LATE)
`LIBRARY(lib_counter, COUNTER)
`ifdef T_SELF
`LIBRARY(lib_no_constant, NO_CONSTANT)
`LIBRARY(lib_one_bit, ONE_BIT)
`LIBRARY(lib_condition, CONDITION)
`LIBRARY(lib_whole, WHOLE)
`LIBRARY(lib_old_value, OLD_VALUE)
`LIBRARY(lib_old_shifted, OLD_SHIFTED)
`endif

module t (
    input clk
);

  int cycle = 0;
  logic [199:0] left = {25{8'h2b}};
  logic [199:0] right = {25{8'h6c}};
  logic [2:0] tag = 3'd2;

  // Each library, and the same logic in this module
  wire [5:0] sums[COUNTER:PROVEN];
  wire [5:0] direct[COUNTER:PROVEN];
  real levels[COUNTER:PROVEN];
  // verilog_format: off
  `define BESIDE(name, kind) \
    name u_``name (.sum(sums[kind]), .level(levels[kind]), .*); \
    folder #(kind) d_``name (.sum(direct[kind]), .*);
  `BESIDE(lib_proven, PROVEN)
  `BESIDE(lib_other_bit, OTHER_BIT)
  `BESIDE(lib_other_variable, OTHER_VARIABLE)
  `BESIDE(lib_wider, WIDER)
  `BESIDE(lib_modulus, MODULUS)
  `BESIDE(lib_offset, OFFSET)
  `BESIDE(lib_read_early, READ_EARLY)
  `BESIDE(lib_written_late, WRITTEN_LATE)
  `BESIDE(lib_counter, COUNTER)
  // verilog_format: on
`ifdef T_SELF
  // Only compiled, as they need not agree
  wire [5:0] kept[6];
  real kept_level[6];
  lib_no_constant k0 (.sum(kept[0]), .level(kept_level[0]), .*);
  lib_one_bit k1 (.sum(kept[1]), .level(kept_level[1]), .*);
  lib_condition k2 (.sum(kept[2]), .level(kept_level[2]), .*);
  lib_whole k3 (.sum(kept[3]), .level(kept_level[3]), .*);
  lib_old_value k4 (.sum(kept[4]), .level(kept_level[4]), .*);
  lib_old_shifted k5 (.sum(kept[5]), .level(kept_level[5]), .*);
`endif

  // The proven one by the parity of the terms of the even and of the odd steps
  function automatic logic [5:0] expected();
    int even = 0;
    int odd = 0;
    for (int n = 0; n < 100; n += 2) begin
      if (left[2*n+:2] == right[2*n+:2]) ++even;
      if (left[2*n+2+:2] == right[2*n+2+:2]) ++odd;
      if (tag[1]) even += int'(right[n]);
      if (tag[1]) odd += int'(right[n+1]);
    end
    return {tag, right[0], odd % 2 == 0, even % 2 == 1};
  endfunction

  always @(posedge clk) begin
    cycle <= cycle + 1;
    // One input in turn, or none
    case (cycle % 5)
      0: left <= {left[176:0], left[199:177]} ^ 200'(cycle * 1234567);
      1: right <= {right[170:0], right[199:171]} + 200'(cycle * 7654321);
      3: tag <= tag + 3'd3;
      default: ;
    endcase
    foreach (sums[k]) begin
      `checkh(sums[k], direct[k]);
      `checkh($rtoi(levels[k] * 4.0), int'(direct[k]));
    end
    `checkh(sums[PROVEN], expected());
    if (cycle == 95) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

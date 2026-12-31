// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// randcase in combinational logic
module t;
  logic [7:0] in = 8'h1;
  int weight = 0;

  logic [7:0] constant;
  always_comb begin
    constant = 8'h0;
    randcase
      0: constant = 8'hff;  // Never
      1: constant = in;
    endcase
  end

  logic [7:0] variable;
  always @* begin
    variable = 8'h0;
    randcase
      weight: variable = in + 8'h1;
      7 - weight: variable = in + 8'h2;
    endcase
  end

  // Split from the write of what the condition reads
  // verilator lint_off UNOPTFLAT
  int queue[$];
  int is_empty = 1;
  logic [2:0] index = 3'h0;
  logic [6:0] array[5];
  // verilator lint_off ALWCOMBORDER
  // verilator lint_off MULTIDRIVEN
  // verilator lint_off SELRANGE
  always_comb begin
    if (is_empty != 0)
      randcase
        0: ;
        is_empty: array[index][65535] = queue.size() == 1;  // Out of range
      endcase
    is_empty = int'(queue.size() == 0);
  end
  // verilator lint_on SELRANGE
  // verilator lint_on MULTIDRIVEN
  // verilator lint_on ALWCOMBORDER
  // verilator lint_on UNOPTFLAT

  int counts[2];

  initial begin
    for (int i = 0; i < 100; ++i) begin
      in = 8'(i);
      weight = 0;
      #1;
      `checkd(constant, 8'(i));
      `checkd(variable, 8'(i) + 8'h2);
      weight = 7;
      #1;
      `checkd(variable, 8'(i) + 8'h1);
      weight = 3;
      #1;
      if (variable == 8'(i) + 8'h1) ++counts[0];
      if (variable == 8'(i) + 8'h2) ++counts[1];
    end
    `checkd(is_empty, 1);
    queue.push_back(1);
    #1;
    `checkd(is_empty, 0);
    `checkd(counts[0] + counts[1], 100);
    `checkd(counts[0] > 10, 1'b1);
    `checkd(counts[1] > 10, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

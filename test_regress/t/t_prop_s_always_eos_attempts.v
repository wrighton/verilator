// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A strong always pending at $finish after an antecedent of several matches an attempt fails
// once for each attempt pending (IEEE 1800-2023 16.12.11, 16.14.1): of 'eos_range' the attempts
// of the ticks 6, 8 and 9, and of 'eos_empty', of an empty match of its repetition, those of
// the ticks 6 to 10

module t (
    input clk
);

  int cyc = 0;
  bit b = 0;
  bit c = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    b <= (cyc % 3 != 0);
    c <= (cyc >= 7);
    if (cyc == 10) begin
      $display("*-* All Finished *-*");
      $finish;
    end
  end

  eos_range: assert property (@(posedge clk) (b ##[1:2] c) |-> s_always[1: 5] 1'b1)
  else $display("EOS_RANGE");
  eos_empty: assert property (@(posedge clk) (b [* 0: 1] ##[1:2] c) |-> s_always[1: 5] 1'b1)
  else $display("EOS_EMPTY");

endmodule

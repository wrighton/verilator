// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The subroutine calls of a sequence match item of a cover sequence run on each match of its
// sequence (IEEE 1800-2023 16.11, 16.14.3), also of a match item that is a condition alone, as
// '(1, f())', after a cycle delay and a ranged one, of one attempt and of two
module t (
    input clk
);
  int cyc = 0;
  int calls[6];
  function automatic void f(int k);
    ++calls[k];
  endfunction
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 12) begin
      `checkd(calls[0], 2);
      `checkd(calls[1], 1);
      `checkd(calls[2], 1);
      `checkd(calls[3], 1);
      `checkd(calls[4], 2);
      `checkd(calls[5], 2);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  /* verilator lint_off SIDEEFFECT */
  cover sequence (@(posedge clk) cyc == 1 ##[1:2] (1, f(0)));
  cover sequence (@(posedge clk) cyc == 1 ##1 (1, f(1)));
  cover sequence (@(posedge clk) cyc == 1 ##2 (cyc == 3, f(2)));
  cover sequence (@(posedge clk) cyc == 1 ##1 (cyc == 2, f(3)));
  cover sequence (@(posedge clk) (cyc == 1 || cyc == 4) ##2 (1, f(4)));
  cover sequence (@(posedge clk) cyc == 1 ##[1:2] (cyc >= 2, f(5)));
  /* verilator lint_on SIDEEFFECT */
endmodule

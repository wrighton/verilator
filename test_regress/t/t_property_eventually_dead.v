// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An s_eventually whose outcome the property does not depend on: under a property if of 0, which
// passes each attempt vacuously (IEEE 1800-2023 16.12.14), and in an 'and' with a constant 0
// under a 'not', which passes each attempt on its first tick. Not checked: an accept_on of 1 over
// it, whose pass action runs more than once for each attempt.
module t (
    input clk
);
  int cyc = 0;
  logic b = 0, r = 0;
  int ticks = 0;
  int passes[2];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    ++ticks;
  end
  assert property (@(posedge clk) if (1'b0) sync_reject_on (r) (s_eventually b))++passes[0];
  else `stop;
  assert property (@(posedge clk) not ((s_eventually b) and 1'b0))++passes[1];
  else `stop;
  always @(negedge clk) begin
    if (cyc == 10) begin
      `checkd(passes[0], ticks);
      `checkd(passes[1], ticks);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

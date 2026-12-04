// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Many attempts of s_until in flight, decided on one tick (IEEE 1800-2023 16.12.12)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  localparam int N = 32768;
  bit clk = 0;
  bit q = 0;
  int passes = 0;

  // The attempts of every tick stay in flight until the right operand holds, on the last tick,
  // which decides them together
  assert property (@(posedge clk) 1 s_until q) passes += 1;

  initial begin
    repeat (N) begin
      #1 clk = 1;
      #1 clk = 0;
    end
    q = 1;
    #1 clk = 1;
    #1;
    `checkd(passes, N + 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

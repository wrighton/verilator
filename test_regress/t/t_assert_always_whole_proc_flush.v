// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A procedural assertion of a whole property 'always a' starts an attempt on a tick from the
// last time its procedure reaches it in the time step, as each resumption of the procedure
// flushes the instances it queued (IEEE 1800-2023 16.14.6.2, 16.12.11): with the procedure
// triggered twice on a tick, the attempt of the first does not fail, nor is counted, also with
// the second not reaching the assertion.
module t;
  logic clk = 0;
  logic a0 = 1;
  logic a1 = 1;
  logic a2 = 1;
  logic en = 1;
  int fails[3];

  always @(posedge clk) assert property (always a0) else ++fails[0];
  always @(posedge clk) if (en) assert property (always a1) else ++fails[1];
  always @(posedge clk) assert property (always a2) else ++fails[2];

  initial begin
    #5 clk = 1;
    #5 clk = 0;
    a0 = 0;
    a1 = 0;
    // The procedures triggered twice in one time step, the second time with en low
    #5 clk = 1;
    #0 en = 0;
    clk = 0;
    #0 clk = 1;
    #5 clk = 0;
    a0 = 1;
    a1 = 1;
    a2 = 0;
    en = 1;
    #5 clk = 1;
    #5 clk = 0;
    a2 = 1;
    #5;
    // The attempt in flight and the one of the time step
    `checkd(fails[0], 2);
    // The attempt in flight only, the one of the first trigger flushed by the second
    `checkd(fails[1], 1);
    // The two in flight, then the one of the tick
    `checkd(fails[2], 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

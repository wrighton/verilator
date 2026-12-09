// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A process makes a rising edge of a clock, enables the condition of a process on that edge,
// and then awaits a falling edge: a process on that edge without a condition sees it, and that
// process does not see the edge made while its condition was false, also with other processes
// on edges of the clock. Processes with conditions see later edges, and an edge made while
// their condition is true when the edges of the clock are all in one word.

module t;
  bit clk = 0;
  bit allow = 0;
  bit never = 0;
  bit gen_clk = 0;
  bit q_neg = 0;
  bit dummy = 0;
  int hits = 0;
  bit plain = 0;
  int hits_never = 0;
  bit allow_early = 0;
  int hits_early = 0;
  int hits_early_first;
  always @(negedge clk) begin
    gen_clk = ~gen_clk;
    if (gen_clk) q_neg <= ~q_neg;
  end
  always @(posedge gen_clk) dummy <= ~dummy;
  always @(posedge clk iff allow) hits <= hits + 1;
  always @(posedge clk) plain <= 1'b1;
  always @(posedge clk iff never) hits_never <= hits_never + 1;
  always @(posedge clk iff allow_early) hits_early <= hits_early + 1;
  initial allow_early = 1'b1;
  initial begin
    #1;
    clk = 1'b1;
    allow = 1'b1;
    @(negedge clk);
  end
  bit clk2 = 0;
  bit allow2 = 0;
  int hits2 = 0;
  always @(posedge clk2 iff allow2) hits2 = hits2 + 1;
  initial allow2 = 1'b1;
  initial begin
    #1;
    clk2 = 1'b1;
    @(negedge clk2);
  end

  initial begin
    #3;
    `checkd(plain, 1);
    `checkd(hits, 0);
    `checkd(hits2, 1);
    hits_early_first = hits_early;
    clk = 1'b0;
    #2 clk = 1'b1;
    #2;
    `checkd(hits, 1);
    `checkd(hits_never, 0);
    `checkd(hits_early, hits_early_first + 1);
    `checkd(q_neg, 1);
    `checkd(dummy, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

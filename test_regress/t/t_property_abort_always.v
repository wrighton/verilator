// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An abort over an implication of a sequence antecedent into an always ends each attempt in
// flight, accepting or rejecting it, and an attempt otherwise passes vacuously, running its
// action once (IEEE 1800-2023 16.12.7, 16.12.14, 16.14.1)

module t;
  logic clk = 0;
  bit a = 0;
  bit b = 0;
  bit e = 1;

  // verilator lint_off ASYNCABORT
  int vpasses = 0, vfails = 0;
  assert property (@(posedge clk) accept_on (b) (a [* 2] |-> (always e))) begin
    ++vpasses;
  end
  else begin
    ++vfails;
  end
  int rpasses = 0, rfails = 0;
  assert property (@(posedge clk) reject_on (b) (a [* 2] |-> (always e))) begin
    ++rpasses;
  end
  else begin
    ++rfails;
  end
  int dpasses = 0, dfails = 0;
  bit d = 0;
  assert property (@(posedge clk) disable iff (d) reject_on (b) (a [* 2] |-> (always e))) begin
    ++dpasses;
  end
  else begin
    ++dfails;
  end
  // verilator lint_on ASYNCABORT
  // A weak always pending at the end of simulation does not fail there (16.12.11): its default
  // fail action would end the simulation with an error
  bit never = 0;
  assert property (@(posedge clk) sync_reject_on (never) (a [* 2] |-> (always e)));
  int spasses = 0, sfails = 0;
  assert property (@(posedge clk) sync_accept_on (b) (a [* 2] |-> (always e))) begin
    ++spasses;
  end
  else begin
    ++sfails;
  end

  initial begin
    // The antecedent does not match: each attempt passes vacuously
    #5 clk = 1;
    #1;
    `checkd(vpasses, 1);
    `checkd(rpasses, 1);
    `checkd(spasses, 1);
    clk = 0;
    a = 1;
    #4;
    // The attempts of the next ticks, two of them in the always and one in its antecedent, and
    // that of the tick of the abort, are accepted or rejected there together
    repeat (3) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    a = 0;
    b = 1;
    #5 clk = 1;
    #1;
    `checkd(spasses, 5);
    `checkd(sfails, 0);
    `checkd(vpasses, 5);
    `checkd(vfails, 0);
    `checkd(rpasses, 1);
    `checkd(rfails, 4);
    `checkd(dpasses, 1);
    `checkd(dfails, 4);
    // A kill between clock ticks ends the attempts in flight, not the one starting on the
    // next tick, which the abort then ends
    clk = 0;
    a = 1;
    b = 0;
    #4;
    repeat (2) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    $assertkill;
    $asserton;
    b = 1;
    #5 clk = 1;
    #1;
    `checkd(vpasses, 6);
    `checkd(spasses, 6);
    `checkd(rfails, 5);
    `checkd(dfails, 5);
    // So does a disable between clock ticks
    clk = 0;
    b = 0;
    #4;
    repeat (2) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    d = 1;
    #1 d = 0;
    b = 1;
    #4 clk = 1;
    #1;
    `checkd(rfails, 8);
    `checkd(dfails, 6);
    // An assertion turned off still ends the attempts in flight, starting none (20.11)
    clk = 0;
    b = 0;
    #4;
    repeat (2) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    $assertoff;
    b = 1;
    #5 clk = 1;
    #1;
    `checkd(rfails, 10);
    `checkd(dfails, 8);
    clk = 0;
    b = 0;
    a = 1;
    $asserton;
    #4;
    repeat (2) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

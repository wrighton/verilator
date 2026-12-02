// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on


// Two operands of a property 'or' that say the same in two ways. The states they go through
// together are more than are told apart for an attempt, until those that are equal in their effect
// are merged

module t;
  localparam int RANGE = 11;  // From 9 on they are too many before merging
  localparam int LAST = 400;

  bit clk = 0;
  always #5 clk = ~clk;

  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  wire a = (cyc * cyc) % 11 == 5;
  wire b = cyc % 5 == 3;
  wire [2:0] c = 3'(cyc / 5);  // Compared in the consequent

  int passes = 0;
  int fails = 0;
  assert property (@(posedge clk)
                   (##[1:RANGE] a |=> b [-> 1] ##0 c != 2) or
                   (##[1:RANGE] a |-> ##1 b [-> 1] ##0 c != 2))
    ++passes;
  else ++fails;

  // Each attempt that is not decided, stepped once a tick. One bit tells if b is still
  // due
  typedef struct {
    int t;
    bit pend;
  } attempt_t;
  attempt_t attempts[$];
  int model_passes = 0;
  int model_fails = 0;
  always @(posedge clk) begin
    automatic attempt_t left[$];
    attempts.push_back('{0, 1'b0});
    foreach (attempts[i]) begin
      automatic attempt_t now = attempts[i];
      if (now.pend && b && c == 2) begin
        ++model_fails;
        continue;
      end
      if (b) now.pend = 1'b0;
      if (now.t > 0 && now.t <= RANGE && a) now.pend = 1'b1;  // From the next tick on
      if (now.t >= RANGE && !now.pend) begin
        ++model_passes;
        continue;
      end
      ++now.t;
      left.push_back(now);
    end
    attempts = left;
  end

  always @(negedge clk) begin
    if (cyc == LAST) begin
      `checkd(passes, model_passes);
      `checkd(fails, model_fails);
      // What the model counts of these inputs
      `checkd(model_passes, 306);
      `checkd(model_fails, 83);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

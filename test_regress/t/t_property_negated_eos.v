// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An $assertkill after the last tick ends the attempts in flight
module sub (
    input clk,
    input a,
    input b,
    input done
);
  assert property (@(posedge clk) not (a |-> ##1 b))
  else if (done) $display("EOS_KILL_BAD");
endmodule

// The fail action is on or off as of each attempt's start (IEEE 1800-2023 20.11)
module ctl #(
    parameter string TAG = ""
) (
    input clk,
    input done
);
  assert property (@(posedge clk) not (1'b1 |-> ##3 1'b1))
  else if (done) $display(TAG);
endmodule

// A negation of a weak property still pending at the end of simulation fails there, once for
// each attempt, as its operand holds (IEEE 1800-2023 16.12.3, F.5.3); a negation of a sequence
// passes there by the fork's end-of-simulation exception for it, and so does a negation whose
// operand fails there, as of a followed-by (IEEE 1800-2023 16.12.9). Only failures at the end
// are shown.

module t;
  logic clk = 0;
  int cyc = 0;
  bit done = 0;
  always @(posedge clk) cyc <= cyc + 1;
  // The last tick is 5; a holds on ticks 4 and 5, b on 5
  wire a = cyc >= 4;
  wire b = cyc == 5;
  wire c = 0;
  // Asserted after the last tick, before the end
  bit late = 0;

  // Fail at the end for each attempt pending there
  assert property (@(posedge clk) not (a |-> ##1 b))
  else if (done) $display("EOS_IMP_1");
  assert property (@(posedge clk) not (a |-> ##2 b))
  else if (done) $display("EOS_IMP_2");
  // Not of an attempt that has passed before the end
  assert property (@(posedge clk) not (a |-> ##[1:3] b))
  else if (done) $display("EOS_IMP_RANGE");
  assert property (@(posedge clk) not (nexttime a))
  else if (done) $display("EOS_NEXTTIME");
  assert property (@(posedge clk) not (if (a) (b ##1 c)))
  else if (done) $display("EOS_IF");
  assert property (@(posedge clk) not (a |-> not (b ##1 c)))
  else if (done) $display("EOS_IMP_NOT_SEQ");
  assert property (@(posedge clk) not (a |-> not ((b ##1 c) or(b ##2 c))))
  else if (done) $display("EOS_IMP_NOT_SEQ_OR");
  assert property (@(posedge clk) not (not ((b ##1 c) or(b ##2 c))))
  else if (done) $display("EOS_NOT_NOT_SEQ_OR");
  assert property (@(posedge clk) not ((a ##1 b) or(a |-> ##1 b)))
  else if (done) $display("EOS_PROPERTY_OR");
  assert property (@(posedge clk) not (a |-> sync_accept_on (c) (b ##1 c)))
  else if (done) $display("EOS_ACCEPT");
  // Not of an attempt whose operand failed on the last tick
  assert property (@(posedge clk) not ((a |-> ##1 c) and(a |-> ##3 1'b1)))
  else if (done) $display("EOS_AND_FAILED");
  assert property (@(posedge clk) a |-> not (always[0: 2] !c))
  else if (done) $display("EOS_IMP_NOT_ALWAYS");

  // Pass at the end
  assert property (@(posedge clk) not (a ##1 b))
  else if (done) $display("EOS_SEQ_BAD");
  assert property (@(posedge clk) not (a ##[1:2] b))
  else if (done) $display("EOS_SEQ_RANGE_BAD");
  assert property (@(posedge clk) not (s_nexttime a))
  else if (done) $display("EOS_S_NEXTTIME_BAD");
  assert property (@(posedge clk) not (a #=# not (b ##1 c)))
  else if (done) $display("EOS_FOLLOWED_NOT_BAD");
  assert property (@(posedge clk) not (a #=# (b |-> not (a |-> ##1 c))))
  else if (done) $display("EOS_FOLLOWED_IMP_BAD");
  assert property (@(posedge clk) not (a |-> not (b |-> ##1 c)))
  else if (done) $display("EOS_NOT_PROPERTY_BAD");
  // Attempts a reject_on rejects after the last tick, or a disable ends, are not pending
  // The abort is meant to be asynchronous
  // verilator lint_off ASYNCABORT
  assert property (@(posedge clk) not (reject_on (late) (a |-> ##1 b)))
  else if (done) $display("EOS_REJECT_BAD");
  // verilator lint_on ASYNCABORT
  assert property (@(posedge clk) disable iff (late) not (a |-> ##1 b))
  else if (done) $display("EOS_DISABLE_BAD");

  // Not an attempt not started, as of an $assertoff
  ctl #(.TAG("EOS_OFF_BAD")) u_off (.*);
  // Nothing at the end of a cover
  cover property (@(posedge clk) not (a |-> ##1 b));

  sub u_sub (.*);
  ctl #(.TAG("EOS_FAILOFF_LATE")) u_failoff_late (.*);
  ctl #(.TAG("EOS_FAILON_LATE_BAD")) u_failon_late (.*);

  initial begin
    $assertfailoff(0, u_failon_late);
    $assertoff(0, u_off);
    repeat (6) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    late = 1;
    $assertkill(0, u_sub);
    $assertfailoff(0, u_failoff_late);
    $assertfailon(0, u_failon_late);
    #1 done = 1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

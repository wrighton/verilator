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

// A constant output, and an input of a constant connection, whose values are known
module tie (
    output wire o
);
  assign o = 1'b0;
endmodule
module tied (
    input clk,
    input a,
    input i,
    input done
);
  assert property (@(posedge clk) not (a |-> ##1 i))
  else if (done) $display("EOS_TIED_PORT_BAD");
endmodule

// A negation of a weak property still pending at the end of simulation fails there, once for
// each attempt, as its operand holds (IEEE 1800-2023 16.12.3, F.5.3); a negation whose operand
// fails there, as of a negation or a followed-by (IEEE 1800-2023 16.12.9), passes. Only failures
// at the end are shown.

module t;
  logic clk = 0;
  int cyc = 0;
  bit done = 0;
  always @(posedge clk) cyc <= cyc + 1;
  // The last tick is 5; a holds on ticks 4 and 5, b on 5
  wire a = cyc >= 4;
  wire b = cyc == 5;
  // Varying, but 0 in the simulation, unlike a constant
  wire c = cyc > 1000;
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
  assert property (@(posedge clk) not ((a ##1 b) or(a |-> ##1 b)))
  else if (done) $display("EOS_PROPERTY_OR");
  assert property (@(posedge clk) not (a |-> sync_accept_on (c) (b ##1 c)))
  else if (done) $display("EOS_ACCEPT");
  // Of the operands of 'and' and 'or' pending at the end, as of the attempts of the last ticks,
  // and not of an attempt of an 'or' an operand of which passed on the last tick
  assert property (@(posedge clk) not ((1'b1 |-> ##3 1'b1) and(1'b1 |-> ##2 1'b1)))
  else if (done) $display("EOS_AND");
  assert property (@(posedge clk) not ((1'b1 |-> ##3 1'b1) or(1'b1 |-> ##2 1'b1)))
  else if (done) $display("EOS_OR");
  // Not of an attempt whose operand failed on the last tick
  assert property (@(posedge clk) not ((a |-> ##1 c) and(a |-> ##3 1'b1)))
  else if (done) $display("EOS_AND_FAILED");
  assert property (@(posedge clk) a |-> not (always[0: 2] !c))
  else if (done) $display("EOS_IMP_NOT_ALWAYS");

  // Pass at the end
  assert property (@(posedge clk) not (a |-> not (b ##1 c)))
  else if (done) $display("EOS_IMP_NOT_SEQ_BAD");
  assert property (@(posedge clk) not (a |-> not ((b ##1 c) or(b ##2 c))))
  else if (done) $display("EOS_IMP_NOT_SEQ_OR_BAD");
  assert property (@(posedge clk) not (not ((b ##1 c) or(b ##2 c))))
  else if (done) $display("EOS_NOT_NOT_SEQ_OR_BAD");
  assert property (@(posedge clk) not (s_nexttime a))
  else if (done) $display("EOS_S_NEXTTIME_BAD");
  assert property (@(posedge clk) not (a #=# not (b ##1 c)))
  else if (done) $display("EOS_FOLLOWED_NOT_BAD");
  assert property (@(posedge clk) not (a #=# (b |-> not (a |-> ##1 c))))
  else if (done) $display("EOS_FOLLOWED_IMP_BAD");
  assert property (@(posedge clk) not (a |-> not (b |-> ##1 c)))
  else if (done) $display("EOS_NOT_PROPERTY_BAD");
  // Nor of one whose operand can no longer match (16.12.3), as of a consequent no values satisfy
  assert property (@(posedge clk) not (a |-> ##1 (b && !b)))
  else if (done) $display("EOS_CONTRADICTION_BAD");
  assert property (@(posedge clk) not (a |-> ##1 1'b0))
  else if (done) $display("EOS_FALSE_BAD");
  localparam bit P0 = 0;
  wire w0 = 1'b0;
  wire wp = P0;
  wire we = P0 | (P0 & 1'b1);
  const bit k0 = 0;
  logic lc;
  assign lc = 1'b0;
  wire wt;
  tie u_tie (.o(wt));
  tied u_tied (
      .clk(clk),
      .a(a),
      .i(1'b0),
      .done(done)
  );
  // Also of an instance with a variable, as the module is the same
  tied u_tied_var (
      .clk(clk),
      .a(a),
      .i(b),
      .done(done)
  );
  assert property (@(posedge clk) not (a |-> ##1 wp))
  else if (done) $display("EOS_PARAM_NET_BAD");
  assert property (@(posedge clk) not (a |-> ##1 we))
  else if (done) $display("EOS_CONST_EXPR_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k0))
  else if (done) $display("EOS_CONST_VAR_BAD");
  assert property (@(posedge clk) not (a |-> ##1 lc))
  else if (done) $display("EOS_CONST_ASSIGN_BAD");
  assert property (@(posedge clk) not (a |-> ##1 wt))
  else if (done) $display("EOS_TIE_OUTPUT_BAD");
  // Not of a condition other than a conjunction of literals, which may never match
  int cnt = 0;
  assert property (@(posedge clk) not (a |-> ##1 (cnt == 1 && cnt == 2)))
  else if (done) $display("EOS_NONLITERAL_BAD");
  assert property (@(posedge clk) not (a |-> ##1 P0))
  else if (done) $display("EOS_PARAM_BAD");
  assert property (@(posedge clk) not (a |-> ##1 w0))
  else if (done) $display("EOS_CONST_WIRE_BAD");
  // The operands of the 'intersect' never match together, which is the point
  // verilator lint_off NEVERMATCH
  assert property (@(posedge clk) not (a |-> (b intersect !b [* 2])))
  else if (done) $display("EOS_INTERSECT_BAD");
  // verilator lint_on NEVERMATCH
  // Or of one whose operand the property does not decide yet, as of a 'within', which this does
  // not tell from one whose operand can still match
  assert property (@(posedge clk) not (a |-> ((b ##1 c) within (1'b1 [* 3]))))
  else if (done) $display("EOS_WITHIN_BAD");
  // Attempts a disable ends after the last tick are not pending, also of a disable reading a
  // sampled value
  assert property (@(posedge clk) disable iff (late) not (a |-> ##1 b))
  else if (done) $display("EOS_DISABLE_BAD");
  assert property (@(posedge clk) disable iff (late || $sampled(c)) not (a |-> ##1 b))
  else if (done) $display("EOS_DISABLE_SAMPLED_BAD");
  function automatic bit is_late();
    return late;
  endfunction
  assert property (@(posedge clk) disable iff ($sampled(late)) not (a |-> ##1 b))
  else if (done) $display("EOS_DISABLE_SAMPLED_ROOT_BAD");
  assert property (@(posedge clk) disable iff (($sampled(late))) not (a |-> ##1 b))
  else if (done) $display("EOS_DISABLE_SAMPLED_PAREN_BAD");
  assert property (@(posedge clk) disable iff ($sampled(late || $sampled(c))) not (a |-> ##1 b))
  else if (done) $display("EOS_DISABLE_SAMPLED_NESTED_BAD");
  assert property (@(posedge clk) disable iff ($sampled(is_late())) not (a |-> ##1 b))
  else if (done) $display("EOS_DISABLE_SAMPLED_FUNC_BAD");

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

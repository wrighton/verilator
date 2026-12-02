// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A subroutine call of a sequence match item after a ranged cycle delay runs where a thread of
// the delay reaches it (IEEE 1800-2023 16.11), not on each tick its condition holds:
// of one end point, also on the tick its thread leaves the delay, and at every end point, also
// after the first, which completes the attempt, until a disable or an abort ends the thread,
// also on the tick it reaches the call, and after a repetition range, until the repetition's
// operand fails. The threads of several attempts reaching it on one tick merge, so run it once.
module t (
    input clk
);
  int cyc = 0;
  int calls[17];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 16) begin
      `checkd(calls[0], 1);
      `checkd(calls[1], 1);
      `checkd(calls[2], 1);
      `checkd(calls[3], 1);
      `checkd(calls[4], 1);
      `checkd(calls[5], 2);
      `checkd(calls[6], 3);
      `checkd(calls[7], 1);
      `checkd(calls[8], 1);
      `checkd(calls[9], 2);
      `checkd(calls[10], 1);
      `checkd(calls[11], 2);
      `checkd(calls[12], 1);
      `checkd(calls[13], 5);
      `checkd(calls[14], 0);
      `checkd(calls[15], 0);
      `checkd(calls[16], 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  function automatic void call(int i);
    ++calls[i];
  endfunction
  /* verilator lint_off SIDEEFFECT */
  assert property (@(posedge clk) cyc == 1 |-> ##[1:3] (cyc % 4 == 3, call(0)));
  assert property (@(posedge clk) cyc == 5 |-> ##[0:3] (cyc % 4 == 2, call(1)));
  assert property (@(posedge clk) cyc == 1 |-> ##1 (1, call(2)));
  assert property (@(posedge clk) cyc == 1 |=> (1, call(3)));
  assert property (@(posedge clk) cyc == 1 |-> ##[1:2] (cyc % 4 == 3, call(4)));
  assert property (@(posedge clk) cyc == 1 |-> ##[1:2] (1, call(5)));
  assert property (@(posedge clk) (cyc == 1 || cyc == 2) |-> ##[1:2] (1, call(6)));
  assert property (@(posedge clk) disable iff (cyc == 3) cyc == 1 |-> ##[1:3] (1, call(7)));
  assert property (@(posedge clk) cyc == 1 |-> sync_reject_on (cyc == 3) ##[1:3] (1, call(8)));
  cover property (@(posedge clk) cyc == 1 |-> ##[1:2] (1, call(9)));
  assert property (@(posedge clk) cyc == 1 |-> sync_accept_on (cyc == 3) ##[1:3] (1, call(10)));
  assert property (@(posedge clk) cyc == 1 |-> sync_reject_on (cyc == 4) ##[1:3] (1, call(11)));
  assert property (@(posedge clk)
      (cyc == 1 || cyc == 2) |-> sync_reject_on (cyc == 3) ##[1:2] (1, call(12)))
  else;
  // After a repetition range, whose threads end where the repetition's operand fails
  assert property (@(posedge clk)
      (cyc >= 4 && cyc < 14 && !cyc[0]) |-> !cyc[0] [*1:2] ##1 (1, call(13)));
  // Of a thread reaching it on the tick an abort ends it, also on the start of the attempt
  assert property (@(posedge clk) cyc == 3 |-> sync_reject_on (cyc == 4) ##[1:4] (1, call(14)))
  else;
  assert property (@(posedge clk) cyc == 3 |-> sync_accept_on (cyc == 4) ##[1:4] (1, call(15)));
  assert property (@(posedge clk) cyc == 3 |-> sync_reject_on (cyc == 3) ##[0:2] (1, call(16)))
  else;
  /* verilator lint_on SIDEEFFECT */
endmodule

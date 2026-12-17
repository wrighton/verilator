// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An attempt of a strong followed-by waiting at the end of simulation for its consequent fails
// there only if the assertion controls admitted it (IEEE 1800-2023 16.12.9, 20.11): not after an
// $assertoff, an $assertkill or a runtime control turning assertions off between the last two
// ticks, also scoped, also turned on again after the last tick; nor after an $assertkill after
// the last tick, which ends it; but of one admitted on the tick before the last, of a sequence
// antecedent ending on the last, as of an $asserton a process of the edge of that tick calls
// after a '#0', also with an $assertoff since. Each line counts as an
// instance's failure at the end.

module pend #(
    parameter string TAG = ""
) (
    input clk,
    input bit a
);
  assert property (@(posedge clk) a |-> s_nexttime 1'b1)
  else $display("%s", TAG);
endmodule

module pend_seq #(
    parameter string TAG = ""
) (
    input clk,
    input bit a
);
  assert property (@(posedge clk) a ##1 a |-> s_nexttime 1'b1)
  else $display("%s", TAG);
endmodule

module t;
  logic clk = 0;
  bit a = 0;
  int ct = 4;

  pend #(.TAG("EOS_ON")) u_on (.*);
  pend #(.TAG("EOS_OFF_BAD")) u_off (.*);
  pend #(.TAG("EOS_KILL_BAD")) u_kill (.*);
  pend #(.TAG("EOS_CTL_BAD")) u_ctl (.*);
  pend #(.TAG("EOS_OFF_ON_BAD")) u_offon (.*);
  pend #(.TAG("EOS_KILL_AFTER_BAD")) u_killafter (.*);
  bit one = 1;
  pend_seq #(.TAG("EOS_SEQ_OFF")) u_seqoff (
      .clk(clk),
      .a(one)
  );
  initial begin
    $assertoff(0, u_seqoff);
    @(posedge clk);
    #0 $asserton(0, u_seqoff);
  end

  initial begin
    #5 clk = 1;
    #5 clk = 0;
    a = 1;
    #2 $assertoff(0, u_off);
    $assertkill(0, u_kill);
    $assertcontrol(ct, 15, 7, 0, u_ctl);
    $assertoff(0, u_offon);
    $assertoff(0, u_seqoff);
    #3 clk = 1;
    #5 clk = 0;
    $asserton(0, u_offon);
    $assertkill(0, u_killafter);
    $asserton(0, u_killafter);
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

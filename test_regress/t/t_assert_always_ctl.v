// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  localparam bit I = 1'b1;
  int cyc = 0;
  logic a_dip = 1'b1;

  // An attempt starting on the tick of 7, where the attempt of 3 fails, passes vacuously
  int impl_passes = 0;
  int impl_fails = 0;
  assert property (@(posedge clk) cyc == 3 |-> always [0:$] a_dip) ++impl_passes;
  else ++impl_fails;
  // An abort accepting at the start of an attempt passes it vacuously, one rejecting fails it
  int accept_passes = 0;
  int accept_fails = 0;
  int accept_hits = 0;
  int sync_passes = 0;
  int next_passes = 0;
  int always_passes = 0;
  int sync_always_passes = 0;
  int reject_passes = 0;
  int reject_fails = 0;
  assert property (@(posedge clk) cyc == 3 |-> accept_on (1'b1) always [0:$] a_dip)
    ++accept_passes;
  else ++accept_fails;
  cover property (@(posedge clk) cyc == 3 |-> accept_on (1'b1) always [0:$] a_dip)
    ++accept_hits;
  assert property (@(posedge clk) cyc == 3 |-> sync_accept_on (I) always [0:$] a_dip)
    ++sync_passes;
  assert property (@(posedge clk) cyc == 3 |=> accept_on (1'b1) always [0:$] a_dip)
    ++next_passes;
  assert property (@(posedge clk) 1'b1 |-> accept_on (1'b1) always [0:$] a_dip)
    ++always_passes;
  assert property (@(posedge clk) cyc >= 0 |-> sync_accept_on (I) always [0:$] a_dip)
    ++sync_always_passes;
  assert property (@(posedge clk) cyc == 3 |-> reject_on (I) always [0:$] a_dip) ++reject_passes;
  else ++reject_fails;
  // An abort on a condition never holding, as its operand
  int never_fails = 0;
  assert property (@(posedge clk) cyc == 3 |-> accept_on (1'b0) always [0:$] a_dip)
  else ++never_fails;
  // An 'and' of an operand that never fails, of no pass action, as its other operand
  int and_fails = 0;
  assert property (@(posedge clk) (I |-> always [0:$] 1'b1) and (cyc == 3 |-> always [0:$] a_dip))
  else ++and_fails;
  // Of a branch a constant condition takes deciding an operator
  int cond_fails = 0;
  assert property (@(posedge clk) (I ? 1'b1 : a_dip) or always [0:$] a_dip)
  else ++cond_fails;
  // Of a constant function call deciding an operator
  function automatic int cf(int x);
    return x * 2;
  endfunction
  int func_fails = 0;
  assert property (@(posedge clk) (cf(2) == 4) or always [0:$] a_dip)
  else ++func_fails;
  // Of many parameters deciding an operator, each folded once
  int many_fails = 0;
  assert property (@(posedge clk) (
      I && I && I && I && I && I && I && I && I && I && I && I && I && I && I && I && I &&
      I && I && I && I && I && I && I && I && I && I && I && I && I && I && I && I && I &&
      I && I && I && I && I && I && I && I && I && I && I && I && I && I && I && I && I &&
      I && I && I && I && I && I && I && I && I && I && I && I && I) or always [0:$] a_dip)
  else ++many_fails;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    a_dip <= cyc != 6;
    if (cyc == 19) begin
`ifdef T_VACUOUS_OFF
      `checkd(impl_passes, 0);
      `checkd(impl_fails, 1);
      `checkd(accept_passes, 0);
      `checkd(accept_hits, 0);
      `checkd(sync_passes, 0);
      `checkd(reject_passes, 0);
      `checkd(reject_fails, 1);
      `checkd(never_fails, 1);
      `checkd(and_fails, 1);
      `checkd(always_passes, 0);
      `checkd(sync_always_passes, 0);
`else
      // Vacuous on the ticks to 18 but 3
      `checkd(impl_passes, 18);
      `checkd(impl_fails, 0);
      // Also on 4, by the attempt of 3
      `checkd(next_passes, 19);
      `checkd(always_passes, 19);
      `checkd(sync_always_passes, 19);
      `checkd(reject_passes, 18);
      `checkd(reject_fails, 0);
      `checkd(never_fails, 0);
      `checkd(and_fails, 0);
`endif
      `checkd(accept_fails, 0);
      `checkd(func_fails, 0);
      `checkd(cond_fails, 0);
      `checkd(many_fails, 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  initial begin
`ifdef T_VACUOUS_OFF
    $assertvacuousoff;
`else
    $assertfailoff;
`endif
  end

endmodule

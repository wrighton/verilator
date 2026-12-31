// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Whether the pass action of an attempt runs is decided with it in the Observed region, before the
// action of any runs in the Reactive region (IEEE 1800-2023 4.4.2.5, 16.14.1), so pass control in
// one action does not stop those of other attempts ending on the tick (IEEE 1800-2023 20.11)
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit odd = 0;
  int nonvacuous[3];
  int vacuous[2];
  int all[2];

  // Fails on every tick
  a_ctl :
  assert property (@(posedge clk) 0)
  else begin
    if (cyc == 6) $assertpassoff;
    if (cyc == 16) $assertvacuousoff;
  end

  a_nonvacuous :
  assert property (@(posedge clk) cyc >= 0 |-> cyc >= 0) ++nonvacuous[0];
  a_vacuous :
  assert property (@(posedge clk) cyc < 0 |-> cyc < 0) ++vacuous[0];
  a_past :
  assert property (@(posedge clk) cyc >= 0 |-> $past(cyc) >= 0) ++nonvacuous[1];
  // Vacuous on even ticks
  a_mixed :
  assert property (@(posedge clk) odd |-> cyc >= 0) ++all[0];
  c_mixed :
  cover property (@(posedge clk) odd |-> cyc >= 0) ++all[1];
  a_next :
  assert property (@(posedge clk) cyc >= 0 |=> cyc >= 0) ++nonvacuous[2];
  if (1) begin : gen_block
    a_gen :
    assert property (@(posedge clk) cyc < 0 |=> cyc < 0) ++vacuous[1];
  end

  always @(negedge clk) begin
    ++cyc;
    odd = cyc[0];
    if (cyc == 10) $assertpasson;
    if (cyc == 20) begin
      // All pass on ticks 0 to 6, and 10 to 16; then nonvacuous ones on 17 to 19
      `checkd(nonvacuous[0], 17);
      `checkd(nonvacuous[1], 17);
      `checkd(nonvacuous[2], 16);  // From tick 1
      `checkd(vacuous[0], 14);
      `checkd(vacuous[1], 14);
      `checkd(all[0], 16);
      `checkd(all[1], 16);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

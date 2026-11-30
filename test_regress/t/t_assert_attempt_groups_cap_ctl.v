// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The attempts of a property in flight are in more states than kept apart, which a warning
// reports once; from then on they are not told apart, so their actions run by the action
// controls on the tick: none after an $assertpassoff

module t (
    input clk
);
  int cyc = 0;
  bit [31:0] lfsr = 32'h1;
  logic a = 0, c = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    lfsr <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
    a <= lfsr[0];
    c <= lfsr[5] & lfsr[9] & lfsr[13];
  end

  int passes = 0, fails = 0, tick_passes = 0, tick_fails = 0;
  int passes_before = 0, many_after = 0, passes_off = 0;
  assert property (@(posedge clk) c [= 1:60] |-> a [-> 1:30] ##1 c [-> 30]) begin
    ++passes;
    ++tick_passes;
  end
  else begin
    ++fails;
    ++tick_fails;
  end

  // The warning comes on cycle 530
  always @(negedge clk) begin
    if (cyc < 530) passes_before += tick_passes;
    else if (tick_passes > 1 || tick_fails > 1) ++many_after;
    if (cyc >= 1200) passes_off += tick_passes;
    tick_passes = 0;
    tick_fails = 0;
    if (cyc == 1200) $assertpassoff;
    if (cyc == 2000) begin
      `checkd(passes_before, 0);
      `checkd(many_after, 0);
      `checkd(passes_off, 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An attempt of s_until and s_until_with decides on a tick of its clock, by the values sampled
// there (IEEE 1800-2023 16.5.1, 16.12.12)

module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  wire h = cyc != 4;
  wire b = cyc == 7;
  int fails = 0, passes = 0, wfails = 0, wpasses = 0;
  int off_ticks = 0;  // Decisions off the tick each attempt decides on

  assert property (@(posedge clk) h s_until b) begin
    ++passes;
    if ($time != 75)++off_ticks;
  end
  else begin
    ++fails;
    if ($time != 45)++off_ticks;
  end
  assert property (@(posedge clk) h s_until_with b) begin
    ++wpasses;
    if ($time != 75)++off_ticks;
  end
  else begin
    ++wfails;
    if ($time != 45)++off_ticks;
  end

  // One still pending at a $finish off a tick decides by the values sampled on the last tick
  logic b2 = 0;
  initial #77 b2 = 1;
  assert property (@(posedge clk) 1'b1 s_until b2) $display("[%0t] pending passed", $time);
  else $display("[%0t] pending failed", $time);

  // So do those of another module, on its own clock
  sub u (
      .clk(clk),
      .h(h),
      .b(b)
  );

  initial begin
    // Ticks at 5, 15, ...; h is low on the tick at 45, b high on the tick at 75
    #80;
    // The attempts of the ticks at 5 to 45 fail on the tick at 45, those of 55 to 75 pass on
    // the tick at 75
    `checkd(fails, 5);
    `checkd(passes, 3);
    `checkd(off_ticks, 0);
    `checkd(wfails, 5);
    `checkd(wpasses, 3);
    `checkd(u.fails, 5);
    `checkd(u.passes, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module sub (
    input clk,
    input h,
    input b
);
  int fails = 0, passes = 0;
  assert property (@(posedge clk) h s_until b) begin
    ++passes;
  end
  else begin
    ++fails;
  end
endmodule

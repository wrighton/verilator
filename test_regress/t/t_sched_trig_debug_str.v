// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A string literal in a trigger expression must be escaped in the trigger debug dump
module t;
  logic clk = 0;
  logic rst_n = 1;
  logic a = 0;
  always #5 clk = ~clk;

  // The string literal in the trigger is what is tested
  // verilog_format: off
  property p_not;
    @(posedge clk) disable iff (!$test$plusargs("knob_on") || !rst_n) $rose(a) |-> a [*3];
  endproperty
  // verilog_format: on
  assert property (p_not);

  // A string literal in an event control
  string s = "xy";
  logic [1:0] pins = '0;
  int toggles = 0;
  always @(posedge clk) begin
    s <= "ab";
    pins <= pins + 2'd1;
  end
  always @(posedge (pins[0] && (s == "ab"))) toggles <= toggles + 1;

  // An escaped identifier with a quote in an event control
  logic \q"d = 0;
  int falls = 0;
  always @(posedge clk) \q"d <= ~\q"d ;
  always @(negedge \q"d ) falls <= falls + 1;

  initial begin
    repeat (2) @(negedge clk);
    rst_n = 0;
    repeat (2) @(negedge clk);
    rst_n = 1;
    repeat (4) @(negedge clk);
    `checkd(toggles, 4);
    `checkd(falls, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

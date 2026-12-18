// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The pass actions of attempts under action controls set from C++, which apply from the start of
// an attempt, not to one already executing, also across a kill

module t;
  import "DPI-C" context function void control(input int controlType);

  bit clk, a, b, e;
  int mode, passes, fails, expected;

  assert property (@(posedge clk) sync_accept_on (b) (a [* 2] |-> always e)) ++passes;
  else ++fails;

  initial begin
    if (!$value$plusargs("mode=%d", mode)) mode = 0;
    a = 1;
    e = 1;
    // Three attempts, all accepted on the third tick
    for (int tick = 0; tick < 3; ++tick) begin
      case ({mode, tick})
        {32'd0, 32'd0}: control(7);  // PassOff, then PassOn: the first attempt has none
        {32'd0, 32'd1}: control(6);
        {32'd1, 32'd2}: control(7);  // PassOff: the last attempt has none
        {32'd2, 32'd2}: control(11);  // VacuousOff: the last attempt has none
        {32'd3, 32'd2}: begin  // Kill, then On: only the last attempt is left
          control(5);
          #1 control(3);
        end
        {32'd4, 32'd0}: control(7);  // PassOff, then PassOn on the last tick
        {32'd4, 32'd2}: control(6);
        {32'd5, 32'd2}: control(5);  // Kill: no attempt is left
        default: ;
      endcase
      #1 b = tick == 2;
      #1 clk = 1;
      #1 clk = 0;
      #1;
    end
    case (mode)
      3, 4: expected = 1;
      5: expected = 0;
      default: expected = 2;
    endcase
    `checkd(passes, expected);
    `checkd(fails, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

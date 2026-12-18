// DESCRIPTION: Verilator: Verilog Test module
//
// The variable of the named action block of a labeled procedural concurrent assertion, by its
// full path, from outside and from inside the action block
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  localparam realtime PERIOD = 10ns;
  bit clk = 0;
  always #(PERIOD / 2) clk = ~clk;
  bit fire = 0;
  int got1, got2, got3;
  if (1) begin : g
    always @(posedge clk) begin : AB
      a1 :
      assert property (!fire)
      else begin : B
        int d;
        d = 9;
        got2 = g.AB.a1.B.d;
        got3 = B.d;
      end
    end
  end
  initial begin
    #(PERIOD * 1.2);
    fire = 1;
    #(PERIOD * 2);
    got1 = g.AB.a1.B.d;
    `checkd(got1, 9);
    `checkd(got2, 9);
    `checkd(got3, 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

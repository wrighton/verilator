// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Disables by a module name of a block in the instance above, from a module with one version for
// all instances (IEEE 1800-2023 23.8). With --no-assert, no code is made for the unique case.
module below (
    input bit clk
);
  always @(posedge clk) begin
    #0;
    disable above.b;
  end
endmodule

module above #(
    parameter int P = 0
) (
    input bit clk
);
  int n = 0;
  always @(posedge clk) begin : b
    unique case (1'b1)
      (n < 10): n = n + P;
      (n >= 10): n = 0;
    endcase
  end
  below u_below (.clk);
endmodule

module t;
  bit clk = 1'b0;
  for (genvar i = 1; i <= 2; ++i) begin : g_above
    above #(.P(i)) u_above (.clk);
  end
  initial begin
    repeat (3) begin
      #5 clk = 1'b1;
      #5 clk = 1'b0;
    end
    `checkd(g_above[1].u_above.n, 3);
    `checkd(g_above[2].u_above.n, 6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

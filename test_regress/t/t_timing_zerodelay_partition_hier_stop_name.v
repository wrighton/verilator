// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module sub__x (
    input logic clk,
    output logic [31:0] count
);
  /*verilator hier_block*/
  logic [31:0] cnt = 0;
  always @(posedge clk) cnt <= cnt + 1;
  always @(cnt) if (cnt == 3) $finish;
  assign count = cnt;
endmodule

module t;
  logic clk = 0;
  logic [31:0] count;
  int after = 0;

  sub__x u_sub (
      .clk(clk),
      .count(count)
  );

  initial forever #5 clk = ~clk;
  // At the third edge, runs before the block ends the simulation
  initial begin
    repeat (6) begin
      #5;
      #0 after = after + 1;
      $display("[%0t] after %0d", $time, after);
      #5;
    end
    `stop;
  end

  final begin
    `checkh(after, 3);
    $write("*-* All Finished *-*\n");
  end
endmodule

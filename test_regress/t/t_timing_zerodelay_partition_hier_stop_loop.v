// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A concurrent assertion, whose failure stops after the Inactive region
module sub_late (
    input logic clk,
    input logic [6:0] d,
    output logic [6:0] q
);
  /*verilator hier_block*/
  always_ff @(posedge clk) q <= d + 7'd1;
  assert property (@(posedge clk) d != 7'h7f);
endmodule

// An immediate assertion in a clocked process, whose failure stops in the Active region
module sub_early (
    input logic clk,
    input logic [6:0] d,
    output logic [6:0] q
);
  /*verilator hier_block*/
  always_ff @(posedge clk) begin
    q <= d + 7'd2;
    assert (d != 7'h7f);
  end
endmodule

module t;
  logic clk = 1'b0;
  logic [6:0] d = 7'd0;
  logic [6:0] ql;
  logic [6:0] qe;
  int marker = 0;

  sub_late u_late (
      .clk(clk),
      .d(d),
      .q(ql)
  );
  sub_early u_early (
      .clk(clk),
      .d(d),
      .q(qe)
  );

  always_ff @(posedge clk) d <= d + 7'd3;

  // Code after #0 in a loop that waits for no event, which may not end before the 'nba'
  // region, so the library that may stop in the Active region stays in 'act'
  always @(posedge clk) begin
    repeat (2) #0 marker = marker + 1;
  end

  initial begin
    for (int i = 1; i <= 20; ++i) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
      `checkd(marker, 2 * i);
      `checkd(d, 7'(3 * i));
      `checkd(ql, 7'(3 * (i - 1) + 1));
      `checkd(qe, 7'(3 * (i - 1) + 2));
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

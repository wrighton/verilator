// DESCRIPTION: Verilator: Scoped assertion control over a table bound in parts
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%0d exp=%0d\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

package p;
  int total;
endpackage

module leaf (
    input bit clk
);
  int reports;
  always @(posedge clk)
    check : assert (0)
    else begin
      ++reports;
      ++p::total;
    end
endmodule

module group #(
    parameter int N
) (
    input bit clk
);
  for (genvar i = 0; i < N; ++i) begin : gen
    leaf u (.clk);
  end
endmodule

module t;
  localparam int N = 40;
  bit clk;
  group #(.N(N)) grp (.clk);
  leaf outside (.clk);

  task automatic tick();
    #1 clk = 1;
    #1 clk = 0;
  endtask

  initial begin
    $assertoff(0, grp);
    tick();
    `checkd(p::total, 1);
    `checkd(outside.reports, 1);
    $asserton(0, grp);
    tick();
    `checkd(p::total, N + 2);
    `checkd(grp.gen[0].u.reports, 1);
    `checkd(grp.gen[N - 1].u.reports, 1);
    $display("*-* All Finished *-*");
    $finish;
  end
endmodule

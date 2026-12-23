// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

`ifndef TEST_WORKERS
`define TEST_WORKERS 2
`endif

`ifdef VERILATOR
`verilator_config
hier_workers -module "sub" -workers `TEST_WORKERS
`verilog
`endif

module sub (
    input logic clk,
    input int in,
    output int sum
);
  /*verilator hier_block*/
  int even = 0;
  int odd = 0;
  always @(posedge clk) even <= even + 2 * in;
  always @(posedge clk) odd <= odd + 2 * in + 1;
  assign sum = even + odd;
endmodule

module t (
    input clk
);
  localparam int SUBS = 4;
  int cyc = 0;
  int sum[SUBS];

  for (genvar i = 0; i < SUBS; ++i) begin : g
    sub u_sub (
        .clk(clk),
        .in(cyc + i),
        .sum(sum[i])
    );
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    for (int i = 0; i < SUBS; ++i) `checkh(sum[i], 2 * cyc * (cyc - 1) + 4 * i * cyc + cyc);
    if (cyc == 200) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

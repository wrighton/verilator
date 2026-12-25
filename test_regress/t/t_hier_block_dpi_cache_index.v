// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The results of a hierarchical block may be reused for the same inputs, also if its logic, run at
// every evaluation, selects from arrays at indices calculated once, for the check of their range
// and for the select

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0h exp=%0h\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The index into an array of range [5:-6] is the sum of elements of two other arrays
module sub (
    input clk,
    input [8:0] addr,
    output [10:0] res,
    output zero
);
  logic signed [5:0] tab0[6];
  logic signed [5:0] tab1[5];
  logic [5:-6][10:0] tab2;
  logic [2:0] cnt = 0;
  initial begin
    foreach (tab0[i]) tab0[i] = 6'(i * 4 - 12);
    foreach (tab1[j]) tab1[j] = 6'(3 - 2 * j);
    foreach (tab2[k]) tab2[k] = 11'(700 + 37 * k);
  end
  always_ff @(posedge clk) cnt <= cnt + 3'd3;

  assign res = tab2[tab0[addr[2:0]^(addr[5:3]+cnt)]
                              +tab1[addr[8:6]^cnt]];
  assign zero = res == 0;
endmodule

module sub_hier (
    input clk,
    input [8:0] addr,
    output [10:0] res,
    output zero
);
  /*verilator hier_block*/
  sub u (.*);
endmodule

module t;
  logic clk = 0;
  logic [8:0] addr = 9'd77;
  wire [10:0] hier_res, res;
  wire hier_zero, zero;
  logic [2:0] ref_cnt = 0;
  int n_in = 0;
  int n_out = 0;
  int n_unknown = 0;

  sub_hier u_hier (
      .res(hier_res),
      .zero(hier_zero),
      .*
  );
  sub u_ref (.*);

  initial begin
    for (int n = 0; n < 160; ++n) begin
      logic [2:0] i0;
      logic [2:0] i1;
      int i2;
      #1;
      clk = n % 4 == 3;
      if (clk) ref_cnt += 3;
      if (!clk || n % 8 == 7) addr = addr * 9'd21 + 9'd309;
      #1;
      `checkh(hier_res, res);
      `checkh(hier_zero, zero);
      i0 = addr[2:0] ^ (addr[5:3] + ref_cnt);
      i1 = addr[8:6] ^ ref_cnt;
      i2 = int'(i0) * 4 - 12 + 3 - 2 * int'(i1);
      if (i0 > 5 || i1 > 4) begin
        // i0 or i1 is out of range, so only compared with the instance without hier_block
        ++n_unknown;
      end
      else if (i2 inside {[-6 : 5]}) begin
        ++n_in;
        `checkh(hier_res, 11'(700 + 37 * i2));
      end
      else begin
        // Out of range, which reads zero
        ++n_out;
        `checkh(hier_res, 11'd0);
      end
    end
    if (n_in < 10 || n_out < 10 || n_unknown < 10) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Nonblocking updates of variables written under two clocks, the second of which rises in a
// later pass of the active region of the same time step (IEEE 1800-2023 4.4, 10.4.2), of many
// clocks, each used by several variables together with different other ones

module t;
  localparam int N = 100;
  bit [N-1:0] clk = 0;
  bit [N-1:0] late = 0;
  logic [7:0] near[N];
  logic [7:0] far[N];
  bit [N-1:0] ran = 0;
  int nRan = 0;
  int cyc = 0;
  bit wr = 0;

  for (genvar g = 0; g < N; ++g) begin : gen_regs
    localparam int FAR = (g * 37 + 11) % N;
    logic [7:0] a = 0;
    logic [7:0] b = 0;
    always @(posedge clk[g]) begin
      ran[g] = ~ran[g];  // Triggers logic, so this runs in the active region
      a <= a + (ran[g] ? 8'(g) : 8'd200);
      b[6:0] <= 7'(cyc) + 7'(ran[g]);
    end
    always @(posedge late[g]) if (wr) a[0] <= 1'b1;
    always @(posedge late[FAR]) if (wr) b[7] <= ~b[7];
    assign near[g] = a;
    assign far[g] = b;
  end

  always @(ran) ++nRan;

  // Rise after clk rose
  always @(posedge clk[0]) late = '1;

  initial begin
    logic [7:0] a[N];
    a = '{default: 0};
    for (cyc = 1; cyc < 20; ++cyc) begin
      wr = cyc[2];
      #5 clk = '1;
      #5;
      for (int i = 0; i < N; ++i) begin
        a[i] += cyc[0] ? 8'(i) : 8'd200;
        if (wr) a[i][0] = 1'b1;
        `checkh(near[i], a[i]);
        `checkh(far[i][6:0], 7'(cyc) + 7'(cyc[0]));
        `checkh(far[i][7], $countones({cyc >= 4, cyc >= 5, cyc >= 6, cyc >= 7, cyc >= 12, cyc >= 13, cyc >= 14, cyc >= 15}) % 2 == 1);
      end
      clk = 0;
      late = 0;
    end
    `checkh(nRan, 19);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

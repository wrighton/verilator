// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A bit or part-select of a vector at a position with X or Z bits selects no bit
// (IEEE 1800-2023 11.5.1): a read gives X, or 0 for a 2-state value, and a write is ignored
module t (
    input clk
);
  localparam logic [2:0] PX = 3'bx01;
  localparam logic [2:0] PZ = 3'bz10;
  logic [7:0] v;
  bit [7:0] b;
  // verilator lint_off ASCRANGE
  bit [3:10] av;
  // verilator lint_on ASCRANGE
  bit [3:0][3:0] pa;
  bit [7:0] nb;
  int iv;
  integer lv;
  bit [7:0] cw;
  int cyc = 0;

  // A continuous write at an unknown position writes no bit
  assign cw[PX] = 1'b1;

  initial begin
    v = 8'h5a;
    b = 8'h5a;
    av = 8'h5a;
    pa = 16'h5a5a;
    iv = 32'h5a;
    lv = 32'h5a;
    // Reads, with --x-assign 1 for the X of a 4-state value
    `checkh(v[PX], 1'b1);
    `checkh(v[PZ], 1'b1);
    `checkh(v[PX+:2], 2'b11);
    `checkh(v[PZ-:3], 3'b111);
    `checkh(v[3'bx1], 1'b1);
    `checkh(b[PX], 1'b0);
    `checkh(b[PZ], 1'b0);
    `checkh(b[PX+:3], 3'b000);
    `checkh(b[PZ-:2], 2'b00);
    `checkh(b[3'b1z], 1'b0);
    `checkh(av[PX], 1'b0);
    `checkh(av[PZ+:2], 2'b00);
    `checkh(pa[PX], 4'h0);
    `checkh(pa[PZ], 4'h0);
    // verilator lint_off WIDTHEXPAND
    `checkh(iv[PX], 1'b0);
    `checkh(lv[PZ], 1'b1);
    // verilator lint_on WIDTHEXPAND
    // Writes are ignored
    v[PX] = 1'b0;
    v[PZ+:2] = 2'b01;
    v[3'bx1] = 1'b0;
    b[PZ] = 1'b0;
    b[PX-:3] = 3'b000;
    b[3'b1z] = 1'b0;
    av[PZ] = 1'b0;
    pa[PX] = 4'h0;
    // verilator lint_off WIDTHEXPAND
    iv[PZ] = 1'b1;
    lv[PX] = 1'b1;
    // verilator lint_on WIDTHEXPAND
    `checkh(v, 8'h5a);
    `checkh(b, 8'h5a);
    `checkh(av, 8'h5a);
    `checkh(pa, 16'h5a5a);
    `checkh(iv, 32'h5a);
    `checkh(lv, 32'h5a);
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) begin
      nb <= 8'h5a;
    end else if (cyc == 1) begin
      nb[PX] <= 1'b0;
      nb[PZ+:2] <= 2'b00;
    end else if (cyc == 2) begin
      `checkh(nb, 8'h5a);
      `checkh(cw, 8'h00);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

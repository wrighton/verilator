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
// (IEEE 1800-2023 11.5.1), and an unpacked array element at such an index no element
// (IEEE 1800-2023 7.4.6): a read gives X, or 0 for a 2-state value, and a write is ignored,
// also with -fno-const-before-dfg (t_select_index_x_nocbd)
module t (
    input clk
);
  localparam logic [2:0] PX = 3'bx01;
  localparam logic [2:0] PZ = 3'bz10;
  localparam logic P1Z = 1'bz;
  localparam logic [2:0] K1 = 3'd1;
  logic [7:0] v;
  bit [7:0] b;
  // verilator lint_off ASCRANGE
  bit [3:10] av;
  // verilator lint_on ASCRANGE
  bit [3:0][3:0] pa;
  bit [7:0] nb;
  bit [7:0] ce;
  bit [7:0] cea[4];
  int iv;
  integer lv;
  bit [7:0] cw;
  logic [7:0] ua[8];
  bit [7:0] ub[3:10];
  int cyc = 0;

  function automatic logic [2:0] idf(input logic [2:0] a);
    return a;
  endfunction

  // A continuous write at an unknown position writes no bit
  assign cw[PX] = 1'b1;

  initial begin
    v = 8'h5a;
    b = 8'h5a;
    av = 8'h5a;
    pa = 16'h5a5a;
    ce = 8'h04;
    for (int i = 0; i < 4; ++i) cea[i] = 8'(i + 8'h20);
    iv = 32'h5a;
    lv = 32'h5a;
    for (int i = 0; i < 8; ++i) begin
      ua[i] = 8'(i + 8'h10);
      ub[i+3] = 8'(i + 8'h20);
    end
    // Reads, with --x-assign 1 for the X of a 4-state value
    `checkh(v[PX], 1'b1);
    `checkh(v[PZ], 1'b1);
    `checkh(v[PX+:2], 2'b11);
    `checkh(v[PZ-:3], 3'b111);
    `checkh(v[3'bx1], 1'b1);
    `checkh(b[PX], 1'b0);
    // An index from a function of the parameter is computed at run time, where --x-assign
    // gives its X bits
    `checkh(b[idf(PX)], b[5]);
    `checkh(v[idf(PX)], v[5]);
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
    `checkh(ua[PX], 8'hff);
    `checkh(ua[PZ], 8'hff);
    `checkh(ub[PX], 8'h00);
    `checkh(ub[PZ], 8'h00);
    // Also computed from a parameter, unless its known bits decide it
    `checkh(v[PX+3'd1], 1'b1);
    `checkh(b[PZ+3'd1], 1'b0);
    `checkh(ua[PX+3'd1], 8'hff);
    `checkh(ub[PZ+3'd1], 8'h00);
    `checkh(v[PZ+K1], 1'b1);
    `checkh(ua[PX+K1], 8'hff);
    `checkh(ua[PX&3'b010], 8'h10);
    `checkh(v[PZ&3'b010], 1'b0);
    // An index whose operands have X or Z bits, but whose value is known, selects as usual:
    // case equality tells Z from X (IEEE 1800-2023 11.4.5)
    `checkh(ce[(P1Z===1'bz)?2:1], 1'b1);
    `checkh(cea[(P1Z===1'bz)?2:1], 8'h22);
    `checkh(ce[(PZ===3'bz10)?2:1], 1'b1);
    `checkh(ce[(PZ===3'bz10)?1:2], 1'b0);
    `checkh(cea[(PZ===3'bz10)?1:2], 8'h21);
    `checkh(ce[$countbits(PZ, 'z)+1], 1'b1);
    `checkh(cea[$countbits(PZ, 1'bz)+2], 8'h23);
    `checkh(cea[(PZ[2] === 1'bz) ? 3 : 0], 8'h23);
    ce[(P1Z===1'bz)?2:1] = 1'b0;
    cea[(P1Z===1'bz)?2:1] = 8'hff;
    `checkh(ce, 8'h00);
    `checkh(cea[1], 8'h21);
    `checkh(cea[2], 8'hff);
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
    ua[PX] = 8'hee;
    ua[PZ] = 8'hee;
    ub[PX] = 8'hee;
    ub[PZ] = 8'hee;
    ua[PZ+3'd1] = 8'hee;
    v[PX+3'd1] = 1'b0;
    v[PZ+K1] = 1'b0;
    ua[PX+K1] = 8'hee;
    `checkh(v, 8'h5a);
    `checkh(b, 8'h5a);
    `checkh(av, 8'h5a);
    `checkh(pa, 16'h5a5a);
    `checkh(iv, 32'h5a);
    `checkh(lv, 32'h5a);
    for (int i = 0; i < 8; ++i) begin
      `checkh(ua[i], 8'(i + 8'h10));
      `checkh(ub[i+3], 8'(i + 8'h20));
    end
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

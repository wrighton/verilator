// DESCRIPTION: Verilator: Constant bit and part selects outside the value
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  localparam int NEG = -1;
  localparam int BIG = 4;
  parameter int PB = 5;

  initial begin
    // A select outside the value reads zero from a 2-state value and writes nothing, whether
    // below it, above it, or beyond an int, also at a position given by a parameter or a
    // constant expression (IEEE 1800-2023 11.5.1)
    bit [3:0] r;
    bit [3:0] w;
    logic [3:0] l;
    bit [10:3] o;
    // verilator lint_off ASCRANGE
    bit [0:7] a;
    // verilator lint_on ASCRANGE
    bit [3:0][7:0] p;
    bit [2147483647:2147483644] h;
    for (int i = 0; i < 16; ++i) begin
      r = 4'(i);
      w = 4'(i);
      l = 4'(i);
      o = 8'(i * 17);
      a = 8'(i * 17);
      p = {4{8'(i * 17)}};
      h = 4'(i);
      // verilator lint_off SELRANGE
      `checkh(r[-1], 1'b0);
      `checkh(r[4], 1'b0);
      `checkh(r[5:4], 2'b00);
      `checkh(r[2+2], 1'b0);
      `checkh(r[NEG], 1'b0);
      `checkh(r[BIG], 1'b0);
      `checkh(r[PB], 1'b0);
      `checkh(r[64'h1_0000_0000], 1'b0);
      `checkh(r[-64'sd1], 1'b0);
      `checkh(r[64'shffff_ffff_8000_0000], 1'b0);
      `checkh(r[64'shffff_ffff_7fff_ffff], 1'b0);
      `checkh(r[32'd2147483647+:2], 2'b00);
      `checkh(r[2147483647], 1'b0);
      `checkh(h[2147483643], 1'b0);
      `checkh(h[2147483647], 1'(i >> 3));
      `checkh(o[2], 1'b0);
      `checkh(a[8], 1'b0);
      `checkh(p[-1], 8'h00);
      `checkh(p[4], 8'h00);
      w[-1] = 1'b1;
      w[4] = 1'b1;
      w[5:4] = 2'b11;
      w[NEG] = 1'b1;
      w[BIG] = 1'b1;
      w[PB] = 1'b1;
      w[64'h1_0000_0000] = 1'b1;
      w[64'shffff_ffff_ffff_ffff] = 1'b1;
      l[-1] = 1'b1;
      l[4] = 1'bx;
      o[2] = 1'b0;
      a[8] = 1'b0;
      p[-1] = 8'hff;
      p[4] = 8'hff;
      // verilator lint_on SELRANGE
      `checkh(w, 4'(i));
      `checkh(l, 4'(i));
      `checkh(o, 8'(i * 17));
      `checkh(a, 8'(i * 17));
      `checkh(p, {4{8'(i * 17)}});
    end
    #3 $write("*-* All Finished *-*\n");
    $finish;
  end

  // A force or release outside the value forces or releases nothing
  bit [3:0] f = 4'b1001;
  initial begin
    // verilator lint_off SELRANGE
    force f[4] = 1'b0;
    force f[-1] = 1'b0;
    #1 `checkh(f, 4'b1001);
    release f[4];
    release f[-1];
    // verilator lint_on SELRANGE
    #1 `checkh(f, 4'b1001);
  end
endmodule

// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// IEEE 1800-2023 11.4.14: a right-to-left stream of an unpacked array or
// structure that is narrower than its fixed-size target is widened by filling
// zero bits on the right.

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub (
    input logic [6:0] i,
    output logic [6:0] o
);
  assign o = i;
endmodule

module t (
    input clk
);
  typedef struct {
    logic [3:0] x;
    logic [2:0] y;
  } s_t;
  typedef struct {
    logic a;
    logic [1:0] b;
  } s3_t;
  typedef struct {logic [3:0] arr[2];} sarr_t;

  function automatic logic [6:0] pass(logic [6:0] v);
    return v;
  endfunction

  // Test: unpacked array of bits, several slice sizes and contexts
  bit arr[4];
  initial begin
    automatic logic [6:0] r7;
    automatic logic [3:0] r4;
    arr = '{1'b1, 1'b0, 1'b1, 1'b1};  // Stream 4'b1011
    r7 = {<<8{arr}};
    `checkh(r7, 7'b1011_000);
    r7 = {<<{arr}};
    `checkh(r7, 7'b1101_000);
    r7 = {<<3{arr}};
    `checkh(r7, 7'b0111_000);
    r4 = {<<8{arr}};
    `checkh(r4, 4'b1011);
    r7 = pass({<<8{arr}});
    `checkh(r7, 7'b1011_000);
  end

  // Test: descending unpacked array of 4-state elements
  initial begin
    automatic logic [1:0] darr[3:1] = '{2'b10, 2'b01, 2'b11};  // Stream 6'b10_01_11
    automatic logic [8:0] r9;
    r9 = {<<2{darr}};
    `checkh(r9, 9'b11_01_10_000);
  end

  // Test: unpacked structure
  initial begin
    automatic s_t s = '{4'h2, 3'h5};  // Stream 7'b0010_101
    automatic logic [15:0] r16;
    r16 = {<<8{s}};
    `checkh(r16, {7'b0010_101, 9'h0});
    r16 = {<<4{s}};
    `checkh(r16, {7'b0101_001, 9'h0});
  end

  // Test: unpacked array of unpacked structures
  initial begin
    automatic s3_t sa[2] = '{'{1'b1, 2'b01}, '{1'b0, 2'b10}};  // Stream 6'b101_010
    automatic logic [7:0] r8;
    r8 = {<<3{sa}};
    `checkh(r8, 8'b010_101_00);
  end

  // Test: unpacked structure holding an unpacked array
  initial begin
    automatic sarr_t sar = '{'{4'h5, 4'h6}};  // Stream 8'h56
    automatic logic [14:0] r15;
    r15 = {<<4{sar}};
    `checkh(r15, {8'h65, 7'h0});
  end

  // Test: slice given as a 64-bit value
  initial begin
    automatic bit [7:0] a8[1] = '{8'ha5};
    automatic logic [39:0] r40;
    r40 = {<<64'd8{a8}};
    `checkh(r40, 40'ha5_0000_0000);
    r40 = {<<64'd4{a8}};
    `checkh(r40, 40'h5a_0000_0000);
  end

  // Test: unpacked array of wide elements
  initial begin
    automatic logic [69:0] w[2] = '{70'h1, 70'h2};
    automatic logic [148:0] r149;
    r149 = {<<70{w}};
    `checkh(r149, {70'h2, 70'h1, 9'h0});
  end

  // Test: with range of an unpacked array of structures
  initial begin
    automatic s_t sw[3] = '{'{4'h1, 3'h2}, '{4'h3, 3'h4}, '{4'h5, 3'h6}};
    automatic logic [9:0] r10;
    r10 = {<<8{sw with [1:1]}};
    `checkh(r10, {7'b0011_100, 3'h0});
  end

  // Test: continuous assignment, input port and nonblocking assignment
  bit carr[3] = '{1'b1, 1'b1, 1'b0};  // Stream 3'b110
  wire [6:0] rcont = {<<8{carr}};
  logic [6:0] rport;
  sub u_sub (
      .i({<<8{carr}}),
      .o(rport)
  );
  logic [6:0] rnba;

  // Test: continuous assignments of values that change at run time
  s3_t vs;
  wire [6:0] wvs = {<<2{vs}};
  bit va[3];
  wire [7:0] wva = {<<8{va}};

  int cyc = 0;
  always @(posedge clk) begin
    automatic bit [1:0] a1[1];
    automatic logic [32:0] r33;
    ++cyc;
    if (cyc == 1) begin
      rnba <= {<<8{carr}};
    end else if (cyc == 2) begin
      `checkh(rnba, 7'b110_0000);
      `checkh(rcont, 7'b110_0000);
      `checkh(rport, 7'b110_0000);
    end else if (cyc > 3) begin
      `checkh(wvs, {vs.b, vs.a, 4'h0});
      `checkh(wva, {va[0], va[1], va[2], 5'h0});
    end
    vs.a <= cyc[0];
    vs.b <= cyc[2:1];
    va[0] <= cyc[2];
    va[1] <= cyc[1];
    va[2] <= ~cyc[0];
    // A slice wider than the stream
    a1[0] = cyc[1:0];
    r33 = {<<33{a1}};
    `checkh(r33, {cyc[1:0], 31'h0});
    if (cyc == 12) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

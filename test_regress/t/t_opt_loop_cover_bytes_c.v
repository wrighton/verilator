// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkh(gotv, expv) \
  do if ((gotv) !== (expv)) begin \
    $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); \
    `stop; \
  end while (0)

// $c may write bits beyond the width of a variable, here of a member of a structure. An
// assignment that clears them stays, also in a variable they are only copied to.
module t;
  typedef struct {
    int unused;
    logic [6:0] m;
  } s_t;
  bit clk = 0;
  bit clk2 = 0;
  s_t s;
  logic [6:0] x;
  logic [31:0] m32;
  logic [6:0] d = '1;

  always @(posedge clk) begin
    $c(s.m, " = 0xff;");
    x = s.m;
  end

  always @(posedge clk2) begin
    x = '0;
    for (int i = 0; i < 7; ++i) x[i] = d[6-i];
    m32 = '0;
    for (int i = 0; i < 32; ++i) m32[i] = d[i%7];
  end

  initial begin
    #1 clk = 1;
    #1 clk2 = 1;
    #1;
    `checkh(x == 7'h7f, 1'b1);
    `checkh({1'b0, x}, 8'h7f);
    `checkh(m32, 32'hffffffff);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

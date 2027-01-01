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

// $sformat writes whole bytes, so bits beyond the width of a variable too. An assignment that
// clears them stays, also in a variable they are only copied to.
module t;
  bit clk = 0;
  bit clk2 = 0;
  logic [6:0] m7;
  logic [6:0] from7;
  logic [6:0] copy7;
  logic [99:0] m100;
  logic [31:0] m32;
  logic [6:0] d7 = '1;
  logic [99:0] d100 = '1;
  logic [31:0] d32 = '1;

  always @(posedge clk) begin
    $sformat(m7, "%c", 8'hff);
    $sformat(from7, "%c", 8'hff);
    copy7 <= from7;
    $sformat(m100, "%s", {13{8'hff}});
    $sformat(m32, "%s", {4{8'hff}});
  end

  always @(posedge clk2) begin
    m7 = '0;
    for (int i = 0; i < 7; ++i) m7[i] = d7[6-i];
    copy7 = '0;
    for (int i = 0; i < 7; ++i) copy7[i] = d7[6-i];
    m100 = '0;
    for (int i = 0; i < 100; ++i) m100[i] = d100[99-i];
    m32 = '0;
    for (int i = 0; i < 32; ++i) m32[i] = d32[31-i];
  end

  initial begin
    #1 clk = 1;
    #1 clk2 = 1;
    #1;
    `checkh(m7 == 7'h7f, 1'b1);
    `checkh({m7, 1'b0}, 8'hfe);
    `checkh({1'b0, m7}, 8'h7f);
    `checkh(copy7 == 7'h7f, 1'b1);
    `checkh({1'b0, copy7}, 8'h7f);
    `checkh(m100 == '1, 1'b1);
    `checkh({4'h0, m100}, {4'h0, {25{4'hf}}});
    `checkh(m32, 32'hffffffff);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

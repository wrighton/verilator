// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%h exp=%h\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// A tristate net reads the drive state of a chain of nets, each read twice by the next,
// whose enables are formed once per net
module sub (
    input wire [7:0] p,
    input bit s,
    input bit oe,
    output wire [7:0] q
);
  wire [7:0] w0 = p;
  wire [7:0] w1 = s ? w0 : {w0[3:0], w0[7:4]};
  wire [7:0] w2 = s ? w1 : {w1[3:0], w1[7:4]};
  wire [7:0] w3 = s ? w2 : {w2[3:0], w2[7:4]};
  wire [7:0] w4 = s ? w3 : {w3[3:0], w3[7:4]};
  wire [7:0] w5 = s ? w4 : {w4[3:0], w4[7:4]};
  wire [7:0] w6 = s ? w5 : {w5[3:0], w5[7:4]};
  wire [7:0] w7 = s ? w6 : {w6[3:0], w6[7:4]};
  wire [7:0] w8 = s ? w7 : {w7[3:0], w7[7:4]};
  wire [7:0] w9 = s ? w8 : {w8[3:0], w8[7:4]};
  wire [7:0] w10 = s ? w9 : {w9[3:0], w9[7:4]};
  wire [7:0] w11 = s ? w10 : {w10[3:0], w10[7:4]};
  wire [7:0] w12 = s ? w11 : {w11[3:0], w11[7:4]};
  wire [7:0] w13 = s ? w12 : {w12[3:0], w12[7:4]};
  wire [7:0] w14 = s ? w13 : {w13[3:0], w13[7:4]};
  wire [7:0] w15 = s ? w14 : {w14[3:0], w14[7:4]};
  wire [7:0] w16 = s ? w15 : {w15[3:0], w15[7:4]};
  wire [7:0] w17 = s ? w16 : {w16[3:0], w16[7:4]};
  wire [7:0] w18 = s ? w17 : {w17[3:0], w17[7:4]};
  wire [7:0] w19 = s ? w18 : {w18[3:0], w18[7:4]};
  wire [7:0] w20 = s ? w19 : {w19[3:0], w19[7:4]};
  wire [7:0] w21 = s ? w20 : {w20[3:0], w20[7:4]};
  wire [7:0] w22 = s ? w21 : {w21[3:0], w21[7:4]};
  wire [7:0] w23 = s ? w22 : {w22[3:0], w22[7:4]};
  wire [7:0] w24 = s ? w23 : {w23[3:0], w23[7:4]};
  wire [7:0] w25 = s ? w24 : {w24[3:0], w24[7:4]};
  wire [7:0] w26 = s ? w25 : {w25[3:0], w25[7:4]};
  wire [7:0] w27 = s ? w26 : {w26[3:0], w26[7:4]};
  wire [7:0] w28 = s ? w27 : {w27[3:0], w27[7:4]};
  wire [7:0] w29 = s ? w28 : {w28[3:0], w28[7:4]};
  wire [7:0] w30 = s ? w29 : {w29[3:0], w29[7:4]};
  wire [7:0] w31 = s ? w30 : {w30[3:0], w30[7:4]};
  wire [7:0] w32 = s ? w31 : {w31[3:0], w31[7:4]};
  wire [7:0] w33 = s ? w32 : {w32[3:0], w32[7:4]};
  wire [7:0] w34 = s ? w33 : {w33[3:0], w33[7:4]};
  wire [7:0] w35 = s ? w34 : {w34[3:0], w34[7:4]};
  wire [7:0] w36 = s ? w35 : {w35[3:0], w35[7:4]};
  wire [7:0] w37 = s ? w36 : {w36[3:0], w36[7:4]};
  wire [7:0] w38 = s ? w37 : {w37[3:0], w37[7:4]};
  wire [7:0] w39 = s ? w38 : {w38[3:0], w38[7:4]};
  wire [7:0] w40 = s ? w39 : {w39[3:0], w39[7:4]};
  assign q = w40;
  assign q = oe ? 8'h00 : 8'hzz;
endmodule

module mid (
    input wire [7:0] p,
    input bit s,
    input bit oe,
    output wire [7:0] q
);
  sub u (.*);
endmodule

module t;
  logic pen = 1;
  bit s = 1;
  bit oe = 0;
  wire [7:0] p = pen ? 8'h5a : 8'hzz;
  wire [7:0] q;
  mid m (.*);
  initial begin
    #1;
    `checkh(q, 8'h5a);
    s = 0;
    #1;
    `checkh(q, 8'h5a);
    pen = 0;
    #1;
    `checkh(q === 8'hzz, 1'b1);
    oe = 1;
    #1;
    `checkh(q, 8'h00);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

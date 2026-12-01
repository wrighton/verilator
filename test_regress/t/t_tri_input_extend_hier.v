// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An input port compared with z across hierarchy takes the enable of its connection; of a
// narrower one, the bits a zero extension adds are driven, those a sign extension adds copy
// the sign bit

module sub (
    input wire [7:0] p
);
endmodule

module sub_signed (
    input wire signed [7:0] p
);
endmodule

module t;
  logic en = 0;
  logic [7:0] wv = 8'h01;
  wire [1:0] b;
  wire signed [1:0] s;
  wire [7:0] w;
  assign b = en ? 2'b01 : 2'bzz;
  assign s = en ? 2'sb10 : 2'bzz;
  assign w = en ? wv : 8'hzz;
  // verilator lint_off WIDTHEXPAND
  sub u_ext (.p(b));
  sub_signed u_sext (.p(s));
  // verilator lint_on WIDTHEXPAND
  sub u_same (.p(w));

  initial begin
    #1;
    `checkh(u_ext.p === 8'b000000zz, 1'b1);
    `checkh(u_ext.p[1:0] === 2'bzz, 1'b1);
    `checkh(u_sext.p === 8'bzzzzzzzz, 1'b1);
    `checkh(u_same.p === 8'hzz, 1'b1);
    en = 1;
    #1;
    `checkh(u_ext.p === 8'h01, 1'b1);
    `checkh(u_sext.p === 8'hfe, 1'b1);
    `checkh(u_same.p === 8'h01, 1'b1);
    `checkh(u_same.p === 8'hzz, 1'b0);
    `checkh(u_ext.p === 8'b000000zz, 1'b0);
    wv = 8'h00;
    #1;
    `checkh(u_same.p === 8'hzz, 1'b0);
    `checkh(u_same.p === 8'h00, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

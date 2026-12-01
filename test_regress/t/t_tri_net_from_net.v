// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A net continuously assigned the value of a tristate net holds that net's z
// (IEEE 1800-2023 10.3.2)

module t;
  logic en;
  wire tn;
  assign tn = en ? 1'b0 : 1'bz;
  wire [1:0] tn2;
  assign tn2 = en ? 2'b10 : 2'bz1;
  logic tv;
  always_comb tv = en ? 1'b1 : 1'bz;

  wire w_decl = tn;  // Declaration assignment
  wire w_assign;
  assign w_assign = tn;
  wire [3:0] w_ext = 4'(tn2);  // Zero extended
  wire [1:0] w_mix = {tv, tn};  // With a tristate variable
  // Shifted, its bits moving and the bits shifted in driven (IEEE 1800-2023 11.4.10)
  wire [3:0] w_shl = {2'b00, tn2} << 1;
  wire [3:0] w_shr = {tn2, 2'b00} >> 2;
  wire signed [3:0] w_sar = $signed({tn2, 2'b01}) >>> 1;
  wire [3:0] w_shlr = ({2'b00, tn2} << 2) >> 1;  // Shifted back
  wire [3:0] w_shrl = ({tn2, 2'b00} >> 1) << 1;
  wire c1, c2, c3;
  assign c3 = c2;  // A chain, assigned in reverse order
  assign c2 = c1;
  assign c1 = tn;
  tri1 pulled;
  assign pulled = en ? 1'b0 : 1'bz;
  // A pulled net passes on its resolved value as before
  wire w_pulled = pulled;

  initial begin
    en = 1'b0;
    #1;
    `checkh(w_decl, 1'bz);
    `checkh(w_assign, 1'bz);
    `checkh(w_ext, 4'b00z1);
    `checkh(w_mix, 2'bzz);
    `checkh(w_shl, 4'b0z10);
    `checkh(w_shr, 4'b00z1);
    `checkh(w_sar, 4'bzz10);
    `checkh(w_shlr, 4'b0z10);
    `checkh(w_shrl, 4'bz100);
    `checkh(c3, 1'bz);
    `checkh(w_pulled, 1'b1);
    en = 1'b1;
    #1;
    `checkh(w_decl, 1'b0);
    `checkh(w_assign, 1'b0);
    `checkh(w_ext, 4'b0010);
    `checkh(w_mix, 2'b10);
    `checkh(w_shl, 4'b0100);
    `checkh(w_shr, 4'b0010);
    `checkh(w_sar, 4'b1100);
    `checkh(w_shlr, 4'b0100);
    `checkh(w_shrl, 4'b1000);
    `checkh(c3, 1'b0);
    `checkh(w_pulled, 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

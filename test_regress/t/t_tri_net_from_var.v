// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A net continuously assigned the value of a variable holding z holds that z
// (IEEE 1800-2023 10.3.2)

module t;
  logic en, a, sel;
  logic tv;
  logic [1:0] tv2;
  always_comb tv = en ? a : 1'bz;
  always_comb tv2 = en ? 2'b10 : 2'bz1;

  wire w_decl = tv;  // Declaration assignment
  wire w_assign;
  assign w_assign = tv;
  wire [1:0] w_vec = tv2;  // Some bits z
  wire [1:0] w_cat = {tv, 1'b0};
  wire w_sel = tv2[1];
  wire w_cond = sel ? tv : 1'b1;
  wire [2:0] w_ext = 3'(tv2);  // Zero extended
  tri1 pulled;
  assign pulled = en ? 1'b0 : 1'bz;
  // The pulled net resolved as before. Known limit: as the assignment also reads a tristate
  // net, it is not marked, so tv's bit loses its z.
  wire [1:0] w_pull = {tv, pulled};
  wire floated;  // Undriven
  wire [2:0] w_mix = {tv, pulled, floated};  // Likewise not marked
  wire w_res;  // Also driven by another driver, which wins while tv is z
  assign w_res = tv;
  assign w_res = en ? 1'bz : 1'b1;

  initial begin
    sel = 1'b1;
    en = 1'b0;
    a = 1'b1;
    #1;
    `checkh(w_decl, 1'bz);
    `checkh(w_assign, 1'bz);
    `checkh(w_vec, 2'bz1);
    `checkh(w_cat, 2'bz0);
    `checkh(w_sel, 1'bz);
    `checkh(w_cond, 1'bz);
    `checkh(w_ext, 3'b0z1);
    `checkh(w_pull[0], 1'b1);
    `checkh(w_mix[1], 1'b1);
    `checkh(w_mix[0], 1'bz);
    `checkh(w_res, 1'b1);
    sel = 1'b0;
    #1;
    `checkh(w_cond, 1'b1);
    en = 1'b1;
    a = 1'b0;
    sel = 1'b1;
    #1;
    `checkh(w_decl, 1'b0);
    `checkh(w_assign, 1'b0);
    `checkh(w_vec, 2'b10);
    `checkh(w_cat, 2'b00);
    `checkh(w_sel, 1'b1);
    `checkh(w_cond, 1'b0);
    `checkh(w_ext, 3'b010);
    `checkh(w_pull[0], 1'b0);
    `checkh(w_mix[1], 1'b0);
    `checkh(w_mix[0], 1'bz);
    `checkh(w_res, 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

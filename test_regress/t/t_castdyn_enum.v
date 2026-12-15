// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2020 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef enum {
  TEN = 10,
  ELEVEN = 11,
  SIXTEEN = 16
} enum_t;

module t (  /*AUTOARG*/
    // Inputs
    clk
);
  input clk;

  int i;
  int i_const;
  int cyc;
  enum_t en;

  // Constant propagation tests
  initial begin
    en = SIXTEEN;
    i_const = $cast(en, 1);
    if (i_const != 0) $stop;
    if (en != SIXTEEN) $stop;

    en = SIXTEEN;
    i_const = $cast(en, 10);
    if (i_const != 1) $stop;
    if (en != TEN) $stop;
  end

  // Test: a source that is an expression is cast as it would be assigned
  typedef enum bit [7:0] {
    B_ONE = 1,
    B_TEN = 10,
    B_SIXTEEN = 16
  } byte_enum_t;
  typedef enum bit signed [3:0] {
    S_ONE = 1,
    S_TWO = 2
  } signed_enum_t;
  typedef enum int {
    L_NEG = -3,
    L_BIG = 300
  } large_enum_t;
  typedef enum bit [7:0] {
    U_ONE = 1,
    U_BIG = 200
  } large_unsigned_t;
  typedef enum bit signed [3:0] {
    N_NEG = -1,
    N_ONE = 1
  } negative_enum_t;
  int i_expr;
  int i_neg;
  int i_wrap;
  int i_narrow;
  int i_signed;
  int i_shift;
  int i_int;
  int i_large_neg;
  int i_large_wide;
  int i_large_ones;
  int i_large_unsigned;
  int i_unsigned_src;
  int i_neg_member;
  enum_t en_expr;
  enum_t en_neg;
  enum_t en_wrap;
  byte_enum_t en_narrow;
  byte_enum_t en_signed;
  signed_enum_t en_shift;
  byte_enum_t en_int;
  large_enum_t en_large_neg;
  large_enum_t en_large_wide;
  large_enum_t en_large_ones;
  large_unsigned_t en_large_unsigned;
  large_enum_t en_unsigned_src;
  negative_enum_t en_neg_member;
  longint unsigned ucyc;
  longint lcyc;
  bit [2:0] narrow;
  bit signed [3:0] snarrow;
  always @(posedge clk) begin
    narrow = cyc[2:0];
    snarrow = cyc[3:0];
    en_expr = ELEVEN;
    i_expr = $cast(en_expr, cyc * 2 - 6);
    en_neg = ELEVEN;
    i_neg = $cast(en_neg, -cyc + 26);
    en_wrap = ELEVEN;
    i_wrap = $cast(en_wrap, cyc + 32'hffff_fffa);
    en_narrow = B_ONE;
    i_narrow = $cast(en_narrow, narrow + 3'd7);
    en_signed = B_ONE;
    i_signed = $cast(en_signed, snarrow);
    en_shift = S_TWO;
    i_shift = $cast(en_shift, (snarrow <<< 2) >>> 2);
    en_int = B_ONE;
    i_int = $cast(en_int, cyc);
    lcyc = 64'(cyc);
    en_large_neg = L_BIG;
    i_large_neg = $cast(en_large_neg, lcyc - 3);
    en_large_wide = L_NEG;
    i_large_wide = $cast(en_large_wide, (lcyc << 32) + 300);
    en_large_ones = L_NEG;
    i_large_ones = $cast(en_large_ones, 300 - ((lcyc + 1) << 32));
    en_large_unsigned = U_ONE;
    i_large_unsigned = $cast(en_large_unsigned, cyc * 256 + 200);
    ucyc = 64'(cyc);
    en_unsigned_src = L_BIG;
    i_unsigned_src = $cast(en_unsigned_src, ucyc - 3);
    en_neg_member = N_ONE;
    i_neg_member = $cast(en_neg_member, 4 - cyc * 5);
    if (cyc == 0) begin
      `checkd(i_large_neg, 1);
      `checkd(en_large_neg, L_NEG);
      `checkd(i_large_wide, 1);
      `checkd(en_large_wide, L_BIG);
      `checkd(i_large_ones, 0);
      `checkd(en_large_ones, L_NEG);
      `checkd(i_large_unsigned, 1);
      `checkd(en_large_unsigned, U_BIG);
      `checkd(i_unsigned_src, 0);
      `checkd(en_unsigned_src, L_BIG);
    end
    else if (cyc == 1) begin
      `checkd(i_shift, 1);
      `checkd(en_shift, S_ONE);
      `checkd(i_large_neg, 0);
      `checkd(en_large_neg, L_BIG);
      `checkd(i_large_wide, 0);
      `checkd(en_large_wide, L_NEG);
      `checkd(i_large_unsigned, 0);
      `checkd(en_large_unsigned, U_ONE);
      `checkd(i_neg_member, 1);
      `checkd(en_neg_member, N_NEG);
    end
    else if (cyc == 3) begin
      `checkd(i_narrow, 1);
      `checkd(en_narrow, B_TEN);
    end
    else if (cyc == 4) begin
      `checkd(i_narrow, 0);
      `checkd(en_narrow, B_ONE);
    end
    else if (cyc == 6) begin
      `checkd(i_shift, 0);
      `checkd(en_shift, S_TWO);
    end
    else if (cyc == 8) begin
      `checkd(i_expr, 1);
      `checkd(en_expr, TEN);
      `checkd(i_neg, 0);
      `checkd(en_neg, ELEVEN);
    end
    else if (cyc == 9) begin
      `checkd(i_expr, 0);
      `checkd(en_expr, ELEVEN);
    end
    else if (cyc == 10) begin
      `checkd(i_neg, 1);
      `checkd(en_neg, SIXTEEN);
      `checkd(i_signed, 0);
      `checkd(en_signed, B_ONE);
    end
    else if (cyc == 11) begin
      `checkd(i_wrap, 0);
      `checkd(en_wrap, ELEVEN);
    end
    else if (cyc == 16) begin
      `checkd(i_wrap, 1);
      `checkd(en_wrap, TEN);
      `checkd(i_int, 1);
      `checkd(en_int, B_SIXTEEN);
    end
    else if (cyc == 17) begin
      `checkd(i_int, 0);
      `checkd(en_int, B_ONE);
    end
  end

  // Test loop
  always @(posedge clk) begin
    i = $cast(en, cyc);
`ifdef TEST_VERBOSE
    $write("[%0t] cyc==%0d i=%0d en=%0d\n", $time, cyc, i, en);
`endif
    cyc <= cyc + 1;
    if (cyc == 10) begin
      if (i != 1) $stop;
      if (en != TEN) $stop;
    end
    else if (cyc == 11) begin
      if (i != 1) $stop;
      if (en != ELEVEN) $stop;
    end
    else if (cyc == 12) begin
      if (i != 0) $stop;
      if (en != ELEVEN) $stop;
    end
    else if (cyc == 16) begin
      if (i != 1) $stop;
      if (en != SIXTEEN) $stop;
    end
    else if (cyc == 17) begin
      if (i != 0) $stop;
      if (en != SIXTEEN) $stop;
    end
    else if (cyc == 99) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule

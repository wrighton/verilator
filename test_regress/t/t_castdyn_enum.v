// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2020 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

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

  // Test: the source is an expression rather than a variable
  int i_expr;
  int i_neg;
  int i_wrap;
  enum_t en_expr;
  enum_t en_neg;
  enum_t en_wrap;
  always @(posedge clk) begin
    en_expr = ELEVEN;
    i_expr = $cast(en_expr, cyc * 2 - 6);
    en_neg = ELEVEN;
    i_neg = $cast(en_neg, -cyc + 26);
    en_wrap = ELEVEN;
    i_wrap = $cast(en_wrap, cyc + 32'hffff_fffa);
    if (cyc == 8) begin
      if (i_expr != 1) $stop;
      if (en_expr != TEN) $stop;
      if (i_neg != 0) $stop;
      if (en_neg != ELEVEN) $stop;
    end
    else if (cyc == 9) begin
      if (i_expr != 0) $stop;
      if (en_expr != ELEVEN) $stop;
    end
    else if (cyc == 10) begin
      if (i_neg != 1) $stop;
      if (en_neg != SIXTEEN) $stop;
    end
    else if (cyc == 11) begin
      if (i_expr != 1) $stop;
      if (en_expr != SIXTEEN) $stop;
      if (i_wrap != 0) $stop;
      if (en_wrap != ELEVEN) $stop;
    end
    else if (cyc == 16) begin
      if (i_neg != 1) $stop;
      if (en_neg != TEN) $stop;
      if (i_wrap != 1) $stop;
      if (en_wrap != TEN) $stop;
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

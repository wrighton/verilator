// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2020 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package castdyn_pkg;
  typedef enum int {PA = 1} pkg_t;
  pkg_t pkg_dst;
  int pkg_calls;
  function automatic int pkg_step();
    ++pkg_calls;
    return 1;
  endfunction
  // Where a form has no place for a temporary here, it evaluates the source more than once
  // verilator lint_off SIDEEFFECT
  function automatic int pkg_default(int status = $cast(pkg_dst, pkg_step()));
    return status;
  endfunction
  // verilator lint_on SIDEEFFECT
endpackage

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

  // A source with a side effect is evaluated once
  int calls;
  function automatic int step();
    ++calls;
    return calls + 9;
  endfunction
  initial begin
    enum_t se;
    int ok;
    ok = $cast(se, step());
    `checkd(se, TEN);
    `checkd(ok, 1);
    `checkd(calls, 1);
    ok = $cast(se, step());
    `checkd(se, ELEVEN);
    `checkd(ok, 1);
    `checkd(calls, 2);
    ok = $cast(se, step());
    `checkd(se, ELEVEN);
    `checkd(ok, 0);
    `checkd(calls, 3);
  end

  // Also a source of a self-determined width, or of a nested $cast, an enum of large values,
  // the task form, a class method, and a random number
  typedef enum int {
    BIG1 = 100,
    BIG2 = 200
  } big_t;
  int more_calls;
  function automatic int step_more();
    ++more_calls;
    return 0;
  endfunction
  function automatic bit step_bit();
    ++more_calls;
    return 1'b1;
  endfunction
  function automatic byte step_byte();
    ++more_calls;
    return 8'd2;
  endfunction
  typedef enum longint {
    NEG = -1,
    POS = 1
  } long_t;
  function automatic byte step_neg();
    ++more_calls;
    return -1;
  endfunction
  class Caster;
    int n;
    function int next();
      ++n;
      return n + 9;
    endfunction
    function int cast_next(output enum_t e);
      return $cast(e, next());
    endfunction
  endclass
  initial begin
    enum_t se;
    enum_t se2;
    big_t bg;
    long_t nl;
    int ok;
    Caster c;
    ok = $cast(se, 9 + step_bit());
    `checkd(se, TEN);
    `checkd(ok, 1);
    `checkd(more_calls, 1);
    ok = $cast(se, 9 + step_byte());
    `checkd(se, ELEVEN);
    `checkd(ok, 1);
    `checkd(more_calls, 2);
    ok = $cast(se, step_bit() ? 10 : 11);
    `checkd(se, TEN);
    `checkd(more_calls, 3);
    ok = $cast(bg, step_more() + 100);
    `checkd(bg, BIG1);
    `checkd(ok, 1);
    `checkd(more_calls, 4);
    ok = $cast(se, $cast(se2, step_more() + 11) + 9);
    `checkd(se, TEN);
    `checkd(se2, ELEVEN);
    `checkd(more_calls, 5);
    $cast(se, step_more() + 16);
    `checkd(se, SIXTEEN);
    `checkd(more_calls, 6);
    // A narrower signed source, extended by its sign
    // verilator lint_off WIDTHEXPAND
    ok = $cast(nl, step_neg() + 0);
    // verilator lint_on WIDTHEXPAND
    `checkd(nl, NEG);
    `checkd(ok, 1);
    `checkd(more_calls, 7);
    // A source with a value in the enum's width other than in its own
    ok = $cast(nl, step_byte() + 8'd255);
    `checkd(nl, NEG);
    `checkd(ok, 0);
    `checkd(more_calls, 8);
    c = new;
    ok = c.cast_next(se);
    `checkd(se, TEN);
    `checkd(ok, 1);
    `checkd(c.n, 1);
    repeat (64) begin
      se = SIXTEEN;
      ok = $cast(se, $urandom % 4 + 9);
      if (ok != 0) `checkd(se == TEN || se == ELEVEN, 1);
      if (ok == 0) `checkd(se, SIXTEEN);
    end
  end

  // Also where evaluated outside a procedure: a default argument, a static initializer of a
  // function and of a module, and a default argument of a package function
  int ctx_calls;
  enum_t ctx_dst;
  function automatic int ctx_step();
    ++ctx_calls;
    return 16;
  endfunction
  // Where a form has no place for a temporary here, it evaluates the source more than once
  // verilator lint_off SIDEEFFECT
  function automatic int ctx_default(int status = $cast(ctx_dst, ctx_step()));
    return status;
  endfunction
  function automatic int ctx_static();
    static int status = $cast(ctx_dst, ctx_step());
    return status;
  endfunction
  // verilator lint_on SIDEEFFECT
  int ctx_module = $cast(ctx_dst, ctx_step());
  initial begin
    `checkd(ctx_module, 1);
    `checkd(ctx_static(), 1);
    ctx_dst = TEN;
    `checkd(ctx_default(), 1);
    `checkd(ctx_dst, SIXTEEN);
    `checkd(castdyn_pkg::pkg_default(), 1);
    `checkd(castdyn_pkg::pkg_dst, castdyn_pkg::PA);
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

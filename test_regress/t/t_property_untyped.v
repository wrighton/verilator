// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2022 Antmicro Ltd
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv, expv) do if ((gotv) !== (expv)) begin \
  $write("%%Error: %s:%0d: got=%0d exp=%0d (%s !== %s)\n", \
         `__FILE__, `__LINE__, (gotv), (expv), `"gotv`", `"expv`"); \
  `stop; \
end while (0)
// verilog_format: on

module t (
    input clk
);

  global clocking @(posedge clk);
  endclocking

  int cyc = 0;
  logic [4:0] val = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    val = ~val;
  end

  property check(cyc_mod_2, untyped expected);
    @(posedge clk) cyc % 2 == cyc_mod_2 |=> val == expected;
  endproperty

  property sampled_values(signal);
    @(posedge clk) ($changed(signal) == $changed(cyc))
    && ($changed_gclk(signal) == $changed_gclk(cyc))
    && ($changing_gclk(signal) == $changing_gclk(cyc))
    && ($falling_gclk(signal) == $falling_gclk(cyc))
    && ($fell(signal) == $fell(cyc))
    && ($fell_gclk(signal) == $fell_gclk(cyc))
    && ($future_gclk(signal) == $future_gclk(cyc))
    && ($past(signal) == $past(cyc))
    && ($past_gclk(signal) == $past_gclk(cyc))
    && ($rising_gclk(signal) == $rising_gclk(cyc))
    && ($rose(signal) == $rose(cyc))
    && ($rose_gclk(signal) == $rose_gclk(cyc))
    && ($sampled(signal) == $sampled(cyc))
    && ($stable(signal) == $stable(cyc))
    && ($stable_gclk(signal) == $stable_gclk(cyc))
    && ($steady_gclk(signal) == $steady_gclk(cyc));
  endproperty

  // Index formals remain untyped until property argument substitution.
  int queue_values[$] = '{0, 1, 2, 3};
  int dynamic_values[] = '{4, 5, 6, 7};

  property queue_index(idx, expected);
    @(posedge clk) queue_values[idx] == expected;
  endproperty

  property dynamic_index(idx, expected);
    @(posedge clk) dynamic_values[idx] == expected;
  endproperty

  assert property (queue_index(cyc % 4, cyc % 4))
  else $stop;

  assert property (dynamic_index(cyc % 4, 4 + cyc % 4))
  else $stop;

  assert property (sampled_values(cyc));

  assert property (check(0, 5'b11111))
  else begin
    // Assertion should pass
    $display("[%0t] Assert failed, but shouldn't", $time);
    $stop;
  end

  // Concatenation of an untyped port takes the width of each instance's actual argument. Each
  // assertion below fails on some ticks, so has a fail action, else its failures would be errors
  // (IEEE 1800-2023 16.14.1)
  int concat_passes[6];
  int inline_passes[6];

  property concat_ones(v);
    @(posedge clk) {v} == '1;
  endproperty

  property concat_pair(v);
    @(posedge clk) {v, v} == 6'b101101;
  endproperty

  property concat_twice(v);
    @(posedge clk) {2{v}} == 4'b1111;
  endproperty

  property concat_chain(w);
    concat_ones(2'(w));
  endproperty

  property concat_typed(bit [1:0] t);
    concat_ones(t);
  endproperty

  property concat_forward(w);
    concat_typed(2'(w));
  endproperty

  property concat_unused(v);
    @(posedge clk) {v} == '1;
  endproperty

  assert property (concat_ones(cyc[2:0])) concat_passes[0]++;
  else;
  assert property (@(posedge clk) {cyc[2:0]} == '1) inline_passes[0]++;
  else;
  assert property (concat_ones(val)) concat_passes[1]++;
  else;
  assert property (@(posedge clk) {val} == '1) inline_passes[1]++;
  else;
  assert property (concat_pair(cyc[2:0])) concat_passes[2]++;
  else;
  assert property (@(posedge clk) {cyc[2:0], cyc[2:0]} == 6'b101101) inline_passes[2]++;
  else;
  assert property (concat_twice(cyc[1:0])) concat_passes[3]++;
  else;
  assert property (@(posedge clk) {2{cyc[1:0]}} == 4'b1111) inline_passes[3]++;
  else;
  assert property (concat_chain(cyc[2:0])) concat_passes[4]++;
  else;
  assert property (@(posedge clk) {2'(cyc[2:0])} == '1) inline_passes[4]++;
  else;
  assert property (concat_forward(cyc[2:0])) concat_passes[5]++;
  else;
  assert property (@(posedge clk) {2'(cyc[2:0])} == '1) inline_passes[5]++;
  else;

  always @(negedge clk)
    if (cyc == 9) begin
      foreach (concat_passes[i]) `checkd(concat_passes[i], inline_passes[i]);
      `checkd(inline_passes[0], 1);
      `checkd(inline_passes[2], 1);
      `checkd(inline_passes[4], 2);
    end

  // Reductions and bit counts of an untyped port use each actual argument's type
  bit signed [6:0] fn_s7;
  bit [64:0] fn_w65;
  int fn_passes[6];
  int fn_inline[6];

  always @(posedge clk) begin
    fn_s7 <= 7'(cyc * 23) - 7'sd40;
    fn_w65 <= {cyc[0], 32'(cyc * 3), 32'(cyc) << 30};
  end

  property fn_countones(w);
    @(posedge clk) $countones(w) > 2;
  endproperty

  property fn_onehot(w);
    @(posedge clk) $onehot(w) || $onehot0(w ^ 1);
  endproperty

  property fn_clog2(w);
    @(posedge clk) $clog2(w) > 4;
  endproperty

  property fn_reduce(w);
    @(posedge clk) &w || ^w || !(|w);
  endproperty

  property fn_chain(w);
    fn_countones(w);
  endproperty

  property fn_unused(w);
    @(posedge clk) $countbits(w, '1) == 1 && ~^w;
  endproperty

  assert property (fn_countones(fn_w65)) fn_passes[0]++;
  else;
  assert property (@(posedge clk) $countones(fn_w65) > 2) fn_inline[0]++;
  else;
  assert property (fn_onehot(fn_s7)) fn_passes[1]++;
  else;
  assert property (@(posedge clk) $onehot(fn_s7) || $onehot0(fn_s7 ^ 1)) fn_inline[1]++;
  else;
  assert property (fn_clog2(fn_w65)) fn_passes[2]++;
  else;
  assert property (@(posedge clk) $clog2(fn_w65) > 4) fn_inline[2]++;
  else;
  assert property (fn_reduce(fn_s7)) fn_passes[3]++;
  else;
  assert property (@(posedge clk) &fn_s7 || ^fn_s7 || !(|fn_s7)) fn_inline[3]++;
  else;
  assert property (fn_reduce(fn_w65)) fn_passes[4]++;
  else;
  assert property (@(posedge clk) &fn_w65 || ^fn_w65 || !(|fn_w65)) fn_inline[4]++;
  else;
  assert property (fn_chain(cyc[2:0])) fn_passes[5]++;
  else;
  assert property (@(posedge clk) $countones(cyc[2:0]) > 2) fn_inline[5]++;
  else;

  always @(negedge clk)
    if (cyc == 9) begin
      foreach (fn_passes[i]) `checkd(fn_passes[i], fn_inline[i]);
      `checkd(fn_inline[0], 6);
      `checkd(fn_inline[2], 7);
      `checkd(fn_inline[4], 5);
    end

  // A cast of an untyped port, and an untyped port given to a typed one, take the actual's type
  int cast_passes[3];
  int cast_inline[3];

  property cast_ones(w);
    @(posedge clk) {2'(w)} == '1;
  endproperty

  property cast_typed(bit [1:0] t);
    @(posedge clk) {t} == '1;
  endproperty

  property cast_to_typed(w);
    cast_typed(2'(w));
  endproperty

  // verilator lint_off WIDTHTRUNC
  property untyped_to_typed(w);
    cast_typed(w);
  endproperty
  // verilator lint_on WIDTHTRUNC

  assert property (cast_ones(cyc[2:0])) cast_passes[0]++;
  else;
  assert property (@(posedge clk) {2'(cyc[2:0])} == '1) cast_inline[0]++;
  else;
  assert property (cast_to_typed(cyc[2:0])) cast_passes[1]++;
  else;
  assert property (@(posedge clk) {2'(cyc[2:0])} == '1) cast_inline[1]++;
  else;
  assert property (untyped_to_typed(cyc[2:0])) cast_passes[2]++;
  else;
  assert property (@(posedge clk) {2'(cyc[2:0])} == '1) cast_inline[2]++;
  else;

  // A type cast of an untyped port, which extends a signed actual argument with its sign
  int scast_passes;
  int scast_inline;

  property scast_neg(w);
    @(posedge clk) int'(w) < 0;
  endproperty

  assert property (scast_neg($signed(cyc[2:0]))) scast_passes++;
  else;
  assert property (@(posedge clk) int'($signed(cyc[2:0])) < 0) scast_inline++;
  else;

  // An untyped port assigned to a typed local variable, or given to a typed function argument,
  // takes that type
  int conv_passes[2];
  int conv_inline;

  function automatic int conv_ones(bit [1:0] x);
    return $countones(x);
  endfunction

  // verilator lint_off WIDTHTRUNC
  property conv_local(w);
    bit [1:0] v;
    @(posedge clk) (1, v = w) ##0 {v} == '1;
  endproperty

  property conv_func(w);
    @(posedge clk) conv_ones(w) == 2;
  endproperty
  // verilator lint_on WIDTHTRUNC

  assert property (conv_local(cyc[2:0])) conv_passes[0]++;
  else;
  assert property (conv_func(cyc[2:0])) conv_passes[1]++;
  else;
  assert property (@(posedge clk) {2'(cyc[2:0])} == '1) conv_inline++;
  else;

  // An untyped port given on to a property with a typed formal left to its default
  int dflt_passes[3];
  int dflt_inline;

  property dflt_named_inner(bit [2:0] a = 3, untyped b);
    @(posedge clk) b != a;
  endproperty

  property dflt_named(w);
    dflt_named_inner(.b(w));
  endproperty

  property dflt_trailing_inner(untyped b, bit [2:0] a = 3);
    @(posedge clk) b != a;
  endproperty

  property dflt_trailing(w);
    dflt_trailing_inner(w);
  endproperty

  property dflt_gap_inner(untyped b, bit [2:0] a = 3, bit c = 0);
    @(posedge clk) b != a || c;
  endproperty

  property dflt_gap(w);
    dflt_gap_inner(w, , 1'b0);
  endproperty

  assert property (dflt_named(cyc[2:0])) dflt_passes[0]++;
  else;
  assert property (dflt_trailing(cyc[2:0])) dflt_passes[1]++;
  else;
  assert property (dflt_gap(cyc[2:0])) dflt_passes[2]++;
  else;
  assert property (@(posedge clk) cyc[2:0] != 3) dflt_inline++;
  else;

  always @(negedge clk)
    if (cyc == 9) begin
      foreach (cast_passes[i]) `checkd(cast_passes[i], cast_inline[i]);
      foreach (dflt_passes[i]) `checkd(dflt_passes[i], dflt_inline);
      `checkd(dflt_inline, 8);
      `checkd(scast_passes, scast_inline);
      `checkd(scast_inline, 4);
      foreach (conv_passes[i]) `checkd(conv_passes[i], conv_inline);
      `checkd(conv_inline, 2);
      `checkd(cast_inline[0], 2);
    end

  // Untyped port of a property declared after a sequence with a typed port
  bit toggle = 0;
  int seq_passes = 0;

  always @(posedge clk) toggle <= ~toggle;

  sequence typed_seq(bit a);
    a ##1 !a;
  endsequence

  property after_typed_seq(x);
    @(posedge clk) 1 |=> x != $past(x);
  endproperty

  assert property (@(posedge clk) toggle |-> typed_seq(toggle));
  assert property (after_typed_seq(toggle)) seq_passes++;

  always @(negedge clk) if (cyc == 9) `checkd(seq_passes, 8);

  bit failure;
  untyped_in_checker check_toggle (toggle, clk, failure);

  always @(posedge clk) begin
    if (cyc == 10) begin
      `checkd(failure, 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

checker untyped_in_checker (input bit sig, input bit clk, output bit failure);
  // Untyped port of a property declared in a checker with typed ports
  property flips(x);
    @(posedge clk) x |=> !x;
  endproperty

  assert property (flips(sig)) else failure = 1'b1;
endchecker

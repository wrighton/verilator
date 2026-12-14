// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
  input clk
);
  int cyc = 0;
  logic a = 1;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 3) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  sequence s_unused(x);
    @(posedge clk) 1;
  endsequence
  sequence s_mixed(x, y);
    @(posedge clk) x == x;
  endsequence
  sequence s_default(x, y = {});
    @(posedge clk) x == x;
  endsequence
  sequence s_override(x, y = {});
    @(posedge clk) x == x ##0 y == y;
  endsequence
  sequence s_inner(w, z);
    @(posedge clk) w == w;
  endsequence
  sequence s_given_on_unused(x, y);
    s_inner(x, y);
  endsequence
  sequence s_inner_first_unused(z, w);
    @(posedge clk) w == w;
  endsequence
  sequence s_given_on_unused_first(x, y);
    s_inner_first_unused(y, x);
  endsequence
  sequence s_in_unused_default(x, ck = x);
    @(posedge clk) 1;
  endsequence

  // An empty queue given only for an unused formal is an unsupported error, so not reported
  // with --bbox-unsup, after which this builds; the used formals are typed by their actuals
  assert property (s_unused({}));
  assert property (s_mixed(a, {}));
  assert property (s_default(a));
  // Instances of other types, then of the same types, so of the same typed copy
  assert property (s_mixed(a, cyc));
  assert property (s_mixed(a, {}));
  // A default empty queue overridden, so not given
  assert property (s_override(a, cyc));
  // Given only on to an unused formal, or to the default of an unused one
  assert property (s_given_on_unused(a, {}));
  assert property (s_given_on_unused_first(a, {}));
  assert property (s_in_unused_default({}));
endmodule

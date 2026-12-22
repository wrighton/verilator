// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  class Cls;
    int x;
  endclass

  typedef struct {int a;} us_t;

  Cls ua[2];
  Cls da[];
  Cls qa[$];
  Cls aa[int];
  Cls wa[*];
  us_t sa[];
  real ra[$];

  initial begin
    // Reduction without 'with' is illegal on non-integral elements
    $display(ua.sum());
    $display(da.product());
    $display(qa.and());
    $display(aa.or());
    $display(wa.xor());
    $display(sa.sum());
    $display(ra.and());
    $display(ra.or());
    $display(ra.xor());
    // Legal
    $display(da.sum() with (item.x));
    $display(ra.sum());
    $display(ra.product());
  end

  // Reduction 'with' expressions must be integral
  initial begin
    int qi[$];
    bit [64:0] wi[int];
    string s;
    $display(qi.sum() with (item == 1 ? s : "b"));
    $display(wi.sum() with (s));
    $display(wi.product() with (s));
    $display(wi.and() with (s));
    $display(wi.or() with (s));
    $display(wi.xor() with (s));
    $display(qi.and() with (real'(item)));
    $display(qa.or() with (item));
    // Legal
    $display(qi.sum() with (real'(item)));
    $display(wi.sum() with (item.index));
  end

  // Handles, once each
  initial begin
    $display(ua.product());
    $display(ua.or());
  end
endmodule

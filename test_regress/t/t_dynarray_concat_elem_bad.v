// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface ifa;
  logic x;
  modport M(input x);
  modport N(input x);
endinterface
interface ifb;
endinterface

module t;
  class Base;
  endclass
  class Sub extends Base;
  endclass
  typedef enum int {
    E0 = 4,
    E1 = 5
  } e_t;
  typedef enum int {
    F0 = 4,
    F1 = 5
  } f_t;
  typedef e_t eq_t[$];
  typedef Base ba_t[int];
  typedef virtual ifa vq_t[$];
  typedef virtual ifa.M vmq_t[$];
  typedef int sx_t[string];
  typedef int wx_t[*];
  typedef Base b2_t[2];
  typedef int iq_t[$];
  typedef Sub sq_t[$];
  iq_t qq[$];
  int qqn[$][$];
  int fqq[$][2];
  int aqq[$][int];
  int wqq[$] [*];
  sq_t sqq[$];
  bit [31:0] u32[2];
  logic [31:0] l22[2][2];
  bit [7:0] b8[2];
  logic signed [12:0] s13[2];
  logic [15:0] l16q[$][$];
  int i22[2][2];
  byte y22[2][2];
  int aa[int];
  int wa[*];
  longint wl[*];
  bit [7:0] ba[int];
  int f3[3];
  int fa[2];
  Base bfa[2];
  eq_t eqq[$];
  f_t ffa[2];
  int fqq3[$][$][2];
  int i23[2][3];
  int sa[string];
  ba_t baq[$];
  Sub sa1[int];
  vq_t vqq[$];
  virtual ifb vb[2];
  virtual ifa.M vm[2];
  virtual ifa.N vn[2];
  virtual ifa va[2];
  vmq_t vmqq[$];
  virtual ifa vqd[$][$];
  sx_t sxq[$];
  wx_t wxa[1];
  wx_t wxq[$];
  int wa1[1][*];
  int sqn[$][string];
  int aq2[2][int];
  int aqs[$][int];
  b2_t b2q[$];
  Sub sfa[2];

  initial begin
    // Warning: elements not equivalent, but of the same width
    qq = {u32};
    qqn = {u32};
    // Warning: an associative array is assignable only to an associative array
    qq = {aa};
    qqn = {wa};
    // Warning: elements of the item's elements not equivalent, but of the same width
    qqn = {l22};
    // Warning: an enum is equivalent only to itself
    eqq = {ffa};
    // Warning: a modport is part of an interface handle's type
    vqd = {vm};
    // Bad: neither an element nor an array of elements
    qq = {b8};
    qqn = {b8};
    qq = {ba};
    fqq = {f3};
    fqq = {aa};
    aqq = {fa};
    wqq = {wl};
    sqq = {bfa};
    l16q = {s13};
    qq = {i22, b8};
    qqn = {y22};
    fqq3 = {i23};
    aqq = {sa};
    baq = {sa1};
    vqq = {vb};
    vqq = {vm};
    vmqq = {va};
    vmqq = {vn};
    sxq = {wxa};
    sqn = {wa1};
    sxq = {wa};
    wxq = {sa};
    qqn = {aq2};
    qqn = {aqs};
    b2q = {sfa};
  end
endmodule

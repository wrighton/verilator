// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  class Cls;
  endclass

  typedef int r22_t[2][2];
  typedef int r2_t[2];
  typedef int iq_t[$];
  r22_t fe2[2];
  r2_t f2[2];
  iq_t fq[2];
  int vq[2][$];
  int vd[2][];
  byte bq[$];
  byte b2[2];

  initial begin
    // Arrays of arrays whose rows are not of the element's row type
    fe2 = {vq, vq};
    fe2 = {vd, vd};
    // Arrays of elements of another type, for elements that are arrays
    f2 = {bq, bq};
    fq = {b2, b2};
  end

  initial begin
    typedef int aq_t[$];
    typedef int ai_t[int];
    typedef int as_t[string];
    aq_t aq[1];
    ai_t ai[1];
    as_t as[1];
    int aa[int];
    int wa[*];
    int sa[string];
    int q[$];
    int d[];
    // An associative array is assignable only to an associative array of the same index type
    aq = {aa};
    aq = {wa};
    ai = {q};
    ai = {d};
    ai = {sa};
    as = {aa};
  end

  initial begin
    typedef int iq_t[$];
    iq_t q1[1];
    Cls c;
    // A class handle is not an array, for an element that is an array
    q1 = {c};
  end

  initial begin
    typedef int iq_t[$];
    iq_t fq[2];
    int fa[2];
    // Too few elements, with an item as an element that is not supported
    fq = {fa};
  end

  initial begin
    typedef enum bit [6:0] {EA = 7'd13} e_t;
    typedef enum bit [6:0] {EB = 7'd13} f_t;
    typedef e_t eq_t[$];
    typedef bit [6:0] bq7_t[$];
    eq_t eq[1];
    bq7_t bq7[1];
    bit [6:0] d7[];
    e_t de[];
    f_t df[];
    // An array element type that is an enum is equivalent only to the same enum
    eq = {d7};
    eq = {df};
    bq7 = {de};
  end
endmodule

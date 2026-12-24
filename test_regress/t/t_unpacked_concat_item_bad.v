// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class ClsB;
endclass

class ClsD extends ClsB;
endclass

module t;
  int a;
  int n;
  int q[$];
  int r[$];
  byte b8;
  shortint shq[$];
  initial begin
    // A replication count that is not constant (IEEE 1800-2023 11.4.12.1)
    r = {5, {n{a}}};
    r = {5, {n{q}}};
    // Braces wider than the element, warned once
    shq = {{b8, b8, b8}, 2};
  end

  initial begin
    ClsB bq[$];
    ClsD dq[$];
    ClsB bh[1];
    ClsD dh[1];
    ClsD dh2[2];
    // An array of a base class as an item for elements of a derived class
    dq = {bq};
    // For a fixed-size target, arrays of a base class for elements of a derived class
    dh2 = {bh, bh};
  end

  initial begin
    typedef ClsB bq_t[$];
    typedef ClsD dq_t[$];
    ClsB bq[$];
    ClsD dq[$];
    ClsB b;
    bq_t bqq[$];
    dq_t dqq[$];
    bit sel;
    // Braces beside an operand that is an array of another class
    bq = {sel ? dq : {b, b}, b};
    bqq = {sel ? dq : {b}};
    // Braces holding arrays of arrays of another class
    dqq = {{bqq}, dq};
    bqq = {{dqq}, bq};
  end

  initial begin
    typedef ClsD dq_t[$];
    ClsB bq[$];
    ClsD dq[$];
    ClsD d;
    int r[$];
    int iq[$];
    dq_t dqq[$];
    // Braces holding an array of a base class, for elements of a derived class
    dq = {{bq}, d};
    // Braces holding arrays of class handles, for elements of another type
    r = {{dq}, 5};
    dqq = {{iq}, dq};
  end

  initial begin
    typedef enum bit [2:0] {EA = 3'd1} e_t;
    typedef enum bit [2:0] {FX = 3'd5} f_t;
    bit [2:0] esrc[1];
    f_t fsrc[1];
    e_t edst[2];
    typedef bit [2:0] r_t[2];
    e_t erows[2][2];
    r_t rdst[3];
    // For a fixed-size target of enums, an array of elements of the enum's base type, or of
    // another enum
    edst = {esrc, EA};
    edst = {fsrc, EA};
    // For rows of the enum's base type, rows of enums, whose elements are not equivalent
    rdst = {erows, r_t'{3'd3, 3'd4}};
  end

  initial begin
    typedef int iq_t[$];
    typedef int da_t[];
    typedef struct {int a;} us_t;
    iq_t fq2[2];
    int q[$];
    int x;
    bit s;
    string sv;
    da_t df[2];
    da_t dd;
    us_t uf[2];
    us_t us;
    // For a fixed-size target of queues, dynamic arrays or unpacked structures, singular
    // values, which are not assignable to them
    fq2 = {x, q};
    fq2 = {1, q};
    fq2 = {64'd5, q};
    fq2 = {x + 1, q};
    fq2 = {s ? x : x, q};
    fq2 = {sv, q};
    df = {x, dd};
    uf = {x, us};
    // A conditional of a singular value and braces, typed by its operands
    fq2 = {s ? x : {x}, q};
    fq2 = {s ? 5 : {7}, q};
  end

  initial begin
    int fa[2];
    int d[];
    int q[$];
    int x;
    bit s;
    int f3[3];
    int q2[$];
    int d2[];
    // Braces in a conditional operand beside an array of the elements that is not of the kind
    // of the target, so taking the type of the item, or for a fixed-size target an element's
    f3 = {s ? fa : {x, x}, x};
    f3 = {s ? fa : {1, 2}, 3};
    q2 = {s ? fa : {x, x}, x};
    q2 = {s ? {x, x} : fa, x};
    q2 = {s ? d : {x, x}, x};
    d2 = {s ? fa : {x, x}, x};
    d2 = {s ? q : {x, x}, x};
  end

  initial begin
    typedef enum bit [2:0] {EA = 3'd1} e_t;
    e_t erows[int][0:1];
    bit [2:0] target[2][int][1:0];
    // Rows of enums, in the other direction, whose elements are not equivalent
    target = {erows, erows};
  end

  initial begin
    int rows[$][0:1];
    int row[0:1];
    int target[2][$][1:0];
    // An assignment pattern without a type, beside rows in the other direction
    target = {rows, '{row}};
    target = {'{row, row}, rows};
  end
endmodule

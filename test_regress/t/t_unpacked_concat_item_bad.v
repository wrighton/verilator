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
endmodule

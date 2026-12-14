// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int q[$];
  int q2[$];
  int fd[3:1];
  int r[$];
  int d[];
  bit sel;
  bit sel2;
  initial begin
    // Braces in a conditional operand are a vector or string concatenation
    // (IEEE 1800-2023 10.10.2), so cannot hold an unpacked array
    r = {sel ? {q, 8'd1} : q};
    d = {sel ? {q, 8'd1} : q, 5};
    r = {sel ? {q, q2} : q};
    r = {sel ? {fd, 8'd1} : q};
    r = {sel ? q : {q, 8'd1}};
    r = {sel ? (sel2 ? {q, 8'd1} : q) : q};
  end

  initial begin
    byte qb[$];
    // Operands of nested conditionals that are arrays of different element types, which are not
    // equivalent (IEEE 1800-2023 11.4.11)
    r = {sel ? (sel2 ? qb : {32'd1, 32'd2}) : q, 5};
    r = {sel ? {32'd1, 32'd2} : (sel2 ? qb : q), 5};
    r = {sel ? qb : {8'd1, 8'd2}, 5};
  end

  initial begin
    typedef int iq_t[$];
    iq_t iqq[$];
    // Braces beside an element, in a conditional that is not the only item, which takes the
    // array type
    iqq = {sel ? q : {32'd1, 32'd2}, iq_t'{5}};
  end

  initial begin
    byte qb[$];
    // As the only item, beside an array of elements of another type
    r = {sel ? qb : {8'd1, 8'd2}};
  end
endmodule

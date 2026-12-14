// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  localparam int Z = 0;
  int a;
  int q[$];
  int r[$];
  typedef int iq_t[$];
  iq_t iqq[$];
  iq_t xq;
  string sq[$];
  bit sel;
  int n;
  initial begin
    // Braces replicating an integral value no times, or an array other than once, as an item
    // An unpacked array concatenation has no replication (IEEE 1800-2023 10.10.1)
    r = {5, {0{a}}};
    r = {5, {2{q}}};
    r = {5, {Z{a}}};
    r = {{0{"x"}}, 5};
    iqq = {{2{q}}, xq};
    // A string replication of an operand that is not a string (IEEE 1800-2023 6.16)
    sq = {{0{"x", 8'h21}}, "y"};
    sq = {{0{{"x", 8'h21}}}, "y"};
    // A string replication for an element that is not a string
    r = {{0{{sq[0]}}}, 5};
    // A replication as a conditional operand beside an unpacked array
    r = {sel ? q : {2{32'd1, 32'd2}}, 5};
    r = {sel ? q : {n{32'd1, 32'd2}}, 5};
  end
endmodule

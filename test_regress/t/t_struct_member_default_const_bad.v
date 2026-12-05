// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Default member values of unpacked structures reading what is not a constant (IEEE 1800-2023
// 7.2.2)

package pkg;
  const bit [7:0] K = 8'd7;
  bit [7:0] V = 8'd8;
endpackage

class C;
  static const bit [7:0] SK = 8'd1;
  bit [7:0] p = 8'd2;
  // Bad: a const or other property is not a constant
  typedef struct {
    bit [7:0] sk = SK;
    bit [7:0] pp = p;
  } c_t;
  c_t cs;
endclass

// Bad: package variables, constant or not, and functions not constant
typedef struct {
  bit [7:0] k = pkg::K;
  bit [7:0] v = pkg::V;
  bit [7:0] r = 8'($urandom);
  bit [7:0] m = 8'($time);
  bit [7:0] x = 8'($c("7"));
} s_t;

module t;
  s_t s;
  C c;
endmodule

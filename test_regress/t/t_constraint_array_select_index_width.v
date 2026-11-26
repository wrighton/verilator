// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The index of an array with a negative low bound, which a constraint extends before taking
// the low bound off, is reported as wide as written: not of 32 bits or less, but of 40 and 64

class Cls;
  bit [6:0] lut[-2:3];
  byte sb;
  bit [31:0] u32;
  bit [39:0] u40;
  bit [63:0] u64;
  rand bit [6:0] a, b, c, d;
  constraint c_lut {
    a == lut[sb];
    b == lut[u32];
    c == lut[u40];
    d == lut[u64];
  }
endclass

module t;
  Cls o = new;
endmodule

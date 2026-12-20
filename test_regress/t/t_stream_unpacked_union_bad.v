// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An untagged unpacked union streams as its first-declared member, here a real
// (IEEE 1800-2023 11.4.14.1)

module t;

  typedef union {
    real f;
    longint l;
  } ur_t;

  initial begin
    ur_t ur;
    bit [3:0] c;
    bit [67:0] r;
    bit [63:0] r64;
    r = {>>{ur, c}};
    r64 = {>>{ur}};
  end

endmodule

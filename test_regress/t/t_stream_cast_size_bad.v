// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef byte byte_q_t[$];
  typedef shortint short_q_t[$];
  byte_q_t bq;
  short_q_t sq;
  initial begin
    // Not a whole number of the elements of the cast's type (IEEE 1800-2023 6.24.3)
    bq = byte_q_t'(12'habc);
    sq = short_q_t'(24'habcdef);
    bq = byte_q_t'({<<4{12'habc}});
    // A whole number
    bq = byte_q_t'(16'habcd);
    sq = short_q_t'(32'habcdef01);
    $stop;
  end
endmodule

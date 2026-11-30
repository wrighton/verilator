// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  bit [8191:0] src_d[];
  bit dst_q[$];
  initial begin
    // A stream of 2**31 + 8192 bits is more one-bit elements than a queue can hold
    src_d = new[262145];
    dst_q = {<<32'hffff_ffff{src_d}};
    if (dst_q.size() != 0) $stop;
    $stop;
  end
endmodule

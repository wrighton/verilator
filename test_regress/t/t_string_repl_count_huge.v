// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  // A string replication whose result is longer than memory can hold fails at once
  initial begin
    longint n;
    string r;
    n = 64'h1 << 62;
    if ($test$plusargs("small")) n = 1;
    r = {n{"abcd"}};
    $display("len=%0d", r.len());
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

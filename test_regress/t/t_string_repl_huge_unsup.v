// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  string r;
  initial begin
    // A folded string replication of a non-empty string by a count of 2**32 or more
    r = {64'h1_0000_0000{"ab"}};
    r = {65'h1_0000_0000_0000_0000{"ab"}};
  end
endmodule

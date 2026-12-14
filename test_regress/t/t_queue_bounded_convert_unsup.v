// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int src[$][2][$];
  int dst[$][2][$:1];
  assign dst = src;
  initial begin
    int psrc[][3][$:3];
    int pdst[][3][$:1];
    pdst = psrc;
  end
endmodule

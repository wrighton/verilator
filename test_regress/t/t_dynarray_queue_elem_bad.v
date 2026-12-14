// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int src[][];
  int dst[][$:1];
  int asrc[int][];
  int adst[int][$:1];
  int qsrc[$][$];
  int qdst[$][];
  initial begin
    dst = src;
    adst = asrc;
    qdst = qsrc;
  end
endmodule

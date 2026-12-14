// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int fqq[$][2];
  int d[];
  int q[$];
  int rqq[$][$][0:1];
  int rq[$][1:0];
  int rq2[2][$][1:0];

  initial begin
    fqq = {d};
    fqq = {q};
    rqq = {rq};
    rqq = {rq2};
  end
endmodule

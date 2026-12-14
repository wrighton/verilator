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

  // Also as arguments, in and out
  function automatic int fin(int x[][$:1]);
    return x.size();
  endfunction
  function automatic int fain(int x[int][$:1]);
    return x.size();
  endfunction
  task automatic tout(output int x[][]);
    x = new[1];
  endtask
  initial begin
    int n;
    n = fin(src);
    n = fain(asrc);
    tout(dst);
  end

  // Elements of other types, with queues of other bounds within a fixed-size array
  int esrc[][2][$];
  string edst[][2][$:1];
  initial edst = esrc;
endmodule

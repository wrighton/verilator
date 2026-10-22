// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Hierarchical paths into a recursive module through generate loops (IEEE 1800-2023 23.6, 27.6),
// with and without a named block around the loop.
module r #(
    int N = 2
) (
    output int d
);
  int v;
  initial v = N * 10;
  if (N > 0) begin : h
    for (genvar i = 0; i < 2; i++) begin : g
      r #(N - 1) u (.d());
    end
  end
  assign d = N;
endmodule

module s #(
    int N = 2
) (
    output int d
);
  int v;
  initial v = N * 10;
  for (genvar i = 0; i < N; i++) begin : g
    s #(N - 1) u (.d());
  end
  assign d = N;
endmodule

module t;
  int d, e;
  r #(2) x (.d);
  s #(2) y (.d(e));
  initial begin
    #1;
    `checkd(x.h.g[1].u.v, 10);
    `checkd(x.h.g[0].u.h.g[1].u.v, 0);
    `checkd(x.h.g[1].u.h.g[0].u.d, 0);
    `checkd(y.g[1].u.v, 10);
    `checkd(y.g[1].u.g[0].u.v, 0);
    `checkd(y.g[0].u.d, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

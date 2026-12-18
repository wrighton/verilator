// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  wand [7:0] d;
endinterface
interface ifc_one;
  wand [7:0] d;
endinterface

// A module of each instance, driving two interface instances through ports
module drv #(
    parameter int K = 0
) (
    ifc a,
    ifc b,
    input logic [7:0] v
);
  assign a.d = v ^ 8'(K);
  assign b.d = v | 8'(K);
endmodule

// The same through a module passing its ports on
module wrp #(
    parameter int K = 0
) (
    ifc a,
    ifc b,
    input logic [7:0] v
);
  drv #(
      .K(K)
  ) u (
      a,
      b,
      v
  );
endmodule

// A module of each instance, the only driver of one interface instance
module one #(
    parameter int K = 0
) (
    ifc_one a,
    input logic [7:0] v
);
  assign a.d = v + 8'(K);
endmodule

module t;
  localparam int N = 512;
  logic [7:0] v = 8'h5a;
  ifc i[N] ();
  // Test: each interface instance driven by two of many modules, in a ring, and each of others
  // by one
  ifc_one s[N] ();
  for (genvar j = 0; j < N; ++j) begin : g
    one #(
        .K(j)
    ) us (
        s[j],
        v
    );
    wrp #(
        .K(j)
    ) u (
        i[j],
        i[(j+1)%N],
        v
    );
  end
  // Test: one more driver of an instance, through a path down from this module
  assign g[0].u.u.a.d = 8'hff;
  initial begin
    #1;
    `checkh(i[0].d, (8'h5a ^ 8'(0)) & (8'h5a | 8'(N - 1)));
    `checkh(i[7].d, (8'h5a ^ 8'(7)) & (8'h5a | 8'(6)));
    `checkh(i[300].d, (8'h5a ^ 8'(300)) & (8'h5a | 8'(299)));
    `checkh(i[N-1].d, (8'h5a ^ 8'(N - 1)) & (8'h5a | 8'(N - 2)));
    `checkh(s[5].d, 8'h5a + 8'(5));
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

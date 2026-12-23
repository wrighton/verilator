// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers of an interface net of an interface instance in a generate block, written by
// several instances of one module bound to it by its dotted name, each keep their own value
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  tri w;
endinterface

module A (
    ifc p,
    input logic e,
    input logic v
);
  assign p.w = e ? v : 1'bz;
endmodule

module H (
    input logic [2:0] e,
    input logic [2:0] v,
    output logic o
);
  for (genvar g = 0; g < 2; ++g) begin : gb
    ifc u ();
  end
  assign gb[1].u.w = e[0] ? v[0] : 1'bz;
  A a1 (
      gb[1].u,
      e[1],
      v[1]
  );
  A a2 (
      gb[1].u,
      e[2],
      v[2]
  );
  assign o = gb[1].u.w;
endmodule

module t;
  logic [2:0] e, v;
  logic o;
  H h (
      e,
      v,
      o
  );
  initial begin
    for (int i = 0; i < 3; ++i) begin
      for (int b = 0; b < 2; ++b) begin
        e = 3'(1 << i);
        v = b[0] ? 3'b111 : 3'b000;
        #1;
        `checkh(o, b[0]);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__, `__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module leaf (
    input wire x
);
endmodule

// An inout port passed through a net to an instance's input
module mid (
    inout wire p,
    output wire o
);
  wire [1:0] x;
  assign x[0] = p;
  wire fwd = p;
  leaf f (.x(fwd));
  assign o = x[0];
endmodule

module relay (
    output wire result
);
  wire n;
  mid m (
      .p(n),
      .o(result)
  );
endmodule

module t;
  bit d = 1'b0;
  wire o;
  relay r (.result(o));
  // The nets connected through the port are written through hierarchical references
  assign r.m.x[1] = d;
  assign r.n = d;

  initial begin
    #1;
    `checkh(o, 1'b0);
    `checkh(r.m.f.x === 1'bz, 1'b0);
    d = 1'b1;
    #1;
    `checkh(o, 1'b1);
    `checkh(r.m.f.x === 1'bz, 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// DESCRIPTION: Verilator: Verilog Test module
//
// Tristate drivers of interface nets through interface ports of modules, bound to interface
// instances in each instance: sharing a contribution slot where no two write one interface
// instance, through ports of the modules above too, and not where they do, nor through a path
// of more than a port, as an interface instance in one bound to a port
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface sif;
  // Pulled up, so an undriven net reads 1
  tri1 d;
endinterface

module A (
    sif p,
    input logic e,
    input logic v
);
  assign p.d = e ? v : 1'bz;
endmodule

module B (
    sif q,
    input logic e,
    input logic v
);
  assign q.d = e ? v : 1'bz;
endmodule

module C (
    sif q,
    input logic e,
    input logic v
);
  assign q.d = e ? v : 1'bz;
endmodule

module D (
    sif q,
    input logic e,
    input logic v
);
  assign q.d = e ? v : 1'bz;
endmodule

// Through a port of this module to an instance of A
module W (
    sif r,
    input logic e,
    input logic v
);
  A a (
      r,
      e,
      v
  );
endmodule

interface outer;
  sif in1 ();
endinterface
// Through the interface instance in the one bound to its port
module N (
    outer o,
    input logic e,
    input logic v
);
  assign o.in1.d = e ? v : 1'bz;
endmodule
module A2 (
    sif p,
    input logic e,
    input logic v
);
  assign p.d = e ? v : 1'bz;
endmodule
module t;
  logic [7:0] e = 0;
  logic [7:0] v = 0;
  sif u0 ();
  sif u1 ();
  sif u2 ();
  // u0 from both A and B, u1 from B and C, u2 from A through W and D: those of A and C may
  // share a slot, and of B and D
  A a0 (
      u0,
      e[0],
      v[0]
  );
  B b0 (
      u0,
      e[1],
      v[1]
  );
  B b1 (
      u1,
      e[2],
      v[2]
  );
  W w2 (
      u2,
      e[3],
      v[3]
  );
  C c1 (
      u1,
      e[4],
      v[4]
  );
  D d2 (
      u2,
      e[5],
      v[5]
  );
  // uo.in1 from N through a path of two names, and from A2 bound to it
  outer uo ();
  N n3 (
      uo,
      e[6],
      v[6]
  );
  A2 a3 (
      uo.in1,
      e[7],
      v[7]
  );
  initial begin
    #1;
    `checkh({u0.d, u1.d, u2.d, uo.in1.d}, 4'b1111);
    // Each driver alone, of 0
    for (int i = 0; i < 8; ++i) begin
      e = 8'b1 << i;
      #1;
      `checkh({u0.d, u1.d, u2.d, uo.in1.d},
              i < 2 ? 4'b0111 : i == 2 || i == 4 ? 4'b1011 : i < 6 ? 4'b1101 : 4'b1110);
    end
    // All, of 0, and of 1
    e = 8'b11111111;
    #1;
    `checkh({u0.d, u1.d, u2.d, uo.in1.d}, 4'b0000);
    v = 8'b11111111;
    #1;
    `checkh({u0.d, u1.d, u2.d, uo.in1.d}, 4'b1111);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

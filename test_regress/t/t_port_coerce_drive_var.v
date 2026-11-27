// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); $stop; end while(0);

`ifdef GEN
`define I g.i
`define R g.r
`else
`define I i
`define R r
`endif

interface ifc (
    input logic clk,
    input logic a,
    input logic [3:0] b,
    input logic [3:0] c
);
  clocking cb @(posedge clk);
    output a, b, c;
  endclocking
endinterface

module sub (
    output logic x
);
  assign x = 1'bz;
endmodule

module rd (
    input logic [3:0] y,
    output logic [3:0] o
);
  assign o = y;
endmodule

module t;
  logic clk = 0;
  always #5 clk = ~clk;

  // No initial value; driven only by an instance output port
  logic a;
  // No initial value; driven only by a continuous assignment
  logic [3:0] b;
  assign b = 4'bz;
  // Concatenation actual: one part driven by an output port, one by an assignment
  logic c1;
  logic [2:0] c0;
  assign c0 = 3'bz;

  logic [3:0] o;

`ifdef GEN
  if (1) begin : g
`endif
    sub s (.x(a));
    sub s1 (.x(c1));
    ifc i (.clk(clk), .a(a), .b(b), .c({c1, c0}));
    // Another input port connected to the same variable
    rd r (.y(b), .o(o));
`ifdef GEN
  end
`endif

  initial begin
    for (int n = 0; n < 6; ++n) begin
      @(`I.cb);
      `I.cb.a <= n[0];
      `I.cb.b <= 4'(n * 3 + 1);
      `I.cb.c <= 4'(15 - n * 2);
      @(negedge clk);
      `checkh(a, n[0]);
      `checkh(b, 4'(n * 3 + 1));
      `checkh(o, 4'(n * 3 + 1));
      `checkh({c1, c0}, 4'(15 - n * 2));
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

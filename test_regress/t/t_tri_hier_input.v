// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An input port driven across hierarchy, with z where its writers are off, is resolved with
// the port's connection: read in its module and across hierarchy

module dut (
    input logic [3:0][7:0] x,
    output logic [3:0][7:0] y
);
  assign y = x;
endmodule

// Drives each element of the port of the module it is bound into
interface elems;
  bit active = 0;
  logic [3:0][7:0] v = '1;
  for (genvar p = 0; p < 4; p++) begin : g
    assign dut.x[p] = active ? v[p] : 'z;
  end
endinterface

bind dut elems u_elems ();

module sub (
    input logic [7:0] x,
    output logic [7:0] y
);
  assign y = x;
endmodule

module t;
  logic [3:0][7:0] a = 32'h01020304;
  logic [3:0][7:0] y;
  dut d (
      .x(a),
      .y(y)
  );

  // Instances driven by this module, one of two, and one connected to z
  logic [7:0] b = 8'h5a;
  logic [7:0] y1, y2, y3;
  logic en = 0;
  logic [7:0] w = 8'h5a;
  sub s1 (
      .x(b),
      .y(y1)
  );
  sub s2 (
      .x(b),
      .y(y2)
  );
  sub s3 (
      .x('z),
      .y(y3)
  );
  assign s1.x = en ? w : 'z;
  assign s3.x[5:2] = en ? w[5:2] : 'z;

  initial begin
    #1;
    `checkh(y, 32'h01020304);
    `checkh(d.x, 32'h01020304);
    `checkh(y1, 8'h5a);
    `checkh(y2, 8'h5a);
    // Drivers on, agreeing with the connections
    d.u_elems.v = 32'h01020304;
    d.u_elems.active = 1;
    en = 1;
    #1;
    `checkh(y, 32'h01020304);
    `checkh(y1, 8'h5a);
    `checkh(y2, 8'h5a);
    `checkh(y3[5:2], 4'h6);
    // Off again, the connections changing
    d.u_elems.active = 0;
    en = 0;
    a = 32'h0a0b0c0d;
    b = 8'h33;
    #1;
    `checkh(y, 32'h0a0b0c0d);
    `checkh(d.x, 32'h0a0b0c0d);
    `checkh(y1, 8'h33);
    `checkh(y2, 8'h33);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Forces and releases of interfaces' ports in tasks only, of shapes reported as unsupported under
// a force elsewhere, build where no value read depends on what is not supported

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc (
    inout wire [7:0] p
);
  task set_p();
    force p = 8'h5a;
  endtask
  task free_p();
    release p;
  endtask
endinterface

interface plain_ifc (
    inout wire [7:0] q
);
  task set_q();
    force q = 8'h5a;
  endtask
  task free_q();
    release q;
  endtask
endinterface

// Drives the port through the interface reference
module driver (
    ifc x
);
  logic oe = 0;
  assign x.p = oe ? 8'h33 : 'z;
endmodule

module t;
  wire [7:0] n;
  wire [7:0] hi;
  wire [7:0] lo;
  logic [7:0] d = 8'h49;
  logic [7:0] expected = 8'h49;
  wire [7:0] plain;
  plain_ifc i_plain (.q(plain));
  assign plain = d;
  assign n = d;
  assign hi = 8'hc0;
  assign lo = 8'h0f;

  ifc i_driven (.p(n));
  driver u_driver (.x(i_driven));
  ifc i_joined (.p({hi[7:4], lo[3:0]}));

  initial begin
    #1;
    `checkh(n, 8'h49);
    force n = 8'h1e;
    #1;
    `checkh(n, 8'h1e);
    release n;
    i_driven.free_p();  // Not forced any more
    #1;
    `checkh(n, 8'h49);
    i_joined.free_p();
    #1;
    `checkh(lo, 8'h0f);
    `checkh(hi, 8'hc0);
    if (d == 0) i_joined.set_p();
    if (i_plain.q !== expected) `stop;  // Not a constant
    i_plain.set_q();
    i_plain.free_q();
    #1;
    if (i_plain.q !== expected) `stop;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

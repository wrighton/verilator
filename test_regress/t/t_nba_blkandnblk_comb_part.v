// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkh(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);

// A variable written by combinational logic in a part no nonblocking assignment updates, and
// by a blocking assignment in an always procedure in the part a nonblocking assignment from
// another process updates: the procedure is still kept from being combinational, and the
// nonblocking update in the same time step comes last (IEEE 1800-2023 4.9.3, 4.9.4). Also when
// the combinational logic writes its part of a member of an interface through a virtual
// interface, which may select any instance, and when the always procedure itself writes
// overlapping parts.
interface ifc;
  logic [1:0] x;
endinterface

module t;
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic c = 0;
  logic d = 0;
  logic [1:0] v;
  logic [1:0] u;
  ifc i0 ();
  ifc i1 ();
  virtual ifc vh = i1;
  int checks = 0;

  always @* v[0] = c;
  always @(a) v[1] = a;
  always @(posedge clk) v[1] <= d;
  always @* vh.x[0] = c;
  always @(a) i0.x[1] = a;
  always @(posedge clk) i0.x[1] <= d;
  always @(a) begin
    u = 2'b00;
    u[1] = a;
  end
  always @(posedge clk) u[1] <= d;

  task automatic check(logic [1:0] exp, string what);
    `checkh(v, exp);
    `checkh(u, {exp[1], 1'b0});
    `checkh(i0.x[1], exp[1]);
    `checkh(i1.x[0], exp[0]);
    ++checks;
  endtask

  initial begin
    #STEP;
    a = 1;
    c = 1;
    #STEP;
    check(2'b11, "blocking");
    a = 0;  // Blocking write in the active region
    d = 1;
    clk = 1;  // Nonblocking update later in the same time step
    #STEP;
    check(2'b11, "nonblocking after blocking in one time step");
    clk = 0;
    c = 0;
    #STEP;
    check(2'b10, "combinational");
    `checkd(checks, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

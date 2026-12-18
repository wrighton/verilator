// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Under a force of an interface's port, nets and ports it reaches in other modules, compared
// only with variables, with no constant compared beside that would form their enable; and
// $isunknown of them (IEEE 1800-2023 11.4.5, 20.9)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc (
    inout wire [3:0] p
);
endinterface

module monitor (
    ifc x
);
  wire [3:0] y;
  wire [3:0] unknown;
  assign y = x.p;
  assign unknown = x.p;
endmodule

module leaf (
    input wire [3:0] a,
    input wire [3:0] b
);
  wire [3:0] k;
  assign k = a;
endmodule

module dut (
    input wire [3:0] a,
    input wire [3:0] b,
    input wire [3:0] c
);
  wire [3:0] k;
  assign k = a;
  leaf u_leaf (
      .a(b),
      .b(c)
  );
endmodule

module t;
  wire [3:0] n;
  wire [3:0] other;
  logic oe = 1;
  logic [3:0] data = 4'h7;
  logic [3:0] expected = 4'h7;

  ifc i (.p(n));
  monitor u_mon (.x(i));
  dut u_dut (
      .a(n),
      .b(n),
      .c(n)
  );
  // Another instance, not on the net
  dut u_other (
      .a(other),
      .b(other),
      .c(other)
  );
  assign n = oe ? data : 'z;
  assign other = ~data;

  int calls;
  task check(input logic same, input logic z);
    ++calls;
    `checkd(u_mon.y === expected, same);
    `checkd(u_mon.y !== expected, !same);
    `checkd(u_dut.b === expected, same);
    `checkd(expected !== u_dut.k, !same);
    `checkd(u_dut.u_leaf.a === expected, same);
    `checkd(u_dut.u_leaf.k !== expected, !same);
    `checkd($isunknown(n), z);
    `checkd($isunknown(u_mon.unknown), z);
    `checkd($isunknown(u_dut.u_leaf.b), z);
    `checkd(u_other.b === expected, 1'b0);
  endtask

  initial begin
    #1;
    check(1, 0);
    force i.p = 4'h2;
    #1;
    check(0, 0);
    expected = 4'h2;
    #1;
    check(1, 0);
    force i.p = 4'b0z10;
    #1;
    check(0, 1);  // The value of a z bit is 0 here
    release i.p;
    expected = 4'h7;
    #1;
    check(1, 0);
    oe = 0;
    expected = 4'h0;
    #1;
    check(0, 1);
    `checkd(calls, 6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

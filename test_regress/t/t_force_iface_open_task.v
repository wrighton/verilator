// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%b exp=%b\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// Forcing an open interface inout port that has a local driver, from a task of the
// interface and from a task of a module receiving the interface (IEEE 1800-2023 10.6.2)
interface ifc (
    inout wire [7:0] p
);
  logic [7:0] dv;
  logic de;
  assign p = de ? dv : 'z;
  task automatic frc();
    force p[7] = 1'b1;
  endtask
  task automatic rel();
    release p;
  endtask
endinterface

module user (
    ifc x
);
  task automatic frc();
    force x.p[0] = 1'b1;
  endtask
  task automatic rel();
    release x.p;
  endtask
endmodule

module t;
  ifc i (.p());
  ifc j (.p());
  user u (.x(j));
  initial begin
    i.de = 1'b1;
    i.dv = 8'h24;
    j.de = 1'b1;
    j.dv = 8'h24;
    #1;
    i.frc();
    u.frc();
    #1;
    `checkb(i.p, 8'ha4);
    `checkb(j.p, 8'h25);
    i.dv = 8'h00;
    j.dv = 8'h00;
    #1;
    `checkb(i.p, 8'h80);
    `checkb(j.p, 8'h01);
    i.rel();
    u.rel();
    #1;
    `checkb(i.p, 8'h00);
    `checkb(j.p, 8'h00);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

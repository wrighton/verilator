// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Clocking block drives of values with 'z bits into nets: the bits driven 'z are 'z, until a
// later drive drives them

// A net with no other driver, in an interface
interface ifc_alone (
    input logic clk
);
  wire [3:0] v;
  clocking cb @(posedge clk);
    output v;
  endclocking
  initial begin
    @(negedge clk);
    cb.v <= 4'b01zz;
    @(posedge clk);
    #1;
    `checkh(v[1:0], 2'bzz);
    `checkh(v[1:0] === 2'b00, 1'b0);
    `checkh(v[3:2], 2'b01);
    @(negedge clk);
    cb.v <= 4'b0010;
    @(posedge clk);
    #1;
    `checkh(v, 4'b0010);
  end
endinterface

// A net also driven 'z from another module
interface ifc_ext (
    input logic clk
);
  wire [3:0] v;
  clocking cb @(posedge clk);
    output v;
  endclocking
  initial begin
    @(negedge clk);
    cb.v <= 4'b01zz;
    @(posedge clk);
    #1;
    `checkh(v[1:0], 2'bzz);
    `checkh(v[1:0] === 2'b00, 1'b0);
    `checkh(v[3:2], 2'b01);
    @(negedge clk);
    cb.v <= 4'b0010;
    @(posedge clk);
    #1;
    `checkh(v, 4'b0010);
  end
endinterface

// A net with no other driver, in a module
module mod_alone (
    input logic clk
);
  wire [3:0] v;
  clocking cb @(posedge clk);
    output v;
  endclocking
  initial begin
    @(negedge clk);
    cb.v <= 4'b01zz;
    @(posedge clk);
    #1;
    `checkh(v[1:0], 2'bzz);
    `checkh(v[1:0] === 2'b00, 1'b0);
    `checkh(v[3:2], 2'b01);
    @(negedge clk);
    cb.v <= 4'b0010;
    @(posedge clk);
    #1;
    `checkh(v, 4'b0010);
  end
endmodule

// A net also driven 'z by a continuous assignment in its module
module mod_tri (
    input logic clk,
    input logic en
);
  wire [3:0] v;
  assign v = en ? 4'h8 : 'z;
  // verilator lint_off MULTIDRIVEN
  clocking cb @(posedge clk);
    output v;
  endclocking
  // verilator lint_on MULTIDRIVEN
  initial begin
    @(negedge clk);
    cb.v <= 4'b01zz;
    @(posedge clk);
    #1;
    `checkh(v[1:0], 2'bzz);
    `checkh(v[1:0] === 2'b00, 1'b0);
    `checkh(v[3:2], 2'b01);
    @(negedge clk);
    cb.v <= 4'b0010;
    @(posedge clk);
    #1;
    `checkh(v, 4'b0010);
  end
endmodule

module t;
  logic clk = 0;
  logic en = 0;
  always #5 clk = ~clk;
  ifc_alone i_alone (clk);
  ifc_ext i_ext (clk);
  assign i_ext.v = en ? 4'h8 : 'z;
  mod_alone u_alone (clk);
  mod_tri u_tri (
      clk,
      en
  );

  initial begin
    #40;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

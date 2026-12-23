// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A variable keeps its forced value when the VPI releases it (IEEE 1800-2023 10.6.2), also when
// a net computed from it is replaced by it

module sub (
    output [6:0] nets[3:1]  /*verilator public_flat_rw*/  /*verilator forceable*/,
    output logic [6:0] vars[3:1]  /*verilator public_flat_rw*/  /*verilator forceable*/,
    input int index,
    output [6:0] nets_index,
    output [6:0] vars_index
);
  // No drivers of nets
  initial foreach (vars[i]) vars[i] = 7'h20 + i[6:0];
  assign nets_index = ~nets[index];
  assign vars_index = ~vars[index];
endmodule

module t;
  import "DPI-C" context function void vpi_force(
    string name,
    string hex
  );
  import "DPI-C" context function void vpi_release(string name);
  import "DPI-C" context function int vpi_read(string name);

  logic [6:0] arr[3:1]  /*verilator public_flat_rw*/  /*verilator forceable*/;
  int index = 2;
  wire [6:0] arr_index = arr[index];

  logic [6:0] vec  /*verilator public_flat_rw*/  /*verilator forceable*/ = 7'h33;
  wire [6:0] vec_copy = vec;
  wire [6:0] vec_inv = ~vec;

  logic [6:0] net  /*verilator public_flat_rw*/  /*verilator forceable*/;
  assign net = 7'h44;

  // An array of nets without drivers, read as arr is
  wire [6:0] nets[3:1]  /*verilator public_flat_rw*/  /*verilator forceable*/;
  wire [6:0] nets_index = ~nets[index];

  // Not in the block with delays, so arr_index is replaced
  initial foreach (arr[i]) arr[i] = 7'h30 + i[6:0];

  wire [6:0] sub_nets_index;
  wire [6:0] sub_vars_index;
  sub u_sub (
      .nets(),
      .vars(),
      .index,
      .nets_index(sub_nets_index),
      .vars_index(sub_vars_index)
  );

  initial begin
    #1;
    vpi_force("t.arr[2]", "2a");
    vpi_force("t.vec", "2b");
    vpi_force("t.net", "2c");
    vpi_force("t.nets[2]", "2d");
    vpi_force("t.u_sub.nets[2]", "2e");
    vpi_force("t.u_sub.vars[2]", "2f");
    #1;
    `checkh(arr[2], 7'h2a);
    `checkh(arr_index, 7'h2a);
    `checkh(vec_copy, 7'h2b);
    `checkh(vec_inv, 7'h54);
    `checkh(net, 7'h2c);
    `checkh(nets_index, 7'h52);
    `checkh(sub_nets_index, 7'h51);
    `checkh(sub_vars_index, 7'h50);
    vpi_release("t.arr[2]");
    vpi_release("t.vec");
    vpi_release("t.net");
    vpi_release("t.nets[2]");
    vpi_release("t.u_sub.nets[2]");
    vpi_release("t.u_sub.vars[2]");
    #1;
    `checkh(arr[2], 7'h2a);
    `checkh(arr_index, 7'h2a);
    `checkh(vec, 7'h2b);
    `checkh(vec_copy, 7'h2b);
    `checkh(vec_inv, 7'h54);
    `checkh(vpi_read("t.arr[2]"), 32'h2a);
    `checkh(vpi_read("t.vec"), 32'h2b);
    // A net takes the value of its drivers
    `checkh(net, 7'h44);
    `checkh(vpi_read("t.net"), 32'h44);
    `checkh(nets_index, 7'h7f);
    `checkh(sub_nets_index, 7'h7f);
    `checkh(sub_vars_index, 7'h50);
    vec = 7'h13;
    #1;
    `checkh(vec_copy, 7'h13);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

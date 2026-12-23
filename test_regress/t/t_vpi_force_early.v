// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The VPI forces, and releases some of, these signals at the start of the simulation, before
// any procedure of the design runs, and releases all of them at time 12

module sub (
    input wire [6:0] in  /*verilator public_flat_rw*/  /*verilator forceable*/,
    output wire [6:0] out
);
`ifdef TEST_HIER
  /*verilator hier_block*/
`endif
  assign out = in + 7'd1;
endmodule

module t;
  bit clk = 1'b0;
  always #5 clk = ~clk;

  logic [6:0] drv = 7'h55;
  initial begin
    #6 drv = 7'h54;
    #6 drv = 7'h55;
  end
  // Forced to 7'h2a
  wire [6:0] net  /*verilator public_flat_rw*/  /*verilator forceable*/;
  assign net = drv;
  wire [6:0] net_inv = ~net;
  // Bits [3:1] forced to 3'b101
  wire [6:0] net_part  /*verilator public_flat_rw*/  /*verilator forceable*/;
  assign net_part = drv;
  // Forced to 7'h2a, then released
  wire [6:0] net_rel  /*verilator public_flat_rw*/  /*verilator forceable*/;
  assign net_rel = drv;
  // Input port forced to 7'h2a
  wire [6:0] sub_out;
  sub sub_i (
      .in(drv),
      .out(sub_out)
  );

  // Forced to 7'h2a, or as noted
  logic [6:0] var_none  /*verilator public_flat_rw*/  /*verilator forceable*/;
  logic [6:0] var_decl  /*verilator public_flat_rw*/  /*verilator forceable*/ = 7'h33;
  logic [6:0] var_init  /*verilator public_flat_rw*/  /*verilator forceable*/;
  initial var_init = 7'h33;
  logic [6:0] var_seq  /*verilator public_flat_rw*/  /*verilator forceable*/ = 7'h33;
  always @(posedge clk) var_seq <= var_seq + 7'd1;
  // Forced to 95'h2a
  logic [94:0] var_wide  /*verilator public_flat_rw*/  /*verilator forceable*/ = '1;
  // Forced to 1.5
  real var_real  /*verilator public_flat_rw*/  /*verilator forceable*/ = 7.25;
  // Forced to 7'h2a, then released
  logic [6:0] var_rel  /*verilator public_flat_rw*/  /*verilator forceable*/;
  initial var_rel = 7'h33;

  // Element 2 forced to 7'h2a, bits [3:1] of element 1 to 3'b101
  logic [6:0] arr[3:1]  /*verilator public_flat_rw*/  /*verilator forceable*/;
  initial for (int i = 1; i <= 3; ++i) arr[i] = 7'h30 + i[6:0];
  int index = 2;
  logic [6:0] arr_index;
  always_comb arr_index = arr[index];
  logic [6:0] arr_copy[3:1];
  always_comb arr_copy = arr;
  initial force arr[3] = 7'h0f;

  // The procedures of the design run after the VPI forces
  logic [6:0] code_force  /*verilator public_flat_rw*/  /*verilator forceable*/ = 7'h33;
  initial force code_force = 7'h0f;
  logic [6:0] code_rel  /*verilator public_flat_rw*/  /*verilator forceable*/ = 7'h33;
  initial release code_rel;

  // Forced by a function that a declaration initializer calls, also before those procedures
  logic [6:0] func_force  /*verilator public_flat_rw*/  /*verilator forceable*/ = 7'h33;
  function automatic bit force_it();
    force func_force = drv;
    return 1'b1;
  endfunction
  bit func_called = force_it();

  // Procedures see the forced values from the start
  initial begin
    `checkh(var_none, 7'h2a);
    `checkh(var_decl, 7'h2a);
    `checkh(arr[2], 7'h2a);
    `checkh(arr[index], 7'h2a);
  end

  task check_forced;
    `checkh(net, 7'h2a);
    `checkh(net_inv, 7'h55);
    `checkh(net_part, {drv[6:4], 3'b101, drv[0]});
    `checkh(net_rel, drv);
    `checkh(sub_out, 7'h2b);
    `checkh(var_none, 7'h2a);
    `checkh(var_decl, 7'h2a);
    `checkh(var_init, 7'h2a);
    `checkh(var_seq, 7'h2a);
    `checkh(var_wide, 95'h2a);
    `checkr(var_real, 1.5);
    `checkh(var_rel, 7'h33);
    `checkh(arr[1], 7'h3b);
    `checkh(arr[2], 7'h2a);
    `checkh(arr[3], 7'h0f);
    `checkh(arr_index, 7'h2a);
    `checkh(arr_copy[1], 7'h3b);
    `checkh(arr_copy[2], 7'h2a);
    `checkh(arr_copy[3], 7'h0f);
    `checkh(code_force, 7'h0f);
    `checkh(code_rel, 7'h2a);
    `checkh(func_force, drv);
  endtask

  initial begin
    #1 check_forced();
    #10 check_forced();
    #2;
    `checkh(net, 7'h55);
    `checkh(net_inv, 7'h2a);
    `checkh(net_part, 7'h55);
    `checkh(sub_out, 7'h56);
    `checkh(var_none, 7'h2a);
    `checkh(var_decl, 7'h2a);
    `checkh(var_init, 7'h2a);
    `checkh(var_seq, 7'h2a);
    `checkh(var_wide, 95'h2a);
    `checkr(var_real, 1.5);
    `checkh(arr[2], 7'h2a);
    `checkh(arr[1], 7'h3b);
    #3;
    `checkh(var_seq, 7'h2b);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

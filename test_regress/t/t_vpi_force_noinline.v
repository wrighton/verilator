// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The VPI reads the forceable ports of an instance not inlined, before and after they change

module sub (
    input logic [6:0] in  /*verilator public_flat_rw*/  /*verilator forceable*/,
    output logic [6:0] out  /*verilator public_flat_rw*/  /*verilator forceable*/,
    output logic [6:0] out2  /*verilator public_flat_rw*/  /*verilator forceable*/
);
  // verilator no_inline_module
  assign out = in + 7'd1;
  assign out2 = out ^ 7'h7f;
endmodule

module t;
  import "DPI-C" context function void vpi_force(
    string name,
    string hex
  );
  import "DPI-C" context function void vpi_release(string name);
  import "DPI-C" context function int vpi_read(string name);

  logic [6:0] in = 7'h55;
  wire [6:0] out;
  wire [6:0] out2;
  sub u_sub (
      .in,
      .out,
      .out2
  );

  task check_out(logic [6:0] exp, logic [6:0] exp2);
    #1;
    `checkh(vpi_read("t.u_sub.out"), 32'(exp));
    `checkh(vpi_read("t.u_sub.out2"), 32'(exp2));
    `checkh(out, exp);
    `checkh(out2, exp2);
  endtask

  initial begin
    check_out(7'h56, 7'h29);
    in = 7'h11;
    check_out(7'h12, 7'h6d);
    vpi_force("t.u_sub.in", "20");
    check_out(7'h21, 7'h5e);
    vpi_force("t.u_sub.out", "30");
    check_out(7'h30, 7'h4f);
    vpi_release("t.u_sub.out");
    check_out(7'h21, 7'h5e);
    vpi_release("t.u_sub.in");
    check_out(7'h12, 7'h6d);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A register that the VPI writes, read by the input logic
module sub_vpiw (
    input logic clk,
    input logic load,
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  logic [7:0] cfg  /*verilator public_flat_rw*/ = 8'h11;
  always_ff @(posedge clk) if (load) cfg <= din;
  assign dout = cfg ^ din;
  // A real output keeps the outputs from being cached by the caller
  assign r_out = 0.0;
endmodule

// The same register, also forceable
module sub_vpiw_force (
    input logic clk,
    input logic load,
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  logic [7:0] cfg  /*verilator public_flat_rw*/  /*verilator forceable*/ = 8'h11;
  always_ff @(posedge clk) if (load) cfg <= din;
  assign dout = cfg ^ din;
  assign r_out = 0.0;
endmodule

// verilator lint_off UNOPTPUBLIC
// The same register, also public to C++
module sub_vpiw_cpp (
    input logic clk,
    input logic load,
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  logic [7:0] cfg  /*verilator public_flat_rw*/  /*verilator public*/ = 8'h11;
  always_ff @(posedge clk) if (load) cfg <= din;
  assign dout = cfg ^ din;
  assign r_out = 0.0;
endmodule

// The same register, also written by a public task
module sub_vpiw_task (
    input logic clk,
    input logic load,
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  logic [7:0] cfg  /*verilator public_flat_rw*/ = 8'h11;
  always_ff @(posedge clk) if (load) cfg <= din;
  task automatic set_cfg(input logic [7:0] value);
    /*verilator public*/
    cfg = value;
  endtask
  assign dout = cfg ^ din;
  assign r_out = 0.0;
endmodule

// verilator lint_on UNOPTPUBLIC

// A register the input logic writes
module sub_vpiw_write (
    input logic clk,
    input logic load,
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  logic [7:0] cfg  /*verilator public_flat_rw*/;
  assign cfg = din ^ 8'h5a;
  assign dout = cfg;
  assign r_out = 0.0;
endmodule

// A register in a sensitivity
module sub_vpiw_sense (
    input logic clk,
    input logic load,
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  logic [7:0] cfg  /*verilator public_flat_rw*/ = 8'h11;
  logic [7:0] seen = 8'h0;
  always @(posedge cfg[0]) seen <= seen + 8'd1;
  assign dout = seen ^ din;
  assign r_out = 0.0;
endmodule

module t (
    input logic clk,
    input logic load,
    input logic [7:0] din,
    output logic [7:0] vpiw_out,
    output logic [7:0] force_out,
    output logic [7:0] cpp_out,
    output logic [7:0] task_out,
    output logic [7:0] write_out,
    output logic [7:0] sense_out
);
  real r_out[6];
  sub_vpiw u_vpiw (
      .clk,
      .load,
      .din,
      .dout(vpiw_out),
      .r_out(r_out[0])
  );
  sub_vpiw_force u_force (
      .clk,
      .load,
      .din,
      .dout(force_out),
      .r_out(r_out[1])
  );
  sub_vpiw_cpp u_cpp (
      .clk,
      .load,
      .din,
      .dout(cpp_out),
      .r_out(r_out[2])
  );
  sub_vpiw_task u_task (
      .clk,
      .load,
      .din,
      .dout(task_out),
      .r_out(r_out[3])
  );
  sub_vpiw_write u_write (
      .clk,
      .load,
      .din,
      .dout(write_out),
      .r_out(r_out[4])
  );
  sub_vpiw_sense u_sense (
      .clk,
      .load,
      .din,
      .dout(sense_out),
      .r_out(r_out[5])
  );
endmodule

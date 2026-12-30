// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// verilator lint_off ASCRANGE

typedef struct packed {
  logic [2:0] hi;
  logic [0:3] lo;
} pair_t;

// See the .vlt file for the access the VPI has to these outputs
module sub (
    input bit clk,
    input logic [6:0] in,
    output logic [1:0] rw_narrow,
    output logic [3:1][0:4] rw_packed,
    output pair_t rw_struct,
    output logic [94:0] rw_wide,
    output logic [6:0] ro_value,
    output logic [6:0] none_value,
    output logic [6:0] force_value,
    output logic [6:0] sum,
    output logic [6:0] count = 0
);
  /*verilator hier_block*/
  assign rw_narrow = 2'd2;
  assign rw_packed = 15'h5a3c;
  assign rw_struct = '{hi: 3'd5, lo: 4'd6};
  assign rw_wide = 95'h5123_4567_89ab_cdef_0123_4567;
  assign ro_value = 7'h2b;
  assign none_value = 7'h3c;
  assign force_value = 7'h11;
  // Beside the constants, outputs that change
  assign sum = in + force_value;
  always_ff @(posedge clk) count <= count + force_value;
endmodule

module t;
  import "DPI-C" context function void vpi_check(input int forced);
  import "DPI-C" context function void vpi_force();
  import "DPI-C" context function void vpi_release();

  bit clk = 0;
  logic [6:0] in = 7'd3;
  logic [1:0] rw_narrow;
  logic [3:1][0:4] rw_packed;
  pair_t rw_struct;
  logic [94:0] rw_wide;
  logic [6:0] ro_value;
  logic [6:0] none_value;
  logic [6:0] force_value;
  logic [6:0] sum;
  logic [6:0] count;

  sub u_sub (.*);

  task check(input logic [6:0] force_exp, input logic [6:0] count_exp);
    `checkh(rw_narrow, 2'd2);
    `checkh(rw_packed, 15'h5a3c);
    `checkh(rw_packed[3], 5'h16);
    `checkh(rw_struct.hi, 3'd5);
    `checkh(rw_struct.lo, 4'd6);
    `checkh(rw_wide, 95'h5123_4567_89ab_cdef_0123_4567);
    `checkh(ro_value, 7'h2b);
    `checkh(none_value, 7'h3c);
    `checkh(force_value, force_exp);
    `checkh(sum, in + force_exp);
    `checkh(count, count_exp);
  endtask

  initial begin
    #1;
    check(7'h11, 7'h0);
    vpi_check(0);
    clk = 1;
    #1;
    check(7'h11, 7'h11);
    clk = 0;
    vpi_force();
    #1;
    check(7'h2a, 7'h11);
    in = 7'd9;
    #1;
    check(7'h2a, 7'h11);
    vpi_check(1);
    clk = 1;
    #1;
    check(7'h2a, 7'h3b);
    clk = 0;
    vpi_release();
    #1;
    check(7'h11, 7'h3b);
    vpi_check(0);
    clk = 1;
    #1;
    check(7'h11, 7'h4c);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A negation of a weak property pending at the end of simulation fails there only where its
// operand can still match (IEEE 1800-2023 16.12.3, F.5.3): not where a condition is of a value
// that never holds, as a constant 0 by any driver folding to it; nor of one it cannot tell, as
// an undriven net, nor where it is x or z, which do not hold (IEEE 1800-2023 16.6); but of a
// constant 1, which holds, and of a value that varies, as of an input of the top module or an
// output of an instance driven by one; not of a variable written otherwise than by an
// assignment or an output, nor of the negation of an x. Only failures at the end are shown.

package pkg;
  bit pk = 0;
endpackage

// Outputs of constants, driven continuously or by a procedure, and of a varying input
module drv (
    input clk,
    input bit i,
    output logic oc,
    output logic op,
    output logic ov
);
  assign oc = 1'b0;
  always_comb op = 1'b0;
  always_ff @(posedge clk) ov <= i;
endmodule

// An input of a constant connection
module neg (
    input clk,
    input bit a,
    input bit i,
    input bit done
);
  assert property (@(posedge clk) not (a |-> ##1 i))
  else if (done) $display("EOS_CONNECTION_BAD");
endmodule

class Cls;
  bit b;
  string s;
endclass

module t (
    input bit ti
);
  logic clk = 0;
  int cyc = 0;
  bit done = 0;
  always @(posedge clk) cyc <= cyc + 1;
  // Holds on the last two ticks
  wire a = cyc >= 2;
  localparam bit P0 = 0;

  bit k_init = 0;
  bit k_undriven;
  bit k_initial;
  initial k_initial = 0;
  logic k_comb;
  always_comb k_comb = 1'b0;
  logic k_star;
  always @* k_star = a & 1'b0;
  logic k_ff;
  always_ff @(posedge clk) k_ff <= 1'b0;
  logic k_ff_param;
  always_ff @(posedge clk) k_ff_param <= P0 & a;
  bit k_one = 1;
  wire k_z = 1'bz;
  logic k_x;
  assign k_x = 1'bx;
  logic [3:0] k_xz = 4'b1x0z;
  // Members of one width, of an integral and a string type
  Cls cls;
  initial begin
    cls = new;
    cls.b = 1'b1;
    cls.s = "x";
  end
  logic k_self = 0;
  always_ff @(posedge clk) k_self <= k_self | 1'b0;
  wire k_and = a & 1'b0;
  wire k_param_and = P0 & a;
  wire k_logand = a && 1'b0;
  wire k_cond = a ? 1'b0 : 1'b0;
  wire k_xor = a ^ a;
  wire [1:0] k_cat = {a, 1'b0};
  wire k_undriven_net;
  initial pkg::pk = 0;
  logic oc, op, ov;
  drv u_drv (
      .clk(clk),
      .i(a),
      .oc(oc),
      .op(op),
      .ov(ov)
  );
  neg u_neg_and (
      .clk(clk),
      .a(a),
      .i(a & 1'b0),
      .done(done)
  );
  neg u_neg_param (
      .clk(clk),
      .a(a),
      .i(P0 && a),
      .done(done)
  );

  assert property (@(posedge clk) not (a |-> ##1 k_init))
  else if (done) $display("EOS_INIT_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_undriven))
  else if (done) $display("EOS_UNDRIVEN_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_initial))
  else if (done) $display("EOS_INITIAL_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_comb))
  else if (done) $display("EOS_COMB_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_star))
  else if (done) $display("EOS_STAR_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_ff))
  else if (done) $display("EOS_FF_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_ff_param))
  else if (done) $display("EOS_FF_PARAM_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_z))
  else if (done) $display("EOS_Z_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_x))
  else if (done) $display("EOS_X_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_xz[2]))
  else if (done) $display("EOS_X_BIT_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_xz[0]))
  else if (done) $display("EOS_Z_BIT_BAD");
  // Of a constant 1, which holds
  assert property (@(posedge clk) not (a |-> ##1 k_one))
  else if (done) $display("EOS_ONE");
  assert property (@(posedge clk) not (a |-> ##1 k_self))
  else if (done) $display("EOS_SELF_COPY_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_and))
  else if (done) $display("EOS_AND_ZERO_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_param_and))
  else if (done) $display("EOS_PARAM_AND_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_logand))
  else if (done) $display("EOS_LOGAND_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_cond))
  else if (done) $display("EOS_COND_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_xor))
  else if (done) $display("EOS_XOR_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_cat[0]))
  else if (done) $display("EOS_CONCAT_BAD");
  assert property (@(posedge clk) not (a |-> ##1 k_undriven_net))
  else if (done) $display("EOS_UNDRIVEN_NET_BAD");
  assert property (@(posedge clk) not (a |-> ##1 oc))
  else if (done) $display("EOS_TIE_OUTPUT_BAD");
  assert property (@(posedge clk) not (a |-> ##1 op))
  else if (done) $display("EOS_TIE_PROC_OUTPUT_BAD");
  assert property (@(posedge clk) not (a |-> ##1 pkg::pk))
  else if (done) $display("EOS_PACKAGE_BAD");
  // Of variables written otherwise than by an assignment or an output, 0 in the simulation,
  // which it cannot tell
  task automatic out0(output bit o);
    o = 0;
  endtask
  function automatic void fout0(output bit o);
    o = 0;
  endfunction
  task automatic ref0(ref bit r);
    r = 0;
  endtask
  bit w_rand = 0;
  bit w_rand1 = 1;
  int w_scan1 = 1;
  bit w_task = 0;
  bit w_func = 0;
  bit w_ref = 0;
  int w_plus = 0;
  int w_scan = 0;
  initial begin
    if (std::randomize(w_rand) with {w_rand == 1'b0;} != 1) $stop;
    out0(w_task);
    fout0(w_func);
    ref0(w_ref);
    if ($value$plusargs("WP=%d", w_plus) != 1) $stop;
    if ($sscanf("0", "%d", w_scan) != 1) $stop;
    if (std::randomize(w_rand1) with {w_rand1 == 1'b0;} != 1) $stop;
    if ($sscanf("0", "%d", w_scan1) != 1) $stop;
  end
  assert property (@(posedge clk) not (a |-> ##1 w_rand))
  else if (done) $display("EOS_RANDOMIZE_BAD");
  assert property (@(posedge clk) not (a |-> ##1 w_task))
  else if (done) $display("EOS_TASK_OUTPUT_BAD");
  assert property (@(posedge clk) not (a |-> ##1 w_func))
  else if (done) $display("EOS_FUNCTION_OUTPUT_BAD");
  assert property (@(posedge clk) not (a |-> ##1 w_ref))
  else if (done) $display("EOS_REF_BAD");
  assert property (@(posedge clk) not (a |-> ##1 w_plus[0]))
  else if (done) $display("EOS_PLUSARGS_BAD");
  assert property (@(posedge clk) not (a |-> ##1 w_scan[0]))
  else if (done) $display("EOS_SSCANF_BAD");
  // Also where the initializer is 1
  assert property (@(posedge clk) not (a |-> ##1 w_rand1))
  else if (done) $display("EOS_RANDOMIZE_INIT1_BAD");
  assert property (@(posedge clk) not (a |-> ##1 w_scan1[0]))
  else if (done) $display("EOS_SSCANF_INIT1_BAD");
  // Of bits of a selection wider than the one bit a condition reads, which it reduces
  wire [5:0] k_wide = {a, 1'b0, 4'b0000};
  // verilator lint_off WIDTHTRUNC
  assert property (@(posedge clk) not (a |-> ##1 k_wide[5:2]))
  else if (done) $display("EOS_WIDE_BAD");
  // verilator lint_on WIDTHTRUNC
  // Of an x literal, which does not hold
  assert property (@(posedge clk) not (a |-> ##1 1'bx))
  else if (done) $display("EOS_LITERAL_X_BAD");
  // Of the negation of an x, which is x
  logic k_nx = 1'bx;
  assert property (@(posedge clk) not (a |-> ##1 !k_nx))
  else if (done) $display("EOS_NOT_X_BAD");
  // Of constant bits, holding: of the high part of a concatenation, of a replication of a
  // parameter count, and one two different constants agree on
  localparam int Copies = 3;
  wire [3:0] k_cat_hi = {1'b1, a, 2'b00};
  wire [5:0] k_rep = {Copies{1'b1, a}};
  logic [3:0] k_two;
  initial k_two = 4'b0100;
  always @(posedge clk) k_two = 4'b0110;
  assert property (@(posedge clk) not (a |-> ##1 k_cat_hi[3]))
  else if (done) $display("EOS_CONCAT_HIGH");
  assert property (@(posedge clk) not (a |-> ##1 k_rep[3]))
  else if (done) $display("EOS_REPLICATE");
  assert property (@(posedge clk) not (a |-> ##1 k_two[2]))
  else if (done) $display("EOS_TWO_BIT");
  // Of a varying input of the top module, 0 in the simulation, and an output driven by one
  assert property (@(posedge clk) not (a |-> ##1 !ti))
  else if (done) $display("EOS_TOP_INPUT");
  assert property (@(posedge clk) not (a |-> ##1 ov))
  else if (done) $display("EOS_OUTPUT");

  initial begin
    repeat (4) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    #1 done = 1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

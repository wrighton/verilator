// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Banks of single-bit always_ff processes close to the foldable shape, each
// compared every cycle with a serial model of the same nonblocking updates

interface bank_if;
  logic [63:0] v;
endinterface

class poker_t;
  virtual bank_if vif;
  function new(virtual bank_if vif);
    this.vif = vif;
  endfunction
  task poke();
    vif.v[7] <= 1'b1;
  endtask
endclass

typedef struct packed {
  logic [31:0] hi;
  logic [31:0] lo;
} pair_t;

module t (
    input clk
);

  int cyc = 0;
  logic [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire rst = cyc < 2 || cyc == 50;
  wire [5:0] idx = crc[5:0];
  wire [6:0] idx7 = crc[12:6];
  wire [5:0] idx2 = crc[13] ? idx : crc[19:14];
  wire en = crc[20] | crc[21];
  wire e2 = crc[22];
  wire d = crc[23];

  // Folded: plain bank
  logic [63:0] p1;
  logic [63:0] p1_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_p1
    always_ff @(posedge clk) begin
      if (rst) p1[j] <= 1'b0;
      else if (en && idx == j) p1[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) p1_ref <= '0;
    else if (en) p1_ref[idx] <= d;
  end

  // Folded: readable but not writable through the VPI
  logic [63:0] p2  /*verilator public_flat_rd*/;
  logic [63:0] p2_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_p2
    always_ff @(posedge clk) begin
      if (rst) p2[j] <= 1'b0;
      else if (en && idx == j) p2[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) p2_ref <= '0;
    else if (en) p2_ref[idx] <= d;
  end

  // Folded: reset in the else branch, update of a constant
  logic [63:0] p3;
  logic [63:0] p3_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_p3
    always_ff @(posedge clk) begin
      if (!rst) begin
        if (en && idx == j) p3[j] <= 1'b1;
      end
      else p3[j] <= 1'b0;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) p3_ref <= '0;
    else if (en) p3_ref[idx] <= 1'b1;
  end

  // Folded: enable is forced at times
  logic [63:0] p4;
  logic [63:0] p4_ref;
  wire p4_en = crc[24];
  always @(posedge clk) begin
    if (cyc == 40) force p4_en = 1'b1;
    if (cyc == 45) release p4_en;
  end
  for (genvar j = 0; j < 64; ++j) begin : g_p4
    always_ff @(posedge clk) begin
      if (rst) p4[j] <= 1'b0;
      else if (p4_en && idx == j) p4[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) p4_ref <= '0;
    else if (p4_en) p4_ref[idx] <= d;
  end

  // Folded: read only through a variable select
  logic [63:0] p7;
  logic [63:0] p7_ref;
  logic p7_q = 1'b0;
  logic p7_q_ref = 1'b0;
  always @(posedge clk) begin
    p7_q <= p7[idx2];
    p7_q_ref <= p7_ref[idx2];
  end
  for (genvar j = 0; j < 64; ++j) begin : g_p7
    always_ff @(posedge clk) begin
      if (rst) p7[j] <= 1'b0;
      else if (en && idx == j) p7[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) p7_ref <= '0;
    else if (en) p7_ref[idx] <= d;
  end

  // Not folded: value is a variable select
  logic [63:0] n_vsel;
  logic [63:0] n_vsel_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_vsel
    always_ff @(posedge clk) begin
      if (rst) n_vsel[j] <= 1'b0;
      else if (en && idx == j) n_vsel[j] <= crc[idx2];
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_vsel_ref <= '0;
    else if (en) n_vsel_ref[idx] <= crc[idx2];
  end

  // Not folded: bank width is not a power of two
  logic [95:0] n_pow2;
  logic [95:0] n_pow2_ref;
  for (genvar j = 0; j < 96; ++j) begin : g_n_pow2
    always_ff @(posedge clk) begin
      if (rst) n_pow2[j] <= 1'b0;
      else if (en && idx7 == j) n_pow2[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_pow2_ref <= '0;
    else if (en && idx7 < 96) n_pow2_ref[idx7] <= d;
  end

  // Not folded: bank narrower than 64 bits
  logic [31:0] n_short;
  logic [31:0] n_short_ref;
  for (genvar j = 0; j < 32; ++j) begin : g_n_short
    always_ff @(posedge clk) begin
      if (rst) n_short[j] <= 1'b0;
      else if (en && idx[4:0] == j) n_short[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_short_ref <= '0;
    else if (en) n_short_ref[idx[4:0]] <= d;
  end

  // Not folded: one bit is updated by different logic
  logic [63:0] n_part;
  logic [63:0] n_part_ref;
  for (genvar j = 0; j < 63; ++j) begin : g_n_part
    always_ff @(posedge clk) begin
      if (rst) n_part[j] <= 1'b0;
      else if (en && idx == j) n_part[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_part[63] <= 1'b0;
    else if (en && idx == 63) n_part[63] <= !d;
  end
  always_ff @(posedge clk) begin
    if (rst) n_part_ref <= '0;
    else if (en) n_part_ref[idx] <= idx == 63 ? !d : d;
  end

  // Not folded: processes in descending bit order
  logic [63:0] n_perm;
  logic [63:0] n_perm_ref;
  for (genvar k = 0; k < 64; ++k) begin : g_n_perm
    always_ff @(posedge clk) begin
      if (rst) n_perm[63-k] <= 1'b0;
      else if (en && idx == 63 - k) n_perm[63-k] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_perm_ref <= '0;
    else if (en) n_perm_ref[idx] <= d;
  end

  // Not folded: value differs per bit
  logic [63:0] n_rhs;
  logic [63:0] n_rhs_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_rhs
    always_ff @(posedge clk) begin
      if (rst) n_rhs[j] <= 1'b0;
      else if (en && idx == j) n_rhs[j] <= crc[j];
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_rhs_ref <= '0;
    else if (en) n_rhs_ref[idx] <= crc[idx];
  end

  // Not folded: enable differs per bit
  logic [63:0] n_enable;
  logic [63:0] n_enable_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_enable
    always_ff @(posedge clk) begin
      if (rst) n_enable[j] <= 1'b0;
      else if (crc[j%2+8] && idx == j) n_enable[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_enable_ref <= '0;
    else if (crc[idx[0]+8]) n_enable_ref[idx] <= d;
  end

  // Not folded: another process also writes the vector
  logic [63:0] n_other;
  logic [63:0] n_other_ref;
  logic n_other_hold = 1'b0;
  always @(posedge clk) n_other_hold <= cyc == 19;
  for (genvar j = 0; j < 64; ++j) begin : g_n_other
    always_ff @(posedge clk) begin
      if (rst) n_other[j] <= 1'b0;
      else if (en && !n_other_hold && idx == j) n_other[j] <= d;
    end
  end
  always @(posedge clk) if (cyc == 20) n_other[3] <= 1'b1;
  always_ff @(posedge clk) begin
    if (rst) n_other_ref <= '0;
    else if (cyc == 20) n_other_ref[3] <= 1'b1;
    else if (en) n_other_ref[idx] <= d;
  end

  // Not folded: vector is forced
  logic [63:0] n_force;
  logic [63:0] n_force_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_force
    always_ff @(posedge clk) begin
      if (rst) n_force[j] <= 1'b0;
      else if (en && idx == j) n_force[j] <= d;
    end
  end
  always @(posedge clk) begin
    if (cyc == 30) force n_force[2] = 1'b1;
    if (cyc == 33) release n_force[2];
  end
  always_ff @(posedge clk) begin
    if (rst) n_force_ref <= '0;
    else if (en) n_force_ref[idx] <= d;
  end
  always @(posedge clk) begin
    if (cyc == 30) force n_force_ref[2] = 1'b1;
    if (cyc == 33) release n_force_ref[2];
  end

  // Not folded: writable through the VPI
  logic [63:0] n_rw  /*verilator public_flat_rw*/;
  logic [63:0] n_rw_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_rw
    always_ff @(posedge clk) begin
      if (rst) n_rw[j] <= 1'b0;
      else if (en && idx == j) n_rw[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_rw_ref <= '0;
    else if (en) n_rw_ref[idx] <= d;
  end

  // Not folded: bits split between two clock edges
  logic [63:0] n_clk;
  logic [31:0] n_clk_even;
  logic [31:0] n_clk_odd;
  wire [63:0] n_clk_ref;
  for (genvar j = 0; j < 64; j += 2) begin : g_n_clk
    always_ff @(posedge clk) begin
      if (rst) n_clk[j] <= 1'b0;
      else if (en && idx == j) n_clk[j] <= d;
    end
    always_ff @(negedge clk) begin
      if (rst) n_clk[j+1] <= 1'b0;
      else if (en && idx == j + 1) n_clk[j+1] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_clk_even <= '0;
    else if (en && !idx[0]) n_clk_even[idx[5:1]] <= d;
  end
  always_ff @(negedge clk) begin
    if (rst) n_clk_odd <= '0;
    else if (en && idx[0]) n_clk_odd[idx[5:1]] <= d;
  end
  for (genvar j = 0; j < 32; ++j) begin : g_n_clk_ref
    assign n_clk_ref[2*j] = n_clk_even[j];
    assign n_clk_ref[2*j+1] = n_clk_odd[j];
  end

  // Not folded: signed index
  logic [63:0] n_signed;
  logic [63:0] n_signed_ref;
  logic signed [5:0] sidx = 0;
  always @(posedge clk) sidx <= $signed(crc[29:24]);
  for (genvar j = 0; j < 64; ++j) begin : g_n_signed
    always_ff @(posedge clk) begin
      if (rst) n_signed[j] <= 1'b0;
      else if (en && sidx == $signed(6'(j))) n_signed[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_signed_ref <= '0;
    else if (en) n_signed_ref[$unsigned(sidx)] <= d;
  end

  // Not folded: index wider than the bank needs
  logic [63:0] n_wide;
  logic [63:0] n_wide_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_wide
    always_ff @(posedge clk) begin
      if (rst) n_wide[j] <= 1'b0;
      else if (en && idx7 == 7'(j)) n_wide[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_wide_ref <= '0;
    else if (en && idx7 < 64) n_wide_ref[idx7[5:0]] <= d;
  end

  // Not folded: condition calls an impure function
  logic [63:0] n_call;
  logic [63:0] n_call_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_call
    always_ff @(posedge clk) begin
      if (rst) n_call[j] <= 1'b0;
      else if (en && idx == j && $urandom_range(1, 1) != 0) n_call[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_call_ref <= '0;
    else if (en) n_call_ref[idx] <= d;
  end

  // Not folded: one bit orders its statements differently
  logic [63:0] n_order;
  logic [63:0] n_order_q;
  logic [63:0] n_order_ref;
  logic [63:0] n_order_q_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_order
    always_ff @(posedge clk) begin
      if (rst) begin
        n_order[j] <= 1'b0;
        n_order_q[j] <= 1'b0;
      end
      else if (j == 9) begin
        if (e2 && idx2 == j) n_order_q[j] <= d;
        if (en && idx == j) n_order[j] <= d;
      end
      else begin
        if (en && idx == j) n_order[j] <= d;
        if (e2 && idx2 == j) n_order_q[j] <= d;
      end
    end
  end
  always_ff @(posedge clk) begin
    if (rst) begin
      n_order_ref <= '0;
      n_order_q_ref <= '0;
    end
    else begin
      if (en) n_order_ref[idx] <= d;
      if (e2) n_order_q_ref[idx2] <= d;
    end
  end

  // Not folded: unique0 if is checked
  logic [63:0] n_unique;
  logic [63:0] n_unique_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_unique
    always_ff @(posedge clk) begin
      if (rst) n_unique[j] <= 1'b0;
      else begin
        unique0 if (en && !e2 && idx == j) n_unique[j] <= d;
        else if (e2 && idx2 == j) n_unique[j] <= 1'b1;
      end
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_unique_ref <= '0;
    else if (e2) n_unique_ref[idx2] <= 1'b1;
    else if (en) n_unique_ref[idx] <= d;
  end

  // Not folded: reset to one
  logic [63:0] n_one;
  logic [63:0] n_one_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_one
    always_ff @(posedge clk) begin
      if (rst) n_one[j] <= 1'b1;
      else if (en && idx == j) n_one[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_one_ref <= '1;
    else if (en) n_one_ref[idx] <= d;
  end

  // Not folded: ascending range
  // verilator lint_off ASCRANGE
  logic [0:63] n_asc;
  logic [0:63] n_asc_ref;
  // verilator lint_on ASCRANGE
  for (genvar j = 0; j < 64; ++j) begin : g_n_asc
    always_ff @(posedge clk) begin
      if (rst) n_asc[j] <= 1'b0;
      else if (en && idx == j) n_asc[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_asc_ref <= '0;
    else if (en) n_asc_ref[idx] <= d;
  end

  // Not folded: nonzero lower bound
  logic [64:1] n_offset;
  logic [64:1] n_offset_ref;
  for (genvar j = 1; j <= 64; ++j) begin : g_n_offset
    always_ff @(posedge clk) begin
      if (rst) n_offset[j] <= 1'b0;
      else if (en && idx == 6'(j)) n_offset[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_offset_ref <= '0;
    else if (en && idx != 0) n_offset_ref[idx] <= d;
    else if (en) n_offset_ref[64] <= d;
  end

  // Folded: no reset
  logic [63:0] p5;
  logic [63:0] p5_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_p5
    always_ff @(posedge clk) begin
      if (en && idx == j) p5[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (en) p5_ref[idx] <= d;
  end

  // Folded: guard without reset
  logic [63:0] p6;
  logic [63:0] p6_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_p6
    always_ff @(posedge clk) begin
      if (!rst) begin
        if (en && idx == j) p6[j] <= d;
      end
    end
  end
  always_ff @(posedge clk) begin
    if (!rst && en) p6_ref[idx] <= d;
  end

  // Not folded: value is an expression
  logic [63:0] n_expr;
  logic [63:0] n_expr_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_expr
    always_ff @(posedge clk) begin
      if (rst) n_expr[j] <= 1'b0;
      else if (en && idx == j) n_expr[j] <= d ^ e2;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_expr_ref <= '0;
    else if (en) n_expr_ref[idx] <= d ^ e2;
  end

  // Not folded: enable is an expression
  logic [63:0] n_cond;
  logic [63:0] n_cond_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_cond
    always_ff @(posedge clk) begin
      if (rst) n_cond[j] <= 1'b0;
      else if (cyc[1:0] != 0 && idx == j) n_cond[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_cond_ref <= '0;
    else if (cyc[1:0] != 0) n_cond_ref[idx] <= d;
  end

  // Not folded: final else assigns
  logic [63:0] n_else;
  logic [63:0] n_else_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_else
    always_ff @(posedge clk) begin
      if (rst) n_else[j] <= 1'b0;
      else if (en && idx == j) n_else[j] <= d;
      else n_else[j] <= e2;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_else_ref <= '0;
    else begin
      n_else_ref <= {64{e2}};
      if (en) n_else_ref[idx] <= d;
    end
  end

  // Not folded: else branch assigns another vector
  logic [63:0] n_dest;
  logic [63:0] n_dest_b;
  logic [63:0] n_dest_ref;
  logic [63:0] n_dest_b_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_dest
    always_ff @(posedge clk) begin
      if (rst) begin
        n_dest[j] <= 1'b0;
        n_dest_b[j] <= 1'b0;
      end
      else if (en && idx == j) n_dest[j] <= d;
      else if (e2 && idx2 == j) n_dest_b[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) begin
      n_dest_ref <= '0;
      n_dest_b_ref <= '0;
    end
    else begin
      if (en) n_dest_ref[idx] <= d;
      if (e2 && !(en && idx == idx2)) n_dest_b_ref[idx2] <= d;
    end
  end

  // Not folded: packed struct
  pair_t n_struct;
  pair_t n_struct_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_struct
    always_ff @(posedge clk) begin
      if (rst) n_struct[j] <= 1'b0;
      else if (en && idx == j) n_struct[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_struct_ref <= '0;
    else if (en) n_struct_ref[idx] <= d;
  end

  // Not folded: each process writes two bits
  logic [127:0] n_pair;
  logic [127:0] n_pair_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_pair
    always_ff @(posedge clk) begin
      if (rst) n_pair[2*j+:2] <= '0;
      else if (en && idx == j) n_pair[2*j+:2] <= {d, e2};
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_pair_ref <= '0;
    else if (en) n_pair_ref[2*idx+:2] <= {d, e2};
  end

  // Not folded: two equalities in one term
  logic [63:0] n_two;
  logic [63:0] n_two_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_two
    always_ff @(posedge clk) begin
      if (rst) n_two[j] <= 1'b0;
      else if (idx2 == j && idx == j) n_two[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_two_ref <= '0;
    else if (idx == idx2) n_two_ref[idx] <= d;
  end

  // Not folded: blocking assignment
  logic [63:0] n_block;
  logic [63:0] n_block_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_block
    always_ff @(posedge clk) begin
      if (rst) n_block[j] = 1'b0;
      else if (en && idx == j) n_block[j] = d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_block_ref = '0;
    else if (en) n_block_ref[idx] = d;
  end

  // Not folded: unpacked array
  logic n_arr[64];
  logic n_arr_ref[64];
  for (genvar j = 0; j < 64; ++j) begin : g_n_arr
    always_ff @(posedge clk) begin
      if (rst) n_arr[j] <= 1'b0;
      else if (en && idx == j) n_arr[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_arr_ref <= '{default: 1'b0};
    else if (en) n_arr_ref[idx] <= d;
  end

  // Not folded: plain always
  logic [63:0] n_always;
  logic [63:0] n_always_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_always
    always @(posedge clk) begin
      if (rst) n_always[j] <= 1'b0;
      else if (en && idx == j) n_always[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_always_ref <= '0;
    else if (en) n_always_ref[idx] <= d;
  end

  // Not folded: also written through a virtual interface
  bank_if n_vif_if ();
  wire [63:0] n_vif = n_vif_if.v;
  logic [63:0] n_vif_ref;
  poker_t n_vif_poker = new(n_vif_if);
  logic n_vif_hold = 1'b0;
  always @(posedge clk) n_vif_hold <= cyc == 24;
  for (genvar j = 0; j < 64; ++j) begin : g_n_vif
    always_ff @(posedge clk) begin
      if (rst) n_vif_if.v[j] <= 1'b0;
      else if (en && !n_vif_hold && idx == j) n_vif_if.v[j] <= d;
    end
  end
  always @(posedge clk) if (cyc == 25) n_vif_poker.poke();
  always_ff @(posedge clk) begin
    if (rst) n_vif_ref <= '0;
    else if (cyc == 25) n_vif_ref[7] <= 1'b1;
    else if (en) n_vif_ref[idx] <= d;
  end

  // Not folded: reset levels clear different vectors
  logic [63:0] n_rtgt;
  logic [63:0] n_rtgt_b;
  logic [63:0] n_rtgt_ref;
  logic [63:0] n_rtgt_b_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_rtgt
    always_ff @(posedge clk) begin
      if (rst) begin
        n_rtgt[j] <= 1'b0;
        n_rtgt_b[j] <= 1'b0;
      end
      else if (e2) n_rtgt[j] <= 1'b0;
      else begin
        if (en && idx == j) n_rtgt[j] <= d;
        if (en && idx2 == j) n_rtgt_b[j] <= d;
      end
    end
  end
  always_ff @(posedge clk) begin
    if (rst) begin
      n_rtgt_ref <= '0;
      n_rtgt_b_ref <= '0;
    end
    else if (e2) n_rtgt_ref <= '0;
    else if (en) begin
      n_rtgt_ref[idx] <= d;
      n_rtgt_b_ref[idx2] <= d;
    end
  end

  // Not folded: reset only
  logic [63:0] n_noupd;
  logic [63:0] n_noupd_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_noupd
    always_ff @(posedge clk) begin
      if (rst) n_noupd[j] <= 1'b0;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_noupd_ref <= '0;
  end

  // Not folded: one branch assigns two vectors
  logic [63:0] n_multi;
  logic [63:0] n_multi_b = '0;
  logic [63:0] n_multi_ref;
  logic [63:0] n_multi_b_ref = '0;
  for (genvar j = 0; j < 64; ++j) begin : g_n_multi
    always_ff @(posedge clk) begin
      if (rst) n_multi[j] <= 1'b0;
      else if (en && idx == j) begin
        n_multi[j] <= d;
        n_multi_b[j] <= e2;
      end
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_multi_ref <= '0;
    else if (en) begin
      n_multi_ref[idx] <= d;
      n_multi_b_ref[idx] <= e2;
    end
  end

  // Not folded: else branch holds two statements
  logic [63:0] n_else2;
  logic [63:0] n_else2_b = '0;
  logic [63:0] n_else2_ref;
  logic [63:0] n_else2_b_ref = '0;
  for (genvar j = 0; j < 64; ++j) begin : g_n_else2
    always_ff @(posedge clk) begin
      if (rst) n_else2[j] <= 1'b0;
      else if (en && idx == j) n_else2[j] <= d;
      else begin
        if (e2 && idx2 == j) n_else2[j] <= 1'b1;
        if (d && idx2 == j) n_else2_b[j] <= 1'b1;
      end
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_else2_ref <= '0;
    else begin
      if (en) n_else2_ref[idx] <= d;
      if (!(en && idx == idx2)) begin
        if (e2) n_else2_ref[idx2] <= 1'b1;
        if (d) n_else2_b_ref[idx2] <= 1'b1;
      end
    end
  end

  // Not folded: index differs per bit
  logic [63:0] n_index;
  logic [63:0] n_index_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_index
    always_ff @(posedge clk) begin
      if (rst) n_index[j] <= 1'b0;
      else if (en && (j % 2 == 0 ? idx : idx2) == j) n_index[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_index_ref <= '0;
    else if (en) begin
      if (!idx[0]) n_index_ref[idx] <= d;
      if (idx2[0]) n_index_ref[idx2] <= d;
    end
  end

  // Not folded: reset differs per bit
  logic [63:0] n_rcond;
  logic [63:0] n_rcond_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_rcond
    always_ff @(posedge clk) begin
      if (j % 2 == 0 ? rst : e2) n_rcond[j] <= 1'b0;
      else if (en && idx == j) n_rcond[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    for (int j = 0; j < 64; j += 2) if (rst) n_rcond_ref[j] <= 1'b0;
    for (int j = 1; j < 64; j += 2) if (e2) n_rcond_ref[j] <= 1'b0;
    if (en && !(idx[0] ? e2 : rst)) n_rcond_ref[idx] <= d;
  end

  // Not folded: forceable
  logic [63:0] n_forceable  /*verilator forceable*/;
  logic [63:0] n_forceable_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_forceable
    always_ff @(posedge clk) begin
      if (rst) n_forceable[j] <= 1'b0;
      else if (en && idx == j) n_forceable[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_forceable_ref <= '0;
    else if (en) n_forceable_ref[idx] <= d;
  end

  // Not folded: marked split_var
  logic [63:0] n_split  /*verilator split_var*/;
  logic [63:0] n_split_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_split
    always_ff @(posedge clk) begin
      if (rst) n_split[j] <= 1'b0;
      else if (en && idx == j) n_split[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_split_ref <= '0;
    else if (en) n_split_ref[idx] <= d;
  end

  // Not folded: read only by constant selects
  logic [63:0] n_bitsel;
  logic [63:0] n_bitsel_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_bitsel
    always_ff @(posedge clk) begin
      if (rst) n_bitsel[j] <= 1'b0;
      else if (en && idx == j) n_bitsel[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_bitsel_ref <= '0;
    else if (en) n_bitsel_ref[idx] <= d;
  end

  // Not folded: index is an expression
  logic [63:0] n_xidx;
  logic [63:0] n_xidx_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_xidx
    always_ff @(posedge clk) begin
      if (rst) n_xidx[j] <= 1'b0;
      else if (en && (idx ^ idx2) == j) n_xidx[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_xidx_ref <= '0;
    else if (en) n_xidx_ref[idx^idx2] <= d;
  end

  // Not folded: the condition draws a random index; each bit draws its own
  // number, so only the fold count checks this bank
  logic [63:0] n_impidx;
  for (genvar j = 0; j < 64; ++j) begin : g_n_impidx
    always_ff @(posedge clk) begin
      if (rst) n_impidx[j] <= 1'b0;
      else if (en && 6'($urandom) == j) n_impidx[j] <= d;
    end
  end

  // Not folded: index is a concatenation of signals
  logic [63:0] n_catidx;
  logic [63:0] n_catidx_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_catidx
    always_ff @(posedge clk) begin
      if (rst) n_catidx[j] <= 1'b0;
      else if (en && {idx[2:0], idx2[2:0]} == j) n_catidx[j] <= d;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_catidx_ref <= '0;
    else if (en) n_catidx_ref[{idx[2:0], idx2[2:0]}] <= d;
  end

  // Not folded: another statement follows the reset
  logic [63:0] n_seq;
  logic [63:0] n_seq_b = '0;
  logic [63:0] n_seq_ref;
  logic [63:0] n_seq_b_ref = '0;
  for (genvar j = 0; j < 64; ++j) begin : g_n_seq
    always_ff @(posedge clk) begin
      if (rst) n_seq[j] <= 1'b0;
      else if (en && idx == j) n_seq[j] <= d;
      if (e2 && idx2 == j) n_seq_b[j] <= 1'b1;
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_seq_ref <= '0;
    else if (en) n_seq_ref[idx] <= d;
    if (e2) n_seq_b_ref[idx2] <= 1'b1;
  end

  // Not folded: one bit swaps its reset and update branches
  logic [63:0] n_rpol;
  logic [63:0] n_rpol_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_rpol
    if (j == 42) begin : g_swap
      always_ff @(posedge clk) begin
        if (rst) begin
          if (en && idx == j) n_rpol[j] <= d;
        end
        else n_rpol[j] <= 1'b0;
      end
    end
    else begin : g_keep
      always_ff @(posedge clk) begin
        if (rst) n_rpol[j] <= 1'b0;
        else if (en && idx == j) n_rpol[j] <= d;
      end
    end
  end
  always_ff @(posedge clk) begin
    for (int j = 0; j < 64; ++j) begin
      if (j == 42) begin
        if (!rst) n_rpol_ref[j] <= 1'b0;
        else if (en && idx == 6'(j)) n_rpol_ref[j] <= d;
      end
      else if (rst) n_rpol_ref[j] <= 1'b0;
      else if (en && idx == 6'(j)) n_rpol_ref[j] <= d;
    end
  end

  // Not folded: one bit has an extra enable
  logic [63:0] n_extra;
  logic [63:0] n_extra_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_extra
    if (j == 42) begin : g_more
      always_ff @(posedge clk) begin
        if (rst) n_extra[j] <= 1'b0;
        else if (en && e2 && idx == j) n_extra[j] <= d;
      end
    end
    else begin : g_less
      always_ff @(posedge clk) begin
        if (rst) n_extra[j] <= 1'b0;
        else if (en && idx == j) n_extra[j] <= d;
      end
    end
  end
  always_ff @(posedge clk) begin
    if (rst) n_extra_ref <= '0;
    else if (en && (idx != 42 || e2)) n_extra_ref[idx] <= d;
  end

  // Not folded: one bit resets fewer vectors
  logic [63:0] n_tgtlane;
  logic [63:0] n_tgtlane_b;
  logic [63:0] n_tgtlane_ref;
  logic [63:0] n_tgtlane_b_ref;
  for (genvar j = 0; j < 64; ++j) begin : g_n_tgtlane
    if (j == 5) begin : g_fewer
      always_ff @(posedge clk) begin
        if (rst) n_tgtlane[j] <= 1'b0;
        else begin
          if (en && idx == j) n_tgtlane[j] <= d;
          if (e2 && idx2 == j) n_tgtlane_b[j] <= 1'b1;
        end
      end
    end
    else begin : g_all
      always_ff @(posedge clk) begin
        if (rst) begin
          n_tgtlane[j] <= 1'b0;
          n_tgtlane_b[j] <= 1'b0;
        end
        else begin
          if (en && idx == j) n_tgtlane[j] <= d;
          if (e2 && idx2 == j) n_tgtlane_b[j] <= 1'b1;
        end
      end
    end
  end
  always_ff @(posedge clk) begin
    if (rst) begin
      n_tgtlane_ref <= '0;
      n_tgtlane_b_ref <= n_tgtlane_b_ref & 64'h20;
    end
    else begin
      if (en) n_tgtlane_ref[idx] <= d;
      if (e2) n_tgtlane_b_ref[idx2] <= 1'b1;
    end
  end

  // Not folded: one bit ORs two terms the others assign apart, beside another writer
  logic [63:0] n_orcnt;
  logic [63:0] n_orcnt_ref;
  logic n_orcnt_hold = 1'b0;
  always @(posedge clk) n_orcnt_hold <= cyc == 29;
  for (genvar j = 0; j < 64; ++j) begin : g_n_orcnt
    if (j == 63) begin : g_or
      always_ff @(posedge clk) begin
        if ((en && !n_orcnt_hold && idx == j) || (e2 && !n_orcnt_hold && idx2 == j))
          n_orcnt[j] <= d;
      end
    end
    else begin : g_two
      always_ff @(posedge clk) begin
        if (en && !n_orcnt_hold && idx == j) n_orcnt[j] <= d;
        if (e2 && !n_orcnt_hold && idx2 == j) n_orcnt[j] <= d;
      end
    end
  end
  always @(posedge clk) if (cyc == 30) n_orcnt[4] <= 1'b1;
  always_ff @(posedge clk) begin
    if (cyc == 30) n_orcnt_ref[4] <= 1'b1;
    else begin
      if (en) n_orcnt_ref[idx] <= d;
      if (e2) n_orcnt_ref[idx2] <= d;
    end
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    `checkh(p1, p1_ref);
    `checkh(p2, p2_ref);
    `checkh(p3, p3_ref);
    `checkh(p4, p4_ref);
    `checkh(p7_q, p7_q_ref);
    `checkh(n_vsel, n_vsel_ref);
    `checkh(n_pow2, n_pow2_ref);
    `checkh(n_short, n_short_ref);
    `checkh(n_part, n_part_ref);
    `checkh(n_perm, n_perm_ref);
    `checkh(n_rhs, n_rhs_ref);
    `checkh(n_enable, n_enable_ref);
    `checkh(n_other, n_other_ref);
    `checkh(n_force, n_force_ref);
    `checkh(n_rw, n_rw_ref);
    `checkh(n_clk, n_clk_ref);
    `checkh(n_signed, n_signed_ref);
    `checkh(n_wide, n_wide_ref);
    `checkh(n_call, n_call_ref);
    `checkh(n_order, n_order_ref);
    `checkh(n_order_q, n_order_q_ref);
    `checkh(n_unique, n_unique_ref);
    `checkh(n_one, n_one_ref);
    `checkh(n_asc, n_asc_ref);
    `checkh(n_offset, n_offset_ref);
    `checkh(p5, p5_ref);
    `checkh(p6, p6_ref);
    `checkh(n_expr, n_expr_ref);
    `checkh(n_cond, n_cond_ref);
    `checkh(n_else, n_else_ref);
    `checkh(n_dest, n_dest_ref);
    `checkh(n_dest_b, n_dest_b_ref);
    `checkh(n_struct, n_struct_ref);
    `checkh(n_pair, n_pair_ref);
    `checkh(n_two, n_two_ref);
    `checkh(n_block, n_block_ref);
    `checkd(n_arr == n_arr_ref, 1'b1);
    `checkh(n_always, n_always_ref);
    `checkh(n_vif, n_vif_ref);
    `checkh(n_rtgt, n_rtgt_ref);
    `checkh(n_rtgt_b, n_rtgt_b_ref);
    `checkh(n_noupd, n_noupd_ref);
    `checkh(n_multi, n_multi_ref);
    `checkh(n_multi_b, n_multi_b_ref);
    `checkh(n_else2, n_else2_ref);
    `checkh(n_else2_b, n_else2_b_ref);
    `checkh(n_index, n_index_ref);
    `checkh(n_rcond, n_rcond_ref);
    `checkh(n_forceable, n_forceable_ref);
    `checkh(n_split, n_split_ref);
    `checkh(n_bitsel[0], n_bitsel_ref[0]);
    `checkh(n_bitsel[7], n_bitsel_ref[7]);
    `checkh(n_bitsel[40], n_bitsel_ref[40]);
    `checkh(n_bitsel[63], n_bitsel_ref[63]);
    `checkh(n_xidx, n_xidx_ref);
    `checkh(n_catidx, n_catidx_ref);
    `checkh(n_seq, n_seq_ref);
    `checkh(n_seq_b, n_seq_b_ref);
    `checkh(n_rpol, n_rpol_ref);
    `checkh(n_extra, n_extra_ref);
    `checkh(n_tgtlane, n_tgtlane_ref);
    `checkh(n_tgtlane_b, n_tgtlane_b_ref);
    `checkh(n_orcnt, n_orcnt_ref);
    if (cyc == 200) begin
      `checkd($countones(p1) > 4, 1'b1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

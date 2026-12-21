// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The parity of a packed payload folds into a two-bit field of the same packed
// structure. A library whose combinational logic only seeds that field before
// it reads it per lane guards its combinational update. Logic that reads a bit
// it did not define first (not seeded, partly or conditionally seeded, another
// lane, the payload, a wider slice or the whole value), seeds from its previous
// value or another slice, reads before the seed, changes the loop counter, or
// writes it again after the fold keeps the guard off. Each real output keeps
// the caller from reusing results. The libraries that keep state between
// evaluations (T_SELF) are only compiled.

typedef struct packed {
  logic [83:0] pay;
  logic [1:0] par;
} wpar_t;

module sub_fold (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] ^= din[i];
  end
  assign dout = w;
endmodule

module ref_fold (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] ^= din[i];
  end
  assign dout = w;
endmodule

`ifdef T_SELF
module sub_nf_missing (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    for (int i = 0; i < $bits(din); i++) w.par[i%2] ^= din[i];
  end
  assign dout = w;
endmodule
`endif


`ifdef T_SELF
module sub_nf_onebit (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par[0] = 1'b1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] ^= din[i];
  end
  assign dout = w;
endmodule
`endif


`ifdef T_SELF
module sub_nf_cond (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    if (din[0]) w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] ^= din[i];
  end
  assign dout = w;
endmodule
`endif


module sub_nf_cross (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] = w.par[din[1]] ^ din[i];
  end
  assign dout = w;
endmodule

module ref_nf_cross (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] = w.par[din[1]] ^ din[i];
  end
  assign dout = w;
endmodule

module sub_nf_shift (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] = w[1+(i%2)] ^ din[i];
  end
  assign dout = w;
endmodule

module ref_nf_shift (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] = w[1+(i%2)] ^ din[i];
  end
  assign dout = w;
endmodule

module sub_nf_mod3 (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%3] ^= din[i];
  end
  assign dout = w;
endmodule

module ref_nf_mod3 (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%3] ^= din[i];
  end
  assign dout = w;
endmodule

module sub_nf_overlap (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] ^= din[i];
    w.par[0] ^= w.pay[0];
  end
  assign dout = w;
endmodule

module ref_nf_overlap (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] ^= din[i];
    w.par[0] ^= w.pay[0];
  end
  assign dout = w;
endmodule

`ifdef T_SELF
module sub_nf_whole (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] ^= din[i] ^ (^w);
  end
  assign dout = w;
endmodule
`endif


`ifdef T_SELF
module sub_nf_oldseed (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = {w.par[0], 1'b1};
    for (int i = 0; i < $bits(din); i++) w.par[i%2] ^= din[i];
  end
  assign dout = w;
endmodule
`endif

module sub_nf_before (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par[0] = w.par[1] ^ din[0];
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] ^= din[i];
  end
  assign dout = w;
endmodule

module ref_nf_before (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par[0] = w.par[1] ^ din[0];
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] ^= din[i];
  end
  assign dout = w;
endmodule

module sub_nf_offset (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w[2:1] = '1;
    for (int i = 0; i < $bits(din); i++) w[1+(i%2)] ^= din[i];
  end
  assign dout = w;
endmodule

module ref_nf_offset (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w[2:1] = '1;
    for (int i = 0; i < $bits(din); i++) w[1+(i%2)] ^= din[i];
  end
  assign dout = w;
endmodule

`ifdef T_SELF
module sub_nf_seedshift (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay[83:1] = din[83:1];
  always_comb begin
    w[2:1] = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] ^= din[i];
  end
  assign dout = w;
endmodule
`endif

module sub_nf_wide (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] = (^w[3:0]) ^ din[i];
  end
  assign dout = w;
endmodule

module ref_nf_wide (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) w.par[i%2] = (^w[3:0]) ^ din[i];
  end
  assign dout = w;
endmodule

module sub_nf_counter (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  /*verilator hier_block*/
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) begin
      w.par[i%2] ^= din[i];
      if (din[i]) i++;
    end
  end
  assign dout = w;
endmodule

module ref_nf_counter (
    input logic [83:0] din,
    output logic [85:0] dout,
    output real rout
);
  wpar_t w;
  assign rout = real'(din[15:0]);
  always_comb w.pay = din;
  always_comb begin
    w.par = '1;
    for (int i = 0; i < $bits(din); i++) begin
      w.par[i%2] ^= din[i];
      if (din[i]) i++;
    end
  end
  assign dout = w;
endmodule

module t (
    input clk
);
  logic [83:0] din = '0;
  int cyc = 0;
  logic [85:0] d_fold, r_fold;
  real s_fold, q_fold;
  sub_fold u_fold (.din, .dout(d_fold), .rout(s_fold));
  ref_fold f_fold (.din, .dout(r_fold), .rout(q_fold));
`ifdef T_SELF
  logic [85:0] d_nf_missing;
  real s_nf_missing;
  sub_nf_missing u_nf_missing (.din, .dout(d_nf_missing), .rout(s_nf_missing));
`endif
`ifdef T_SELF
  logic [85:0] d_nf_onebit;
  real s_nf_onebit;
  sub_nf_onebit u_nf_onebit (.din, .dout(d_nf_onebit), .rout(s_nf_onebit));
`endif
`ifdef T_SELF
  logic [85:0] d_nf_cond;
  real s_nf_cond;
  sub_nf_cond u_nf_cond (.din, .dout(d_nf_cond), .rout(s_nf_cond));
`endif
  logic [85:0] d_nf_cross, r_nf_cross;
  real s_nf_cross, q_nf_cross;
  sub_nf_cross u_nf_cross (.din, .dout(d_nf_cross), .rout(s_nf_cross));
  ref_nf_cross f_nf_cross (.din, .dout(r_nf_cross), .rout(q_nf_cross));
  logic [85:0] d_nf_shift, r_nf_shift;
  real s_nf_shift, q_nf_shift;
  sub_nf_shift u_nf_shift (.din, .dout(d_nf_shift), .rout(s_nf_shift));
  ref_nf_shift f_nf_shift (.din, .dout(r_nf_shift), .rout(q_nf_shift));
  logic [85:0] d_nf_mod3, r_nf_mod3;
  real s_nf_mod3, q_nf_mod3;
  sub_nf_mod3 u_nf_mod3 (.din, .dout(d_nf_mod3), .rout(s_nf_mod3));
  ref_nf_mod3 f_nf_mod3 (.din, .dout(r_nf_mod3), .rout(q_nf_mod3));
  logic [85:0] d_nf_overlap, r_nf_overlap;
  real s_nf_overlap, q_nf_overlap;
  sub_nf_overlap u_nf_overlap (.din, .dout(d_nf_overlap), .rout(s_nf_overlap));
  ref_nf_overlap f_nf_overlap (.din, .dout(r_nf_overlap), .rout(q_nf_overlap));
`ifdef T_SELF
  logic [85:0] d_nf_whole;
  real s_nf_whole;
  sub_nf_whole u_nf_whole (.din, .dout(d_nf_whole), .rout(s_nf_whole));
`endif

`ifdef T_SELF
  logic [85:0] d_nf_oldseed;
  real s_nf_oldseed;
  sub_nf_oldseed u_nf_oldseed (.din, .dout(d_nf_oldseed), .rout(s_nf_oldseed));
`endif
  logic [85:0] d_nf_before, r_nf_before;
  real s_nf_before, q_nf_before;
  sub_nf_before u_nf_before (.din, .dout(d_nf_before), .rout(s_nf_before));
  ref_nf_before f_nf_before (.din, .dout(r_nf_before), .rout(q_nf_before));
  logic [85:0] d_nf_offset, r_nf_offset;
  real s_nf_offset, q_nf_offset;
  sub_nf_offset u_nf_offset (.din, .dout(d_nf_offset), .rout(s_nf_offset));
  ref_nf_offset f_nf_offset (.din, .dout(r_nf_offset), .rout(q_nf_offset));
`ifdef T_SELF
  logic [85:0] d_nf_seedshift;
  real s_nf_seedshift;
  sub_nf_seedshift u_nf_seedshift (.din, .dout(d_nf_seedshift), .rout(s_nf_seedshift));
`endif
  logic [85:0] d_nf_wide, r_nf_wide;
  real s_nf_wide, q_nf_wide;
  sub_nf_wide u_nf_wide (.din, .dout(d_nf_wide), .rout(s_nf_wide));
  ref_nf_wide f_nf_wide (.din, .dout(r_nf_wide), .rout(q_nf_wide));
  logic [85:0] d_nf_counter, r_nf_counter;
  real s_nf_counter, q_nf_counter;
  sub_nf_counter u_nf_counter (.din, .dout(d_nf_counter), .rout(s_nf_counter));
  ref_nf_counter f_nf_counter (.din, .dout(r_nf_counter), .rout(q_nf_counter));
  function automatic logic [1:0] fold(input logic [83:0] d);
    logic [1:0] p = '1;
    for (int i = 0; i < 84; i++) p[i%2] ^= d[i];
    return p;
  endfunction

  always @(posedge clk) begin
    cyc <= cyc + 1;
    din <= {din[50:0], din[83:51]} ^ {28'(cyc * 32'h9e3779b9), 56'(cyc)};
    if (cyc > 1) begin
      `checkh(d_fold, {din, fold(din)});
      `checkh(d_fold, r_fold);
      `checkh(d_nf_cross, r_nf_cross);
      `checkh(d_nf_shift, r_nf_shift);
      `checkh(d_nf_mod3, r_nf_mod3);
      `checkh(d_nf_overlap, r_nf_overlap);
      `checkh(d_nf_before, r_nf_before);
      `checkh(d_nf_offset, r_nf_offset);
      `checkh(d_nf_wide, r_nf_wide);
      `checkh(d_nf_counter, r_nf_counter);
    end
    if (cyc == 90) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub_guard (
    input logic clk,
    input logic [94:0] m_didEval,
    input logic [7:0] arr_in[0:3],
    output logic [94:0] comb_out,
    output logic [31:0] seq_out,
    output real r_out
);
  /*verilator hier_block*/
  logic [31:0] acc = 32'd0;
  always_ff @(posedge clk) begin
    acc <= acc + {24'd0, arr_in[0]} + {24'd0, arr_in[3]} + m_didEval[31:0];
  end
  assign comb_out = m_didEval ^ {31'd0, arr_in[1], arr_in[2], acc, 16'h5a5a};
  assign seq_out = acc;
  assign r_out = $itor(acc);
endmodule

module sub_comb (
    input logic [94:0] wide_in,
    output logic [94:0] comb_out,
    output real r_out
);
  /*verilator hier_block*/
  assign comb_out = wide_in ^ 95'h0000_0000_0000_0000_0000_a5a5;
  assign r_out = $itor(wide_in[7:0]);
endmodule

module sub_noguard_io (
    input logic clk,
    input logic [7:0] din,
    output logic [7:0] dout
);
  /*verilator hier_block*/
  always_comb begin
    dout = din ^ 8'h3c;
    if (din == 8'hff) $write("never\n");
  end
endmodule

module sub_noguard_time (
    input logic [7:0] arr_in[0:1],
    output logic [63:0] tout
);
  /*verilator hier_block*/
  assign tout = {56'd0, arr_in[0]} + $time;
endmodule

module sub_noguard_rand (
    input logic [7:0] arr_in[0:1],
    output logic [31:0] rout,
    output real r_out
);
  /*verilator hier_block*/
  assign rout = {24'd0, arr_in[0]} ^ $urandom;
  assign r_out = 0.0;
endmodule

module sub_noguard_iff (
    input logic clk,
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  logic [7:0] q = 8'd0;
  always @(posedge clk iff (($urandom & 32'd1) != 0)) q <= q + din;
  assign dout = q;
  assign r_out = 0.0;
endmodule

module sub_noguard_sfmt (
    input logic [7:0] arr_in[0:1],
    output logic [127:0] sout,
    output real r_out
);
  /*verilator hier_block*/
  assign sout = 128'($sformatf("%0t", arr_in[0]));
  assign r_out = 0.0;
endmodule

module t (
    input logic clk
);
  int cyc = 0;
  logic [94:0] wide_in = 95'd0;
  logic [7:0] arr_in[0:3] = '{8'd0, 8'd0, 8'd0, 8'd0};
  logic [7:0] arr2[0:1] = '{8'd5, 8'd0};
  logic [94:0] comb_out;
  logic [94:0] pure_comb_out;
  logic [31:0] seq_out;
  real r_seq;
  real r_comb;
  logic [7:0] ng_out;
  logic [63:0] t_out;
  logic [31:0] rnd_out;
  logic [7:0] iff_out;
  logic [127:0] sfmt_out;
  real r_dummy1, r_dummy2, r_dummy3;
  logic [63:0] prev_t = 64'd0;

  sub_guard u_g (
      .clk(clk),
      .m_didEval(wide_in),
      .arr_in(arr_in),
      .comb_out(comb_out),
      .seq_out(seq_out),
      .r_out(r_seq)
  );
  sub_comb u_c (
      .wide_in(wide_in),
      .comb_out(pure_comb_out),
      .r_out(r_comb)
  );
  sub_noguard_io u_ng (
      .clk(clk),
      .din(arr_in[0]),
      .dout(ng_out)
  );
  sub_noguard_time u_nt (
      .arr_in(arr2),
      .tout(t_out)
  );
  sub_noguard_rand u_nr (
      .arr_in(arr2),
      .rout(rnd_out),
      .r_out(r_dummy1)
  );
  sub_noguard_iff u_niff (
      .clk(clk),
      .din(arr_in[0]),
      .dout(iff_out),
      .r_out(r_dummy2)
  );
  sub_noguard_sfmt u_nsfmt (
      .arr_in(arr2),
      .sout(sfmt_out),
      .r_out(r_dummy3)
  );

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) begin
      `checkh(pure_comb_out, 95'h0000_0000_0000_0000_0000_a5a5);
      `checkh(comb_out, 95'h0 ^ {31'd0, 8'd0, 8'd0, 32'd0, 16'h5a5a});
      `checkd(seq_out, 32'd0);
      `checkh(ng_out, 8'h3c);
      prev_t <= t_out;
      wide_in <= 95'h1234_5678_9abc_def0_0000_0005;
      arr_in[0] <= 8'd10;
      arr_in[1] <= 8'h11;
      arr_in[2] <= 8'h22;
      arr_in[3] <= 8'd20;
    end
    else if (cyc == 1) begin
      `checkh(pure_comb_out, 95'h1234_5678_9abc_def0_0000_0005 ^ 95'h0000_0000_0000_0000_0000_a5a5);
      `checkh(comb_out, 95'h1234_5678_9abc_def0_0000_0005 ^ {31'd0, 8'h11, 8'h22, 32'd0, 16'h5a5a});
      `checkh(ng_out, 8'd10 ^ 8'h3c);
    end
    else if (cyc == 2) begin
      `checkd(seq_out, 32'd35);
      `checkh(comb_out,
              95'h1234_5678_9abc_def0_0000_0005 ^ {31'd0, 8'h11, 8'h22, 32'd35, 16'h5a5a});
      wide_in[94] <= 1'b1;
      arr_in[2] <= 8'h33;
    end
    else if (cyc == 3) begin
      `checkd(seq_out, 32'd70);
      `checkh(
          pure_comb_out,
          (95'h1234_5678_9abc_def0_0000_0005 | (95'd1 << 94)) ^ 95'h0000_0000_0000_0000_0000_a5a5);
      `checkh(comb_out,
              (95'h1234_5678_9abc_def0_0000_0005 | (95'd1 << 94))
              ^ {31'd0, 8'h11, 8'h33, 32'd70, 16'h5a5a});
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

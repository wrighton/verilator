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
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  always_comb begin
    dout = din ^ 8'h3c;
    if (din == 8'hff) $write("never\n");
  end
  assign r_out = 0.0;
endmodule

module sub_noguard_time (
    input logic [7:0] arr_in[0:1],
    output logic [63:0] tout,
    output real r_out
);
  /*verilator hier_block*/
  assign tout = {56'd0, arr_in[0]} + $time;
  assign r_out = 0.0;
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

module sub_noguard_cpure (
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
`ifdef VERILATOR
  assign dout = din ^ 8'($cpure("0"));
`else
  assign dout = din;
`endif
  assign r_out = 0.0;
endmodule

module sub_noguard_new (
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  class Box;
  endclass
  Box box;
  always_comb begin
    box = new;
    dout = din;
  end
  assign r_out = 0.0;
endmodule

module sub_noguard_member (
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  class Offset;
    logic [7:0] v = 8'd3;
  endclass
  Offset off = new;
  assign dout = din + off.v;
  assign r_out = 0.0;
endmodule

module sub_noguard_public (
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  logic [7:0] pub  /*verilator public_flat_rw*/ = 8'h5a;
  assign dout = din ^ pub;
  assign r_out = 0.0;
endmodule

module sub_noguard_latch (
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  logic [7:0] held;
  always_latch begin
    if (din[0]) held = din;
    dout = held;
  end
  assign r_out = 0.0;
endmodule

module sub_noguard_loop (
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  logic [7:0] held;
  always_comb begin
    for (int i = 0; i < int'(din[2:0]); ++i) held = din;
    dout = held;
  end
  assign r_out = 0.0;
endmodule

module sub_noguard_return (
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  logic [7:0] held;
  function automatic void capture(input logic [7:0] x);
    if (x[0]) return;
    held = x;
  endfunction
  always_comb begin
    capture(din);
    dout = held;
  end
  assign r_out = 0.0;
endmodule

// A sampled value read only by clocked logic, which an evaluation with unchanged inputs does
// not run
module sub_guard_past (
    input logic clk,
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  always @(posedge clk) dout <= $past(din);
  assign r_out = 0.0;
endmodule

module sub_noguard_strobe (
    input logic clk,
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  always @(posedge clk) if (din == 8'hff) $strobe("never");
  assign dout = din;
  assign r_out = 0.0;
endmodule

module sub_noguard_export (
    input logic [7:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  export "DPI-C" function sub_noguard_export_f;
  function automatic int sub_noguard_export_f();
    return 1;
  endfunction
  assign dout = din;
  assign r_out = 0.0;
endmodule

module sub_noguard_inout (
    input logic [7:0] din,
    inout wire [7:0] bus,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  assign dout = din ^ bus;
  assign r_out = 0.0;
endmodule

module sub_noguard_elems (
    input logic [7:0] din[0:1024],
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  assign dout = din[0] ^ din[1024];
  assign r_out = 0.0;
endmodule

module sub_noguard_words (
    input logic [32768:0] din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  assign dout = din[7:0] ^ din[32768:32761];
  assign r_out = 0.0;
endmodule

module sub_noguard_real (
    input real din,
    output logic [7:0] dout,
    output real r_out
);
  /*verilator hier_block*/
  assign dout = 8'($rtoi(din));
  assign r_out = din;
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
  real r_dummy1, r_dummy2, r_dummy3, r_dummy4, r_dummy5;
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
      .dout(ng_out),
      .r_out(r_dummy4)
  );
  sub_noguard_time u_nt (
      .arr_in(arr2),
      .tout(t_out),
      .r_out(r_dummy5)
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

  // Libraries whose combinational evaluation is not guarded still compute their outputs
  logic [7:0] cpure_out, new_out, member_out, public_out, latch_out, loop_out, return_out;
  logic [7:0] past_out, strobe_out, export_out, inout_out, elems_out, words_out;
  logic [7:0] real_out;
  logic [7:0] ng_in = 8'd0;
  logic [7:0] ng_in2 = 8'd0;
  real r_ng[13];
  wire [7:0] bus = ng_in2;
  logic [7:0] elems_in[0:1024];
  logic [32768:0] words_in;
  real real_in;
  always_comb begin
    elems_in = '{default: ng_in2};
    words_in = {ng_in2, 32753'd0, ng_in};
    real_in = $itor(ng_in);
  end

  sub_noguard_cpure u_ncpure (
      .din(ng_in),
      .dout(cpure_out),
      .r_out(r_ng[11])
  );
  sub_noguard_new u_nnew (
      .din(ng_in),
      .dout(new_out),
      .r_out(r_ng[12])
  );
  sub_noguard_member u_nmember (
      .din(ng_in),
      .dout(member_out),
      .r_out(r_ng[0])
  );
  sub_noguard_public u_npublic (
      .din(ng_in),
      .dout(public_out),
      .r_out(r_ng[1])
  );
  sub_noguard_latch u_nlatch (
      .din(ng_in),
      .dout(latch_out),
      .r_out(r_ng[2])
  );
  sub_noguard_loop u_nloop (
      .din(ng_in),
      .dout(loop_out),
      .r_out(r_ng[3])
  );
  sub_noguard_return u_nreturn (
      .din(ng_in2),
      .dout(return_out),
      .r_out(r_ng[4])
  );
  sub_guard_past u_npast (
      .clk(clk),
      .din(ng_in),
      .dout(past_out),
      .r_out(r_ng[5])
  );
  sub_noguard_strobe u_nstrobe (
      .clk(clk),
      .din(ng_in),
      .dout(strobe_out),
      .r_out(r_ng[6])
  );
  sub_noguard_export u_nexport (
      .din(ng_in),
      .dout(export_out),
      .r_out(r_ng[7])
  );
  sub_noguard_inout u_ninout (
      .din(ng_in),
      .bus(bus),
      .dout(inout_out),
      .r_out(r_ng[8])
  );
  sub_noguard_elems u_nelems (
      .din(elems_in),
      .dout(elems_out),
      .r_out(r_ng[9])
  );
  sub_noguard_words u_nwords (
      .din(words_in),
      .dout(words_out),
      .r_out(r_ng[10])
  );
  sub_noguard_real u_nreal (
      .din(real_in),
      .dout(real_out),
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
      ng_in <= 8'h11;
      ng_in2 <= 8'h22;
    end
    else if (cyc == 1) begin
      `checkh(pure_comb_out, 95'h1234_5678_9abc_def0_0000_0005 ^ 95'h0000_0000_0000_0000_0000_a5a5);
      `checkh(comb_out, 95'h1234_5678_9abc_def0_0000_0005 ^ {31'd0, 8'h11, 8'h22, 32'd0, 16'h5a5a});
      `checkh(ng_out, 8'd10 ^ 8'h3c);
      `checkh(cpure_out, 8'h11);
      `checkh(new_out, 8'h11);
      `checkh(member_out, 8'h14);
      `checkh(public_out, 8'h4b);
      `checkh(latch_out, 8'h11);
      `checkh(loop_out, 8'h11);
      `checkh(return_out, 8'h22);
      `checkh(strobe_out, 8'h11);
      `checkh(export_out, 8'h11);
      `checkh(inout_out, 8'h11 ^ 8'h22);
      `checkh(elems_out, 8'h00);
      `checkh(words_out, 8'h11 ^ 8'h22);
      `checkh(real_out, 8'h11);
    end
    else if (cyc == 2) begin
      `checkd(seq_out, 32'd35);
      `checkh(comb_out,
              95'h1234_5678_9abc_def0_0000_0005 ^ {31'd0, 8'h11, 8'h22, 32'd35, 16'h5a5a});
      wide_in[94] <= 1'b1;
      ng_in <= 8'h10;
      ng_in2 <= 8'h33;
      arr_in[2] <= 8'h33;
    end
    else if (cyc == 3) begin
      `checkd(seq_out, 32'd70);
      `checkh(latch_out, 8'h11);
      `checkh(loop_out, 8'h11);
      `checkh(return_out, 8'h22);
      `checkh(past_out, 8'h11);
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

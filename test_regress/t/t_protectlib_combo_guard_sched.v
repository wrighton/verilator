// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Libraries without a named event of their own, beside an event elsewhere in the design,
// whose combinational update may skip an evaluation with unchanged inputs

module sub_sguard_plain (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  logic [31:0] r = 32'd0;
  logic seen = 1'b0;
  initial begin
    @(posedge clk);
    seen = 1'b1;
  end
  always_ff @(posedge clk) r <= r + {24'd0, din};
  assign dout = r ^ {24'd0, din} ^ {32{seen}};
endmodule

// The pass action of an assertion, run when an evaluation notes it pending
module sub_sguard_pass (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  logic [31:0] cnt = 32'd0;
  logic [31:0] hits = 32'd0;
  initial
    forever begin
      @(posedge clk);
      cnt = cnt + {24'd0, din};
    end
  ap :
  assert property (@(posedge clk) ##1 1'b1) hits = hits + 32'd1;
  assign dout = cnt ^ (hits << 8);
endmodule

// The action of a cover, run likewise
module sub_sguard_cover (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  logic [31:0] cnt = 32'd0;
  logic [31:0] hits = 32'd0;
  initial
    forever begin
      @(posedge clk);
      cnt = cnt + 32'd1;
    end
  cp :
  cover property (@(posedge clk) ##2 1'b1) hits = hits + 32'd3;
  assign dout = cnt ^ hits ^ {24'd0, din};
endmodule

// A nonblocking assignment to a class member with an event control, its update pending
// while the inputs change
module sub_sguard_nba (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  class Box;
    int v;
  endclass
  Box b = new;
  logic [31:0] o = 32'd0;
  always @(negedge clk) b.v <= @(posedge clk) int'(din);
  always begin
    @(posedge clk);
    o = o + b.v;
  end
  assign dout = o;
endmodule

// Libraries with a named event of their own, or with the queue of nonblocking assignments
// of the reactive region set, whose combinational update is not guarded

module sub_snoguard_array (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  event e[2];
  logic [31:0] cnt = 32'd0;
  always begin
    @(posedge clk);
    ->e[din[0]];
  end
  always begin
    @(e[1]);
    cnt = cnt + 32'd1;
  end
  assign dout = cnt;
endmodule

module sub_snoguard_struct (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  typedef struct {
    event e;
    int k;
  } se_t;
  se_t s;
  logic [31:0] cnt = 32'd0;
  always begin
    @(posedge clk);
    if (din[2]) ->s.e;
  end
  always begin
    @(s.e);
    cnt = cnt + 32'd1;
  end
  assign dout = cnt;
endmodule

interface ev_if;
  event e;
endinterface

module sub_snoguard_iface (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  ev_if ifc ();
  logic [31:0] cnt = 32'd0;
  always begin
    @(posedge clk);
    if (din[4]) ->ifc.e;
  end
  always begin
    @(ifc.e);
    cnt = cnt + 32'd1;
  end
  assign dout = cnt;
endmodule

module sub_snoguard_renba (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  class Box;
    int v;
  endclass
  Box b = new;
  logic [31:0] o = 32'd0;
  initial
    forever begin
      @(posedge clk);
      o = b.v + {24'd0, din};
    end
  ap :
  assert property (@(posedge clk) ##1 1'b1) b.v <= b.v + 1;
  assign dout = o;
endmodule

module t (
    input logic clk
);
  int cyc = 0;
  logic [7:0] din = 8'd0;
  logic [31:0] lfsr = 32'h1;
  logic [31:0] plain_out, pass_out, cover_out, nba_out;
  logic [31:0] array_out, struct_out, iface_out, renba_out;

  // A named event here, in the files every library is verilated from
  event top_ev;
  int top_n = 0;
  always begin
    @(posedge clk);
    ->top_ev;
  end
  always @(top_ev) top_n++;

  sub_sguard_plain u_plain (
      .clk(clk),
      .din(din),
      .dout(plain_out)
  );
  sub_sguard_pass u_pass (
      .clk(clk),
      .din(din),
      .dout(pass_out)
  );
  sub_sguard_cover u_cover (
      .clk(clk),
      .din(din),
      .dout(cover_out)
  );
  sub_sguard_nba u_nba (
      .clk(clk),
      .din(din),
      .dout(nba_out)
  );
  sub_snoguard_array u_array (
      .clk(clk),
      .din(din),
      .dout(array_out)
  );
  sub_snoguard_struct u_struct (
      .clk(clk),
      .din(din),
      .dout(struct_out)
  );
  sub_snoguard_iface u_iface (
      .clk(clk),
      .din(din),
      .dout(iface_out)
  );
  sub_snoguard_renba u_renba (
      .clk(clk),
      .din(din),
      .dout(renba_out)
  );

  // The same logic in this model, which the libraries must match
  logic [31:0] p_r = 32'd0;
  logic p_seen = 1'b0;
  initial begin
    @(posedge clk);
    p_seen = 1'b1;
  end
  always_ff @(posedge clk) p_r <= p_r + {24'd0, din};
  logic [31:0] a_cnt = 32'd0;
  logic [31:0] a_hits = 32'd0;
  initial
    forever begin
      @(posedge clk);
      a_cnt = a_cnt + {24'd0, din};
    end
  m_ap :
  assert property (@(posedge clk) ##1 1'b1) a_hits = a_hits + 32'd1;
  logic [31:0] c_cnt = 32'd0;
  logic [31:0] c_hits = 32'd0;
  initial
    forever begin
      @(posedge clk);
      c_cnt = c_cnt + 32'd1;
    end
  m_cp :
  cover property (@(posedge clk) ##2 1'b1) c_hits = c_hits + 32'd3;
  class MBox;
    int v;
  endclass
  MBox n_b = new;
  logic [31:0] n_o = 32'd0;
  always @(negedge clk) n_b.v <= @(posedge clk) int'(din);
  always begin
    @(posedge clk);
    n_o = n_o + n_b.v;
  end
  event y_e[2];
  logic [31:0] y_cnt = 32'd0;
  always begin
    @(posedge clk);
    ->y_e[din[0]];
  end
  always begin
    @(y_e[1]);
    y_cnt = y_cnt + 32'd1;
  end
  logic [31:0] s_cnt = 32'd0;
  event s_e;
  always begin
    @(posedge clk);
    if (din[2]) ->s_e;
  end
  always begin
    @(s_e);
    s_cnt = s_cnt + 32'd1;
  end
  logic [31:0] i_cnt = 32'd0;
  event i_e;
  always begin
    @(posedge clk);
    if (din[4]) ->i_e;
  end
  always begin
    @(i_e);
    i_cnt = i_cnt + 32'd1;
  end
  MBox r_b = new;
  logic [31:0] r_o = 32'd0;
  initial
    forever begin
      @(posedge clk);
      r_o = r_b.v + {24'd0, din};
    end
  m_rp :
  assert property (@(posedge clk) ##1 1'b1) r_b.v <= r_b.v + 1;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    // Inputs held for one to four cycles, so that most updates see unchanged inputs
    lfsr <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
    if (lfsr[1:0] == 2'd0) din <= lfsr[15:8];
    if (cyc == 100) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  always @(negedge clk) begin
    `checkh(plain_out, p_r ^ {24'd0, din} ^ {32{p_seen}});
    `checkh(pass_out, a_cnt ^ (a_hits << 8));
    `checkh(cover_out, c_cnt ^ c_hits ^ {24'd0, din});
    `checkh(nba_out, n_o);
    `checkh(array_out, y_cnt);
    `checkh(struct_out, s_cnt);
    `checkh(iface_out, i_cnt);
    `checkh(renba_out, r_o);
    `checkh(top_n, cyc);
  end
endmodule

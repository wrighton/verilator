// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Libraries whose suspended processes resume only on a change of a sensitivity
// expression, so their combinational update may skip an evaluation with unchanged inputs

module sub_tguard_edge (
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

module sub_tguard_wait (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  logic [31:0] cnt = 32'd0;
  always begin
    wait (din[0]);
    cnt = cnt + 32'd1;
    wait (!din[0]);
    cnt = cnt + 32'd16;
  end
  assign dout = cnt ^ {din, 24'd0};
endmodule

module sub_tguard_change (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  logic [23:0] cnt = 24'd0;
  logic [7:0] last = 8'd0;
  always begin
    @(din);
    last = din ^ cnt[7:0];
    cnt = cnt + 24'd1;
  end
  assign dout = {last, cnt};
endmodule

module sub_tguard_task (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  logic [31:0] cnt = 32'd0;
  task automatic waitClocks(input int n);
    repeat (n) @(posedge clk);
  endtask
  initial
    forever begin
      waitClocks(2);
      cnt = cnt + {24'd0, din};
    end
  assign dout = cnt;
endmodule

module sub_tguard_disable (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  logic [31:0] cnt = 32'd0;
  initial begin : count
    forever begin
      @(posedge clk);
      if (din == 8'h33) disable count;
      cnt = cnt + 32'd1;
    end
  end
  assign dout = cnt + {24'd0, din};
endmodule

module sub_tguard_comb (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  // A suspended process, so the model using the library does not reuse its results
  logic tk = 1'b0;
  initial
    forever begin
      @(posedge clk);
      tk = ~tk;
    end
  always_comb begin
    dout = {tk, 23'd0, din};
    begin : clear
      if (din[0]) disable clear;
      dout = 32'd0;
    end
  end
endmodule

// A nonblocking assignment to a class member, committed through the queue of such
// assignments, which an evaluation empties before it returns
module sub_tguard_nba (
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
  always begin
    @(posedge clk);
    b.v <= b.v + int'(din);
    o = b.v;
  end
  assign dout = o;
endmodule

// Libraries whose combinational update is not guarded: a fork join, kept out
// conservatively, a process waiting forever, which uses the delay scheduler, and a wait
// in a class method, whose sensitivity expression is impure

module sub_tnoguard_fork (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  logic [31:0] cnt = 32'd0;
  always begin
    fork
      @(posedge clk);
      @(din);
    join
    cnt = cnt + 32'd1;
  end
  assign dout = cnt;
endmodule

module sub_tnoguard_forever (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  logic [31:0] cnt = 32'd0;
  always begin
    @(posedge clk);
    cnt = cnt + {24'd0, din};
    if (din == 8'hff) wait (0);
  end
  assign dout = cnt;
endmodule

module sub_tnoguard_dynamic (
    input logic clk,
    input logic [7:0] din,
    output logic [31:0] dout
);
  /*verilator hier_block*/
  class Waiter;
    int v;
    task automatic waitFor(int value);
      wait (v == value);
    endtask
  endclass
  Waiter w = new;
  logic [31:0] cnt = 32'd0;
  always_ff @(posedge clk) w.v <= int'(din[1:0]);
  always begin
    w.waitFor(3);
    cnt = cnt + 32'd1;
    @(posedge clk);
  end
  assign dout = cnt;
endmodule

module t (
    input logic clk
);
  int cyc = 0;
  logic [7:0] din = 8'd0;
  logic [31:0] lfsr = 32'h1;
  logic [31:0] edge_out, wait_out, change_out, task_out, disable_out, comb_out;
  logic [31:0] fork_out, forever_out, dynamic_out, nba_out;

  sub_tguard_edge u_edge (
      .clk(clk),
      .din(din),
      .dout(edge_out)
  );
  sub_tguard_wait u_wait (
      .clk(clk),
      .din(din),
      .dout(wait_out)
  );
  sub_tguard_change u_change (
      .clk(clk),
      .din(din),
      .dout(change_out)
  );
  sub_tguard_task u_task (
      .clk(clk),
      .din(din),
      .dout(task_out)
  );
  sub_tguard_disable u_disable (
      .clk(clk),
      .din(din),
      .dout(disable_out)
  );
  sub_tguard_comb u_comb (
      .clk(clk),
      .din(din),
      .dout(comb_out)
  );
  sub_tnoguard_fork u_fork (
      .clk(clk),
      .din(din),
      .dout(fork_out)
  );
  sub_tnoguard_forever u_forever (
      .clk(clk),
      .din(din),
      .dout(forever_out)
  );
  sub_tnoguard_dynamic u_dynamic (
      .clk(clk),
      .din(din),
      .dout(dynamic_out)
  );
  sub_tguard_nba u_nba (
      .clk(clk),
      .din(din),
      .dout(nba_out)
  );

  // The same logic in this model, which the libraries must match
  logic [31:0] e_r = 32'd0;
  logic e_seen = 1'b0;
  initial begin
    @(posedge clk);
    e_seen = 1'b1;
  end
  always_ff @(posedge clk) e_r <= e_r + {24'd0, din};
  logic [31:0] w_cnt = 32'd0;
  always begin
    wait (din[0]);
    w_cnt = w_cnt + 32'd1;
    wait (!din[0]);
    w_cnt = w_cnt + 32'd16;
  end
  logic [23:0] c_cnt = 24'd0;
  logic [7:0] c_last = 8'd0;
  always begin
    @(din);
    c_last = din ^ c_cnt[7:0];
    c_cnt = c_cnt + 24'd1;
  end
  logic [31:0] t_cnt = 32'd0;
  initial
    forever begin
      repeat (2) @(posedge clk);
      t_cnt = t_cnt + {24'd0, din};
    end
  logic [31:0] d_cnt = 32'd0;
  initial begin : count
    forever begin
      @(posedge clk);
      if (din == 8'h33) disable count;
      d_cnt = d_cnt + 32'd1;
    end
  end

  logic m_tk = 1'b0;
  initial
    forever begin
      @(posedge clk);
      m_tk = ~m_tk;
    end
  logic [31:0] f_cnt = 32'd0;
  always begin
    fork
      @(posedge clk);
      @(din);
    join
    f_cnt = f_cnt + 32'd1;
  end
  logic [31:0] v_cnt = 32'd0;
  always begin
    @(posedge clk);
    v_cnt = v_cnt + {24'd0, din};
    if (din == 8'hff) wait (0);
  end
  class Waiter;
    int v;
    task automatic waitFor(int value);
      wait (v == value);
    endtask
  endclass
  Waiter y_w = new;
  logic [31:0] y_cnt = 32'd0;
  always_ff @(posedge clk) y_w.v <= int'(din[1:0]);
  always begin
    y_w.waitFor(3);
    y_cnt = y_cnt + 32'd1;
    @(posedge clk);
  end
  class Box;
    int v;
  endclass
  Box n_b = new;
  logic [31:0] n_o = 32'd0;
  always begin
    @(posedge clk);
    n_b.v <= n_b.v + int'(din);
    n_o = n_b.v;
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    // Inputs held for one to four cycles, so that most updates see unchanged inputs
    lfsr <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
    if (lfsr[1:0] == 2'd0) din <= (lfsr[15:8] == 8'hff) ? 8'h33 : lfsr[15:8];
    if (cyc == 60) din <= 8'h33;
    if (cyc == 100) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  always @(negedge clk) begin
    `checkh(edge_out, e_r ^ {24'd0, din} ^ {32{e_seen}});
    `checkh(wait_out, w_cnt ^ {din, 24'd0});
    `checkh(change_out, {c_last, c_cnt});
    `checkh(task_out, t_cnt);
    `checkh(disable_out, d_cnt + {24'd0, din});
    `checkh(comb_out, din[0] ? {m_tk, 23'd0, din} : 32'd0);
    `checkh(fork_out, f_cnt);
    `checkh(forever_out, v_cnt);
    `checkh(dynamic_out, y_cnt);
    `checkh(nba_out, n_o);
  end
endmodule

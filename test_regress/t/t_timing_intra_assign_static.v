// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

`timescale 1ns / 1ps

// Edge-sensitive processes whose only timing controls are the constant intra-assignment delays of
// their nonblocking assignments, which do not suspend them (IEEE 1800-2023 9.4.5), stay static, if
// not split. Other processes delaying updates, and those split, which would otherwise run their
// parts out of order around what the assignments evaluate when they execute, are still
// suspendable.

// A relay as below, with the delay from a port
module relay_port (
    input logic clk,
    input logic [7:0] dly,
    output int q
);
  logic armed = 1'b0;
  int rd = 1;
  always @(posedge clk) begin
    q <= #dly rd;
    armed = 1'b1;
  end
  always @(posedge armed) rd = 7;
endmodule

module delay_src (
    output wire [7:0] dly
);
  wire [7:0] one = 8'd1;
  assign dly = one;
endmodule

module t;
  logic clk = 1'b0;
  logic [7:0] d = 8'd0;
  always #5 clk = ~clk;

  // Static
  logic [7:0] q_ff;
  int t_ff[$];
  always_ff @(posedge clk) q_ff <= #1 d;
  always @(q_ff) t_ff.push_back(int'($time));

  // Static, not split, as its statements depend on each other
  logic [7:0] q_one;
  int h_one[$];
  always @(posedge clk) begin
    logic [7:0] t_one;
    t_one = d + 8'd1;
    q_one <= #1 t_one;
  end
  always @(q_one) h_one.push_back(int'(q_one));

  // Split, so suspendable: what the assignment evaluates comes before the relay that the next
  // statement triggers changes it
  logic armed = 1'b0;
  logic [7:0] rd = 8'd1;
  logic [7:0] q_relay;
  logic [7:0] h_relay[$];
  always @(posedge clk) begin
    q_relay <= #1 rd;
    armed = 1'b1;
  end
  always @(posedge armed) rd = 8'd7;
  always @(q_relay) h_relay.push_back(q_relay);

  // Likewise, with delays from ports or an expression known to be constant only late
  int q_port, q_out, q_expr;
  relay_port u_port (
      .clk(clk),
      .dly(8'd1),
      .q(q_port)
  );
  wire [7:0] dly_out;
  delay_src u_src (.dly(dly_out));
  relay_port u_out (
      .clk(clk),
      .dly(dly_out),
      .q(q_out)
  );
  logic [7:0] one = 8'd1;
  wire [7:0] dly_expr = one & 8'hff;
  relay_port u_expr (
      .clk(clk),
      .dly(dly_expr),
      .q(q_expr)
  );
  int h_port[$], h_out[$], h_expr[$];
  always @(q_port) h_port.push_back(q_port);
  always @(q_out) h_out.push_back(q_out);
  always @(q_expr) h_expr.push_back(q_expr);

  // Split, so suspendable, evaluating the value and the target when it executes
  int cnt = 0;
  int k = 0;
  int q_cap;
  int h_cap[$];
  int arr[4];
  always @(posedge clk) begin
    q_cap <= #1 cnt;
    arr[k%4] <= #1 10 + k;
    cnt = cnt + 1;
    k = k + 1;
  end
  always @(q_cap) h_cap.push_back(q_cap);

  // Suspendable: sensitive to a change, not an edge
  logic [7:0] q_comb;
  int t_comb[$];
  always @(d) q_comb <= #2 d;
  always @(q_comb) t_comb.push_back(int'($time));

  // Suspendable: a delayed trigger, an event control, a blocking delay
  event ev;
  int n_ev = 0;
  logic [7:0] q_evc, m_nb, m_blk;
  always @(posedge clk)->>#3 ev;
  always @(ev) n_ev += 1;
  always @(posedge clk) q_evc <= @(negedge clk) d;
  always @(posedge clk) begin
    m_nb <= #1 d;
    #2 m_blk = d;
  end

  // Suspendable: from an inlined task
  logic [7:0] q_tk;
  task automatic set_tk(input logic [7:0] v);
    q_tk <= #1 v;
  endtask
  always @(posedge clk) set_tk(d);

  initial begin
    #2 d = 8'd1;
    #10 d = 8'd2;
    #10 d = 8'd3;
    #20;
    `checkd(q_ff, 8'd3);
    `checkd(t_ff.size(), 3);
    foreach (t_ff[i]) `checkd(t_ff[i], 6 + 10 * i);
    `checkd(h_relay.size(), 2);
    `checkd(h_relay[0], 8'd1);
    `checkd(h_relay[1], 8'd7);
    `checkd(h_one.size(), 3);
    foreach (h_one[i]) `checkd(h_one[i], i + 2);
    `checkd(h_port.size(), 2);
    `checkd(h_port[0], 1);
    `checkd(h_port[1], 7);
    `checkd(h_out.size(), 2);
    `checkd(h_out[0], 1);
    `checkd(h_out[1], 7);
    `checkd(h_expr.size(), 2);
    `checkd(h_expr[0], 1);
    `checkd(h_expr[1], 7);
    `checkd(h_cap.size(), 3);
    foreach (h_cap[i]) `checkd(h_cap[i], i + 1);
    `checkd(arr[0], 10);
    `checkd(arr[1], 11);
    `checkd(arr[2], 12);
    `checkd(arr[3], 13);
    `checkd(q_comb, 8'd3);
    `checkd(t_comb.size(), 3);
    foreach (t_comb[i]) `checkd(t_comb[i], 4 + 10 * i);
    `checkd(n_ev, 4);
    `checkd(q_evc, 8'd3);
    `checkd(m_nb, 8'd3);
    `checkd(m_blk, 8'd3);
    `checkd(q_tk, 8'd3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

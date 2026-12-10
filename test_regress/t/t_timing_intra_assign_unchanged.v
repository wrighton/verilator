// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%0x exp='h%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

`timescale 1ns / 1ps

// Nonblocking assignments with intra-assignment delays updating their targets to values they
// already hold or will hold make no update events (IEEE 1800-2023 4.3, 9.4.5, 10.4.2): each
// target changes at the same times and to the same values as a reference updated the same way,
// also written with another delay, though not run, with repeated values, delays longer than the
// clock period, several assignments in a process, and other writers; event and level-sensitive
// waits see each change.

module t;
  logic clk = 1'b0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [31:0] lfsr = 32'h1;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    lfsr <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
  end

  // Data holding its value for most cycles, as sampled by the last clock edge
  logic [6:0] d7 = 7'd0;
  logic [6:0] d7_prev = 7'd0;
  logic [64:0] d65 = 65'd0;
  logic [64:0] d65_prev = 65'd0;
  always @(posedge clk) begin
    if (lfsr[2:0] == 3'd0) d7 <= lfsr[10:4];
    if (lfsr[4:2] == 3'd0) d65 <= {lfsr, ~lfsr, lfsr[5]};
    d7_prev <= d7;
    d65_prev <= d65;
  end

  // Test: repeated and changed values, narrow and wide
  logic [6:0] a = 7'd0;
  logic [6:0] a_ref = 7'd0;
  logic [64:0] w = 65'd0;
  logic [64:0] w_ref = 65'd0;
  always @(posedge clk) a <= #1 d7;
  always @(posedge clk) w <= #1 d65;
  always @(posedge clk)
    if (cyc[20]) a_ref <= #2 d7;
    else a_ref <= #1 d7;
  always @(posedge clk)
    if (cyc[20]) w_ref <= #2 d65;
    else w_ref <= #1 d65;
  int t_a[$], t_a_ref[$], t_w[$], t_w_ref[$];
  logic [6:0] v_a[$], v_a_ref[$];
  logic [64:0] v_w[$], v_w_ref[$];
  always @(a) begin
    t_a.push_back(int'($time));
    v_a.push_back(a);
  end
  always @(a_ref) begin
    t_a_ref.push_back(int'($time));
    v_a_ref.push_back(a_ref);
  end
  always @(w) begin
    t_w.push_back(int'($time));
    v_w.push_back(w);
  end
  always @(w_ref) begin
    t_w_ref.push_back(int'($time));
    v_w_ref.push_back(w_ref);
  end
  // Each change wakes a level-sensitive wait
  int n_wait = 0;
  initial begin
    static logic [6:0] seen = 7'd0;
    forever begin
      wait (a != seen);
      seen = a;
      ++n_wait;
    end
  end
  always @(negedge clk) begin
    if (cyc > 1) begin
      `checkh(a, d7_prev);
      `checkh(w, d65_prev);
    end
  end

  // Test: a process handle, of the std package
  initial begin
    process p;
    p = process::self();
    if (p == null) `stop;
  end

  // Test: several targets updated by a process
  logic [6:0] s1 = 7'd0;
  logic [64:0] s2 = 65'd0;
  always @(posedge clk) begin
    s1 <= #1 d7;
    s2 <= #1 d65;
  end
  always @(negedge clk) begin
    if (cyc > 1) begin
      `checkh(s1, d7_prev);
      `checkh(s2, d65_prev);
    end
  end

  // Test: the first update, to the value an initialized target does not hold
  logic [6:0] v = 7'h55;
  always @(posedge clk) v <= #1 d7;
  always @(negedge clk) `checkh(v, d7_prev);

  // Test: a delay longer than the clock period, values changing and changing back within it
  logic [14:0] dab = 15'h1234;
  always @(posedge clk) if (lfsr[1:0] == 2'd0) dab <= ~dab;
  logic [14:0] o = 15'd0;
  logic [14:0] o_ref = 15'd0;
  always @(posedge clk) o <= #23 dab;
  always @(posedge clk)
    if (cyc[20]) o_ref <= #24 dab;
    else o_ref <= #23 dab;
  int t_o[$], t_o_ref[$];
  logic [14:0] v_o[$], v_o_ref[$];
  always @(o) begin
    t_o.push_back(int'($time));
    v_o.push_back(o);
  end
  always @(o_ref) begin
    t_o_ref.push_back(int'($time));
    v_o_ref.push_back(o_ref);
  end

  // Test: several assignments in a process sensitive to two edges
  logic rst_n = 1'b1;
  logic [32:0] d33 = 33'd0;
  always @(posedge clk) if (lfsr[3:1] == 3'd0) d33 <= {lfsr[0], lfsr};
  logic [32:0] m = 33'd0;
  logic [32:0] m_ref = 33'd0;
  always @(posedge clk or negedge rst_n)
    if (!rst_n) m <= #3 33'd0;
    else m <= #3 d33;
  always @(posedge clk or negedge rst_n)
    if (!rst_n) m_ref <= #3 33'd0;
    else if (cyc[20]) m_ref <= #4 d33;
    else m_ref <= #3 d33;
  int t_m[$], t_m_ref[$];
  logic [32:0] v_m[$], v_m_ref[$];
  always @(m) begin
    t_m.push_back(int'($time));
    v_m.push_back(m);
  end
  always @(m_ref) begin
    t_m_ref.push_back(int'($time));
    v_m_ref.push_back(m_ref);
  end
  initial begin
    #102 rst_n = 1'b0;
    #1 rst_n = 1'b1;
    #200 rst_n = 1'b0;
    #20 rst_n = 1'b1;
  end

  // Test: other writers, so each update is made: another process, other delays, a blocking
  // assignment, and a force; then the value of the last update is the target's again
  logic [6:0] dz = 7'd0;
  always @(posedge clk) if (cyc == 3) dz <= lfsr[6:0] | 7'h1;
  logic [6:0] x2 = 7'd0;
  always @(posedge clk) if (cyc != 30) x2 <= #1 dz;
  always @(posedge clk) if (cyc == 30) x2 <= #1 ~dz;
  // An update with a longer delay scheduled before one with a shorter delay is made after it
  logic yclk = 1'b0;
  logic [6:0] y = 7'd0;
  always @(posedge clk or posedge yclk) begin
    if (cyc == 40 && !yclk) y <= #2 ~dz;
    else y <= #1 dz;
  end
  initial #405.5 yclk = 1'b1;
  logic [6:0] z = 7'd0;
  always @(posedge clk) z <= #1 dz;
  initial #453 z = ~dz;
  logic [6:0] f = 7'd0;
  bit forced = 1'b0;
  always @(posedge clk) f <= #1 dz;
  initial begin
    #503 force f = ~dz;
    forced = 1'b1;
    #20 release f;
    forced = 1'b0;
  end
  // VPI may force it, or write it
  logic [6:0] fv  /*verilator forceable*/ = 7'd0;
  always @(posedge clk) fv <= #1 dz;
  logic [6:0] pv  /*verilator public_flat_rw*/ = 7'd0;
  always @(posedge clk) pv <= #1 dz;
  always @(negedge clk) begin
    if (cyc > 5) begin
      `checkh(fv, dz);
      `checkh(pv, dz);
      if (cyc != 31) `checkh(x2, dz);
      if (cyc != 41) `checkh(y, dz);
      `checkh(z, dz);
      if (!forced) `checkh(f, dz);
    end
  end

  always @(posedge clk) begin
    if (cyc == 300) begin
      `checkd(t_a.size(), t_a_ref.size());
      `checkd(t_w.size(), t_w_ref.size());
      `checkd(t_o.size(), t_o_ref.size());
      `checkd(t_m.size(), t_m_ref.size());
      `checkd(t_a == t_a_ref, 1'b1);
      `checkd(t_w == t_w_ref, 1'b1);
      `checkd(t_o == t_o_ref, 1'b1);
      `checkd(t_m == t_m_ref, 1'b1);
      `checkd(v_a == v_a_ref, 1'b1);
      `checkd(v_w == v_w_ref, 1'b1);
      `checkd(v_o == v_o_ref, 1'b1);
      `checkd(v_m == v_m_ref, 1'b1);
      `checkd(n_wait, t_a.size());
      // Values changed in some cycles, and were repeated in others
      `checkd(t_a.size() > 10 && t_a.size() < 200, 1'b1);
      `checkd(t_w.size() > 10 && t_w.size() < 200, 1'b1);
      `checkd(t_o.size() > 10 && t_o.size() < 200, 1'b1);
      `checkd(t_m.size() > 10 && t_m.size() < 200, 1'b1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

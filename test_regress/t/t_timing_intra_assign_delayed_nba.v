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

// Updates of nonblocking assignments with intra-assignment delays, which are scheduled events,
// not processes (IEEE 1800-2023 9.4.5): performed in the order the assignments executed
// (IEEE 1800-2023 4.6, 10.4.2), with a zero delay in the current time step
// (IEEE 1800-2023 4.9.4), also where processes have handles, at the delay evaluated when the
// assignment executes, not affected by 'disable fork', 'wait fork' or killing the process, and
// dropped by $finish

module t;
  logic clk = 1'b0;
  int q_after, q_var, q_imp, q_dis, q_wait, q_zero, q_never, q_ev;
  int q_fin = 0;
  int q_zfin = 0;
  int d = 1;
  int n_get = 0;
  int t_wait = -1;
  logic in = 1'b0;
  logic sh1 = 1'b0, sh2 = 1'b0;
  int t_var[$], t_imp[$], t_dis[$], t_zero[$], t_sh2[$];
  event ev;
  int n_ev = 0;
  process p_kill, p_zero;
  int q_kill, q_zmix;
  int n_killed_resumed = 0;
  int z_seen = -1;

  function automatic int get_d();
    ++n_get;
    return d;
  endfunction

  always #5 clk = ~clk;

  // Delayed before the process resuming at the same time, so enqueued before it, as the
  // assignment executes first (IEEE 1800-2023 10.4.2)
  initial begin
    q_after <= #1 1;
    #1 q_after <= 2;
  end
  // The delay is evaluated when the assignment executes
  initial begin
    q_var <= #d 7;
    d = 5;
  end
  initial begin
    #10 q_imp <= #(get_d()) 8;
    d = 3;
  end
  // Not a subprocess
  initial begin
    q_dis <= #4 9;
    disable fork;
  end
  initial begin
    q_wait <= #50 1;
    wait fork;
    t_wait = int'($time);
  end
  initial #20 q_zero <= #0 1;
  // Waiting in the time queue with the update of the process, which is killed
  initial begin
    p_kill = process::self();
    q_kill <= #5 4;
    #5 n_killed_resumed += 1;
  end
  initial #4 p_kill.kill();
  // Waiting for #0 after the update of the process, so resumed after the update is enqueued, but
  // before it is committed
  initial begin
    #30 p_zero = process::self();
    q_zmix <= #0 1;
    #0 z_seen = q_zmix;
  end
  initial q_never <= #(64'hffff_ffff_ffff_ffff) 1;
  initial q_fin <= #1000 1;
  // Still processes
  initial q_ev <= @(negedge clk) 3;
  initial ->>#2 ev;
  always @(ev) n_ev += 1;

  // IEEE 1800-2023 10.4.2 Example 6
  int q_ex6 = 0;
  initial #8 q_ex6 <= #8 1;
  initial #12 q_ex6 <= #4 0;
  initial #17 `checkd(q_ex6, 0);
  // Before the update of an assignment executing when due
  int q_late;
  initial #3 q_late <= 5;
  initial #1 q_late <= #2 6;
  initial #4 `checkd(q_late, 5);
  // Also of a process waiting since before the delayed assignment executed
  int q_first;
  initial #10 q_first <= 5;
  initial #8 q_first <= #2 6;
  initial #11 `checkd(q_first, 5);
  int q_both;
  initial #2 q_both <= 5;
  initial q_both <= #2 6;
  initial #3 `checkd(q_both, 5);
  // Also of logic triggered when due
  int q_clk;
  always @(posedge clk) if ($time == 15) q_clk <= 5;
  initial #13 q_clk <= #2 6;
  initial #16 `checkd(q_clk, 5);
  // Due together, in the order executed
  int q_two;
  initial #1 q_two <= #5 1;
  initial #2 q_two <= #4 2;
  initial #7 `checkd(q_two, 2);
  // A zero delay updates in the order executed, as without a delay
  int q_zord;
  initial begin
    #4 q_zord <= #0 1;
    q_zord <= 2;
    #1 `checkd(q_zord, 2);
  end
  int q_zafter;
  initial begin
    #4 q_zafter <= 1;
    q_zafter <= #0 2;
    #1 `checkd(q_zafter, 2);
  end
  int q_zclk;
  always @(posedge clk) begin
    if ($time == 25) begin
      q_zclk <= #0 1;
      q_zclk <= 2;
    end
  end
  initial #26 `checkd(q_zclk, 2);
  // Also where a task called in the Reactive region too keeps the update a process
  class UpdCls;
    int q = 0;
    int q0 = 0;
    int qn = 0;
    task upd();
      q <= #8 1;
    endtask
    task upd0();
      q0 <= #0 1;
    endtask
    task updNever();
      qn <= #(64'hffff_ffff_ffff_ffff) 1;
    endtask
  endclass
  UpdCls c_mix = new;
  assert property (@(posedge clk) 1) begin
    c_mix.upd();
    c_mix.upd0();
    c_mix.updNever();
  end
  initial begin
    #1 c_mix.upd();
    #1 c_mix.q <= #7 2;
    #8 `checkd(c_mix.q, 2);
  end
  initial begin
    #3 c_mix.upd0();
    c_mix.q0 <= 2;
    c_mix.updNever();
    #1 `checkd(c_mix.q0, 2);
    `checkd(c_mix.qn, 0);
  end

  always @(posedge clk) begin
    sh1 <= #1 in;
    sh2 <= #1 sh1;
  end

  always @(q_var) t_var.push_back(int'($time));
  always @(q_imp) t_imp.push_back(int'($time));
  always @(q_dis) t_dis.push_back(int'($time));
  always @(q_zero) t_zero.push_back(int'($time));
  always @(sh2) t_sh2.push_back(int'($time));

  initial begin
    #2 in = 1'b1;
    #10 in = 1'b0;
    #48;
    `checkd(q_after, 2);
    `checkd(q_var, 7);
    `checkd(t_var.size(), 1);
    `checkd(t_var[0], 1);
    `checkd(q_imp, 8);
    `checkd(t_imp.size(), 1);
    `checkd(t_imp[0], 15);
    `checkd(n_get, 1);
    `checkd(q_dis, 9);
    `checkd(t_dis.size(), 1);
    `checkd(t_dis[0], 4);
    `checkd(q_wait, 1);
    `checkd(t_wait, 0);
    `checkd(q_zero, 1);
    `checkd(t_zero.size(), 1);
    `checkd(t_zero[0], 20);
    `checkd(q_never, 0);
    `checkd(q_kill, 4);
    `checkd(n_killed_resumed, 0);
    `checkd(q_zmix, 1);
    `checkd(z_seen, 0);
    `checkd(q_ev, 3);
    `checkd(n_ev, 1);
    `checkd(t_sh2.size(), 2);
    `checkd(t_sh2[0], 16);
    `checkd(t_sh2[1], 26);
    // Due in the current time step, so updated before $finish, as without a delay
    q_zfin <= #0 1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
  final begin
    `checkd(q_fin, 0);
    `checkd(q_zfin, 1);
  end
endmodule

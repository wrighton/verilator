// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Subroutine call match items run at each match of their single-cycle sequence,
// in each repetition of it (IEEE 1800-2023 16.9.2, 16.11)
module t (
    input clk
);

  int cyc;
  reg [63:0] crc;

  wire a = crc[0];
  wire b = crc[4];
  wire c = crc[8];
  wire [3:0] v = crc[15:12];
  wire dis = crc[2];

  default clocking @(posedge clk);
  endclocking

  int n_ant = 0, n_cons = 0, n_top = 0, n_seq = 0, n_first = 0, n_second = 0;
  int sum_v = 0, n_cons_fail = 0, n_top_fail = 0, n_dis = 0, n_cover = 0, sum_local = 0;
  int exp_ticks = 0, exp_a = 0, exp_ac = 0, exp_sum_v = 0, exp_a_ndis = 0, exp_sum_av = 0;
  int n_rep = 0, n_rep_then = 0, n_rep_or1 = 0, n_rep_or2 = 0, n_rep_seq = 0;
  int n_rep_cons = 0, n_rep_fail = 0;
  int exp_rep = 0, exp_rep_seq = 0, exp_rep_cons = 0, exp_rep_fail = 0;

  // A task and void functions with side effects on module variables
  task inc_ant;
    n_ant++;
  endtask
  function void inc(int which);
    case (which)
      1: n_cons++;
      2: n_top++;
      3: n_seq++;
      4: n_first++;
      6: n_dis++;
      7: n_cover++;
      default: n_second += n_first;
    endcase
  endfunction
  function void add(int x);
    sum_v += x;
  endfunction
  function void add_local(int x);
    sum_local += x;
  endfunction
  function void inc_rep();
    n_rep++;
  endfunction
  function void inc_rep_then();
    n_rep_then++;
  endfunction
  function void inc_rep_or1();
    n_rep_or1++;
  endfunction
  function void inc_rep_or2();
    n_rep_or2++;
  endfunction
  function void inc_rep_seq();
    n_rep_seq++;
  endfunction
  function void inc_rep_cons();
    n_rep_cons++;
  endfunction

  sequence s_call;
    (a, inc(3));
  endsequence

  // A call reading a local variable assigned by an earlier match item
  property p_local;
    int x;
    (a, x = int'(v), add_local(x)) |-> 1;
  endproperty

  // Antecedent: runs whenever a matches, whether or not the consequent holds
  assert property ((a, inc_ant()) |-> 1);
  // Consequent: runs only when c matches, so not on a failure
  assert property (a |-> (c, inc(1), add(int'(v))))
  else n_cons_fail++;
  // Whole property, a sequence instance, and calls in order
  assert property ((a, inc(2)))
  else n_top_fail++;
  assert property (s_call |-> 1);
  assert property ((a, inc(4), inc(5)) |-> 1);
  // A system task
  assert property ((a, $display("[match_call] display")) |-> 1);
  // Not run while disabled
  assert property (disable iff (dis) (a, inc(6)) |-> 1);
  assert property (p_local);
  cover property ((a, inc(7)));
  // Repetition: runs at each repetition of each attempt (IEEE 1800-2023 16.9.2)
  // verilator lint_off SIDEEFFECT
  cover property ((a, inc_rep())[*2]);
  cover property ((a, inc_rep_then())[*2] ##1 b);
  cover property ((a, inc_rep_or1())[*2] or (a, inc_rep_or2())[*2]);
  cover property (((a, inc_rep_seq()) ##1 b)[*2]);
  assert property (a |-> (b, inc_rep_cons())[*2])
  else n_rep_fail++;
  // verilator lint_on SIDEEFFECT

  logic a_q = 0, a_q2 = 0, b_q = 0, ab_q = 0;
  always @(posedge clk) begin
    a_q <= a;
    a_q2 <= a_q;
    b_q <= b;
    ab_q <= a && b;
    if (a) exp_rep <= exp_rep + (a_q ? 2 : 1);
    if (a) exp_rep_seq <= exp_rep_seq + (a_q2 && b_q ? 2 : 1);
    if (b) exp_rep_cons <= exp_rep_cons + (a ? 1 : 0) + (ab_q ? 1 : 0);
    else exp_rep_fail <= exp_rep_fail + (a ? 1 : 0) + (ab_q ? 1 : 0);
    exp_ticks <= exp_ticks + 1;
    if (a) exp_a <= exp_a + 1;
    if (a) exp_sum_av <= exp_sum_av + int'(v);
    if (a && !dis) exp_a_ndis <= exp_a_ndis + 1;
    if (a && c) begin
      exp_ac <= exp_ac + 1;
      exp_sum_v <= exp_sum_v + int'(v);
    end
  end

  // Stimulus on negedge so properties sample stable values
  always @(negedge clk) begin
`ifdef TEST_VERBOSE
    $write("[%0t] cyc==%0d crc=%x a=%b b=%b c=%b\n", $time, cyc, crc, a, b, c);
`endif
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 0) begin
      crc <= 64'h5aef0c8d_d70a4497;
    end
    else if (cyc == 99) begin
      `checkh(crc, 64'hc77bb9b3784ea091);
      `checkd(n_ant, exp_a);
      `checkd(n_cons, exp_ac);
      `checkd(sum_v, exp_sum_v);
      `checkd(n_cons_fail, exp_a - exp_ac);
      `checkd(n_top, exp_a);
      `checkd(n_top_fail, exp_ticks - exp_a);
      `checkd(n_seq, exp_a);
      `checkd(n_first, exp_a);
      `checkd(n_second, exp_a * (exp_a + 1) / 2);
      `checkd(n_dis, exp_a_ndis);
      `checkd(sum_local, exp_sum_av);
      `checkd(n_cover, exp_a);
      `checkd(n_rep, exp_rep);
      `checkd(n_rep_then, exp_rep);
      `checkd(n_rep_or1, exp_rep);
      `checkd(n_rep_or2, exp_rep);
      `checkd(n_rep_seq, exp_rep_seq);
      `checkd(n_rep_cons, exp_rep_cons);
      `checkd(n_rep_fail, exp_rep_fail);
      `checkd(exp_a, 49);
      `checkd(exp_ac, 23);
      `checkd(exp_sum_v, 211);
      `checkd(exp_rep, 72);
      `checkd(exp_rep_cons, 43);
      `checkd(exp_rep_fail, 34);
      `checkd(exp_rep_seq, 62);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

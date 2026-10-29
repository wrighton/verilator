// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  int cyc = 0;
  logic a_high = 1'b1;
  logic a_low = 1'b0;
  logic a_drop = 1'b1;

  // Weak always [m:$] is a pure safety property: it has no end-of-trace
  // obligation, so it can only fail (else fires), once per failing tick.
  int high_fail_q[$];
  int low0_fail_q[$];
  int low2_fail_q[$];
  int drop_fail_q[$];

  // Constant-true input: never fails at any tick.
  assert property (@(posedge clk) always[2: $] a_high)
  else high_fail_q.push_back(cyc);

  // Constant-false input, m=0: fails at every observed tick.
  assert property (@(posedge clk) always[0: $] a_low)
  else low0_fail_q.push_back(cyc);

  // Constant-false input, m=2: fails at every tick once the window is live.
  assert property (@(posedge clk) always[2: $] a_low)
  else low2_fail_q.push_back(cyc);

  // a_drop is high then drops at cyc 5 and stays low: deterministic single
  // transition, so Verilator and others agree on the failing ticks exactly.
  assert property (@(posedge clk) always[2: $] a_drop)
  else drop_fail_q.push_back(cyc);

  // Under an implication: a_dip is sampled low at cyc 7 only, a_dip2 at cyc 7 and 8, and
  // a_dip3 at cyc 8 only
  logic a_dip = 1'b1;
  logic a_dip2 = 1'b1;
  logic a_dip3 = 1'b1;
  int impl0_fail_q[$];
  int impl0_now_fail_q[$];
  int impl0_after_fail_q[$];
  int impl0_twice_fail_q[$];
  int impl2_fail_q[$];
  assert property (@(posedge clk) cyc == 3 |-> always[0: $] a_dip)
  else impl0_fail_q.push_back(cyc);
  assert property (@(posedge clk) cyc == 7 |-> always[0: $] a_dip)
  else impl0_now_fail_q.push_back(cyc);
  assert property (@(posedge clk) cyc == 8 |-> always[0: $] a_dip)
  else impl0_after_fail_q.push_back(cyc);
  // The attempt ends at its first failure
  assert property (@(posedge clk) cyc == 3 |-> always[0: $] a_dip2)
  else impl0_twice_fail_q.push_back(cyc);
  // A weak unbounded always never holds before the end of simulation, so an attempt passes
  // only vacuously, and it is never covered
  int impl0_pass_q[$];
  int impl0_pass_fails = 0;
  int unb_cover = 0;
  assert property (@(posedge clk) cyc == 3 |-> always[0: $] a_dip) impl0_pass_q.push_back(cyc);
  else ++impl0_pass_fails;
  cover property (@(posedge clk) always[1: $] a_dip) ++unb_cover;
  // An attempt failing on its first tick is not held to fail again
  int impl0_entry_fail_q[$];
  assert property (@(posedge clk) cyc == 7 |-> always[0: $] a_dip2)
  else impl0_entry_fail_q.push_back(cyc);
  assert property (@(posedge clk) cyc == 3 |-> always[2: $] a_dip3)
  else impl2_fail_q.push_back(cyc);
  // Of no pass action: a property if or case of a true other branch, an always of a true
  // operand, which never fails, and a negated always, which fails only at the end
  // The whole property of an unbounded always never passes before the end of simulation
  int whole_passes = 0;
  assert property (@(posedge clk) always [0:$] a_high) ++whole_passes;
  int if_fail_q[$];
  int case_fail_q[$];
  int true_fails = 0;
  int not_fails = 0;
  assert property (@(posedge clk) if (cyc == 3) always [0:$] a_dip else 1'b1)
  else if_fail_q.push_back(cyc);
  assert property (@(posedge clk) case (cyc) 3: always [0:$] a_dip; default: 1'b1; endcase)
  else case_fail_q.push_back(cyc);
  assert property (@(posedge clk) (always [0:$] 1'b1) or a_dip)
  else ++true_fails;
  assert property (@(posedge clk) cyc == 3 |-> not always [0:$] a_dip)
  else ++not_fails;
  // Of no pass action: aborts over the whole property, and an operand of a function call
  int accept_fails = 0;
  int x_fail_q[$];
  int reject_fail_q[$];
  int func_fail_q[$];
  function automatic bit dip_of(int which);
    return which == 1 ? a_dip : a_high;
  endfunction
  assert property (@(posedge clk) accept_on (cyc == 7) always [0:$] a_dip)
  else ++accept_fails;
  assert property (@(posedge clk) accept_on (1'bx) always [0:$] a_dip)
  else x_fail_q.push_back(cyc);
  assert property (@(posedge clk) reject_on (cyc == 9) always [0:$] a_dip)
  else reject_fail_q.push_back(cyc);
  assert property (@(posedge clk) cyc == 3 |-> always [0:$] dip_of(1))
  else func_fail_q.push_back(cyc);

  // Unranged always is always [0:$], also under other property operators
  int bare_impl_fail_q[$];
  int bare_nonovl_fail_q[$];
  int bare_if_fail_q[$];
  assert property (@(posedge clk) cyc == 3 |-> always a_dip)
  else bare_impl_fail_q.push_back(cyc);
  assert property (@(posedge clk) cyc == 3 |=> always a_dip)
  else bare_nonovl_fail_q.push_back(cyc);
  assert property (@(posedge clk) if (cyc == 3) always a_dip)
  else bare_if_fail_q.push_back(cyc);

  always @(posedge clk) begin
    cyc <= cyc + 1;
    a_dip <= cyc != 6;
    a_dip2 <= cyc != 6 && cyc != 7;
    a_dip3 <= cyc != 7;
    if (cyc >= 4) a_drop <= 1'b0;
    if (cyc == 19) begin
      // Counts pinned to Verilator (NFA per-cycle reject). The all-fail windows do not
      // include the end-of-simulation tick, as the $finish below takes effect before the
      // properties are sampled for this cycle; see the sva lessons "multi-cycle
      // end-of-simulation offset" note.
      `checkd(high_fail_q.size(), 0);
      `checkd(low0_fail_q.size(), 19);
      `checkd(low2_fail_q.size(), 17);
      `checkd(drop_fail_q[0], 5);  // All others: 6; first fail tick: a_drop sampled low from cyc 5
      `checkd(impl0_fail_q.size(), 1);
      `checkd(impl0_fail_q[0], 7);
      `checkd(impl0_now_fail_q.size(), 1);
      `checkd(impl0_now_fail_q[0], 7);
      `checkd(impl0_after_fail_q.size(), 0);
      `checkd(impl0_twice_fail_q.size(), 1);
      `checkd(impl0_twice_fail_q[0], 7);
      `checkd(impl0_entry_fail_q.size(), 1);
      `checkd(impl0_entry_fail_q[0], 7);
      // Vacuous on the ticks to 18 but 3, also on 7, where the attempt of 3 fails
      `checkd(impl0_pass_q.size(), 18);
      `checkd(impl0_pass_fails, 1);
      `checkd(unb_cover, 0);
      `checkd(whole_passes, 0);
      `checkd(if_fail_q.size(), 1);
      `checkd(if_fail_q[0], 7);
      `checkd(case_fail_q.size(), 1);
      `checkd(case_fail_q[0], 7);
      `checkd(true_fails, 0);
      `checkd(accept_fails, 0);
      `checkd(x_fail_q.size(), 1);
      `checkd(x_fail_q[0], 7);
      `checkd(reject_fail_q.size(), 2);
      `checkd(reject_fail_q[0], 7);
      `checkd(reject_fail_q[1], 9);
      `checkd(func_fail_q.size(), 1);
      `checkd(func_fail_q[0], 7);
      `checkd(not_fails, 0);
      `checkd(impl2_fail_q.size(), 1);
      `checkd(impl2_fail_q[0], 8);
      `checkd(bare_impl_fail_q.size(), 1);
      `checkd(bare_impl_fail_q[0], 7);
      `checkd(bare_nonovl_fail_q.size(), 1);
      `checkd(bare_nonovl_fail_q[0], 7);
      `checkd(bare_if_fail_q.size(), 1);
      `checkd(bare_if_fail_q[0], 7);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule

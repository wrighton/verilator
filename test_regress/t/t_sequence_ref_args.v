// DESCRIPTION: Verilator: Formal arguments of sequences and properties as bodies, counts and bounds
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 PlanV GmbH
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);
  int cyc = 0;
  logic a, b, c;

  sequence seq_ab; a && b; endsequence
  // A sequence instance in another sequence, passed a sequence instance as its actual argument.
  // No cyclic dependency (IEEE 1800-2023 16.8). Each match ends where 'b' is low.
  int nested_fails = 0;
  sequence seq_then_c(sig); sig ##1 c; endsequence
  sequence seq_nested;
    seq_then_c(
        seq_ab
    );
  endsequence
  assert property (@(posedge clk) seq_nested |-> b)
  else nested_fails++;

  localparam int DLY = 2;
  logic d, e;
  // Formal arguments used as repetition counts and $past tick counts, whose actual
  // arguments are elaboration-time constants (IEEE 1800-2023 16.8). Each holds with one
  // actual argument and fails with another; goto and nonconsecutive repetition failures
  // are counted once per failing tick, as attempts started on several ticks fail together.
  logic f;
  int rep_fails = 0;
  int rep_range_fails = 0;
  int goto_fails = 0;
  int nonconsec_fails = 0;
  int past_fails = 0;
  int rep_other_fails = 0;
  int rep_range_other_fails = 0;
  int goto_other_fails = 0;
  int nonconsec_other_fails = 0;
  int past_other_fails = 0;
  property prop_rep(sig1, sig2, n);
    sig1 |-> sig2 [* n];
  endproperty
  property prop_goto(sig1, sig2, n);
    sig1 [-> n] |-> sig2;
  endproperty
  property prop_nonconsec(sig1, sig2, n);
    sig1 [= n] |-> sig2;
  endproperty
  property prop_past(sig1, sig2, n);
    sig1 |-> $past(
        sig2, n
    );
  endproperty
  // A property instance passing its own formal argument on
  property prop_past_outer(untyped cnt);
    prop_past(
        e, d, cnt
    );
  endproperty
  sequence seq_rep_range(logic sig, int lo, int hi); sig [* lo: hi]; endsequence
  property prop_rep_range(untyped lo, untyped hi);
    @(posedge clk) d |-> seq_rep_range(
        f, lo, hi
    );
  endproperty
  assert property (@(posedge clk) prop_rep(d, f, DLY + 1))
  else rep_fails++;

  assert property (prop_rep_range(DLY, DLY + 1))
  else rep_range_fails++;
  assert property (@(posedge clk) prop_goto(f, f, DLY + 1))
  else goto_fails++;
  assert property (@(posedge clk) prop_nonconsec(e, !d, 1))
  else nonconsec_fails++;
  assert property (@(posedge clk) prop_past(e, d, DLY))
  else past_fails++;
  assert property (@(posedge clk) e |-> prop_past_outer(DLY))
  else past_fails++;
  assert property (@(posedge clk) prop_rep(d, f, DLY + 2))
  else rep_other_fails++;
  assert property (@(posedge clk) d |-> seq_rep_range(f, DLY + 2, DLY + 3))
  else rep_range_other_fails++;
  time goto_fail_time = 0;
  time nonconsec_fail_time = 0;
  assert property (@(posedge clk) prop_goto(f, e, DLY))
  else begin
    if (goto_fail_time != $time) goto_other_fails++;
    goto_fail_time = $time;
  end
  assert property (@(posedge clk) prop_nonconsec(f, d, DLY))
  else begin
    if (nonconsec_fail_time != $time) nonconsec_other_fails++;
    nonconsec_fail_time = $time;
  end
  assert property (@(posedge clk) prop_past(e, d, DLY - 1))
  else past_other_fails++;
  assert property (@(posedge clk) e |-> prop_past_outer(DLY - 1))
  else past_other_fails++;

  // Likewise for formal arguments used as always range bounds (IEEE 1800-2023 16.12.11)
  int always_fails = 0;
  int always_other_fails = 0;
  property prop_always(sig1, sig2, lo, hi);
    sig1 |-> always[lo: hi] sig2;
  endproperty
  property prop_s_always(untyped hi);
    @(posedge clk) d |-> s_always[0: hi] f;
  endproperty
  property prop_always_unbounded(untyped lo);
    @(posedge clk) d |-> always[lo: $] !f;
  endproperty
  assert property (@(posedge clk) prop_always(d, f, DLY - 2, DLY))
  else always_fails++;
  assert property (prop_s_always(DLY))
  else always_fails++;
  assert property (prop_always_unbounded(DLY + 1))
  else always_fails++;
  assert property (@(posedge clk) prop_always(d, f, DLY - 1, DLY + 1))
  else always_other_fails++;
  assert property (prop_s_always(DLY + 1))
  else always_other_fails++;
  assert property (prop_always_unbounded(DLY))
  else always_other_fails++;

  // Sequence whose body is only a formal argument, or only a variable: alone, in a sequence,
  // and in a property instanced in an implication. Each fails once, except the sequence.
  int formal_fails = 0;
  int formal_seq_fails = 0;
  int formal_prop_fails = 0;
  int var_prop_fails = 0;
  sequence seq_formal(logic sig); sig; endsequence
  sequence seq_var; e; endsequence
  property prop_formal;
    seq_formal(
        e
    );
  endproperty
  property prop_var;
    seq_var;
  endproperty
  assert property (@(posedge clk) seq_formal(!e))
  else formal_fails++;
  assert property (@(posedge clk) d |-> seq_formal(1'b1) ##DLY seq_var)
  else formal_seq_fails++;
  assert property (@(posedge clk) d |-> prop_formal)
  else formal_prop_fails++;
  assert property (@(posedge clk) d |-> prop_var)
  else var_prop_fails++;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    d <= (cyc == 2);
    e <= (cyc == 4);
    f <= (cyc >= 2 && cyc <= 4);
    case (cyc)
      2, 5: begin
        a <= 1'b1;
        b <= 1'b1;
      end
      3, 6: begin
        b <= 1'b0;
        c <= 1'b1;
      end  // c stays high for |=> check
    endcase
    if (cyc == 10) begin
      `checkd(rep_fails, 0)
      `checkd(rep_range_fails, 0)
      `checkd(goto_fails, 0)
      `checkd(nonconsec_fails, 0)
      `checkd(past_fails, 0)
      `checkd(rep_other_fails, 1)
      `checkd(rep_range_other_fails, 1)
      `checkd(goto_other_fails, 1)
      `checkd(nonconsec_other_fails, 2)
      `checkd(past_other_fails, 2)
      `checkd(always_fails, 0)
      `checkd(always_other_fails, 3)
      `checkd(formal_fails, 1)
      `checkd(formal_seq_fails, 0)
      `checkd(formal_prop_fails, 1)
      `checkd(var_prop_fails, 1)
      `checkd(nested_fails, 2)
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

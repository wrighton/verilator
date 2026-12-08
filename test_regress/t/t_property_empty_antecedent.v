// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An empty match of the antecedent of |-> starts no consequent (IEEE 1800-2023 F.5.3), so each
// such property fails on the same ticks as its form with only the nonempty matches.

module t;
  bit clk = 0;
  always #5 clk = ~clk;

  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0];
  wire b = crc[4];
  wire c = crc[9];

  int fail_star = 0;
  int fail_plus = 0;
  assert property (@(posedge clk) a [*] |-> b)
  else fail_star <= fail_star + 1;
  assert property (@(posedge clk) a [+] |-> b)
  else fail_plus <= fail_plus + 1;

  int fail_range0 = 0;
  int fail_range1 = 0;
  assert property (@(posedge clk) a [* 0: 2] |-> b)
  else fail_range0 <= fail_range0 + 1;
  assert property (@(posedge clk) a [* 1: 2] |-> b)
  else fail_range1 <= fail_range1 + 1;

  int fail_or0 = 0;
  int fail_or1 = 0;
  assert property (@(posedge clk) (a [* 0: 1] or c [* 0: 1]) |-> b)
  else fail_or0 <= fail_or0 + 1;
  assert property (@(posedge clk) (a or c) |-> b)
  else fail_or1 <= fail_or1 + 1;

  // Also an 'or' with one operand that may match empty, beside a repetition of a count above
  // zero, which stays as it is; as its operands never match on one tick, each attempt fails at most
  // once, on the tick without a or b, or on the second of two with a and the last without b
  wire na = !a;
  int fail_or2 = 0;
  int fail_rep = 0;
  int ref_rep = 0;
  bit prev_a = 0;
  assert property (@(posedge clk) (a [* 0: 1] or c) |-> b)
  else fail_or2 <= fail_or2 + 1;
  assert property (@(posedge clk) (a [* 2] or na [* 0: 1]) |-> b)
  else fail_rep <= fail_rep + 1;
  always @(posedge clk) begin
    if ((!a && !b) || (prev_a && a && !b)) ref_rep <= ref_rep + 1;
    prev_a <= a;
  end

  // Also with a match item or a function call in the other operand
  wire d = crc[13];
  wire q = crc[17];
  function automatic bit pass_e(bit e);
    return e;
  endfunction
  int fail_item = 0;
  int fail_call = 0;
  int ref_item = 0;
  int ref_call = 0;
  bit prev_fail = 0;
  bit prev_dq = 0;
  // verilator lint_off SIDEEFFECT
  // verilog_format: off
  property p_item;
    bit temp;
    (a [* 0: 1] or ((d, temp = q) ##1 temp)) |-> b;
  endproperty
  // verilog_format: on
  assert property (@(posedge clk) p_item)
  else fail_item <= fail_item + 1;
  // verilator lint_on SIDEEFFECT
  assert property (@(posedge clk) (a [* 0: 1] or pass_e(crc[20])) |-> b)
  else fail_call <= fail_call + 1;
  // An attempt of p_item fails on its tick with a and not b, or else on the next tick without b
  // after d and q
  always @(posedge clk) begin
    if ((a && !b) || (prev_dq && !prev_fail && !b)) ref_item <= ref_item + 1;
    if ((a || crc[20]) && !b) ref_call <= ref_call + 1;
    prev_fail <= a && !b;
    prev_dq <= d && q;
  end

  int fail_throughout0 = 0;
  int fail_throughout1 = 0;
  assert property (@(posedge clk) (c throughout a [* 0: 2]) |-> b)
  else fail_throughout0 <= fail_throughout0 + 1;
  assert property (@(posedge clk) (c throughout a [* 1: 2]) |-> b)
  else fail_throughout1 <= fail_throughout1 + 1;

  // An 'or' of 18, whose operands are all false on every other tick
  wire [17:0] w = cyc[0] ? crc[17:0] : 18'h0;
  int fail_chain0 = 0;
  int fail_chain1 = 0;
  int ref_chain = 0;
  assert property (@(posedge clk) (
      w[0] [* 0: 1] or w[1] [* 0: 1] or w[2] [* 0: 1] or w[3] [* 0: 1] or w[4] [* 0: 1] or
      w[5] [* 0: 1] or w[6] [* 0: 1] or w[7] [* 0: 1] or w[8] [* 0: 1] or w[9] [* 0: 1] or
      w[10] [* 0: 1] or w[11] [* 0: 1] or w[12] [* 0: 1] or w[13] [* 0: 1] or w[14] [* 0: 1] or
      w[15] [* 0: 1] or w[16] [* 0: 1] or w[17] [* 0: 1]) |-> b)
  else fail_chain0 <= fail_chain0 + 1;
  assert property (@(posedge clk) (
      w[0] or w[1] or w[2] or w[3] or w[4] or w[5] or w[6] or w[7] or w[8] or w[9] or w[10] or
      w[11] or w[12] or w[13] or w[14] or w[15] or w[16] or w[17]) |-> b)
  else fail_chain1 <= fail_chain1 + 1;
  always @(posedge clk) if (|w && !b) ref_chain <= ref_chain + 1;

  // An empty match of the antecedent of |=> starts its consequent on its own tick (IEEE 1800-2023
  // 16.9.2.1), so each attempt checks b there
  int fail_nonoverlap = 0;
  int ref_nonoverlap = 0;
  assert property (@(posedge clk) a [* 0: 1] |=> b)
  else fail_nonoverlap <= fail_nonoverlap + 1;
  always @(posedge clk) if (!b) ref_nonoverlap <= ref_nonoverlap + 1;

  // Each attempt of the nested implication fails only on its first tick, so the attempts that
  // fail are counted
  int fail_nested0 = 0;
  int fail_nested1 = 0;
  int ref_nested = 0;
  assert property (@(posedge clk) c |-> (a [* 0: 1] |-> b))
  else fail_nested0 <= fail_nested0 + 1;
  assert property (@(posedge clk) c |-> (a |-> b))
  else fail_nested1 <= fail_nested1 + 1;
  always @(posedge clk) if (c && a && !b) ref_nested <= ref_nested + 1;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 99) begin
      `checkd(fail_plus, 20);
      `checkd(fail_star, fail_plus);
      `checkd(fail_range1, 20);
      `checkd(fail_range0, fail_range1);
      `checkd(fail_or1, 35);
      `checkd(fail_or0, fail_or1);
      `checkd(fail_or2, fail_or1);
      `checkd(ref_rep, 36);
      `checkd(fail_rep, ref_rep);
      `checkd(ref_item, 25);
      `checkd(fail_item, ref_item);
      `checkd(ref_call, 38);
      `checkd(fail_call, ref_call);
      `checkd(ref_nonoverlap, 48);
      `checkd(fail_nonoverlap, ref_nonoverlap);
      `checkd(fail_throughout1, 10);
      `checkd(fail_throughout0, fail_throughout1);
      `checkd(fail_chain1, ref_chain);
      `checkd(fail_chain0, fail_chain1);
      `checkd(ref_nested, 10);
      `checkd(fail_nested1, ref_nested);
      `checkd(fail_nested0, fail_nested1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

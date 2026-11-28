// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// IEEE 1800-2023 16.14.6: multi-cycle procedural concurrent assertions in a loop, in an always
// procedure with several events and in one with no inferred clock, of the properties lowered
// exactly there; each is compared with a model failing once per failing attempt.
module t (
  input clk
);
  int unsigned crc = 32'h1;
  bit a, b, c, x;
  bit rst_n = 1;
  int cyc = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[30:0], crc[31] ^ crc[21] ^ crc[1] ^ crc[0]};
    a <= crc[0] | crc[7];
    b <= crc[2] | crc[4];
    c <= crc[5] | crc[1];
    if (cyc == 80) $finish;
  end

  // In a loop of one and of two iterations
  int until1 = 0, until2 = 0, with1 = 0, with2 = 0, ante1 = 0, ante2 = 0;
  int ante3_1 = 0, ante3_2 = 0, rep1_1 = 0, rep1_2 = 0, nrep1 = 0, nrep2 = 0;
  int whole1_1 = 0, whole1_2 = 0, dnot1 = 0, dnot2 = 0, dnotu1 = 0, dnotu2 = 0;
  int anteu1 = 0, anteu2 = 0;
  always @(posedge clk) begin
    for (int i = 0; i < 1; i++) begin
      assert property (a |-> b until c)
      else until1++;
      assert property (a |=> b until_with c)
      else with1++;
      assert property (a [* 2] |-> b)
      else ante1++;
      assert property (a [* 3] |-> b)
      else ante3_1++;
      assert property (a |-> b [* 1])
      else rep1_1++;
      assert property (not (c [* 2]))
      else nrep1++;
      assert property (c [* 1])
      else whole1_1++;
      assert property (not (not (a [* 2] |-> b)))
      else dnot1++;
      assert property (a |-> not (not (b until c)))
      else dnotu1++;
      assert property (a [* 2] |=> b until c)
      else anteu1++;
    end
    for (int i = 0; i < 2; i++) begin
      assert property (a |-> b until c)
      else until2++;
      assert property (a |=> b until_with c)
      else with2++;
      assert property (a [* 2] |-> b)
      else ante2++;
      assert property (a [* 3] |-> b)
      else ante3_2++;
      assert property (a |-> b [* 1])
      else rep1_2++;
      assert property (not (c [* 2]))
      else nrep2++;
      assert property (c [* 1])
      else whole1_2++;
      assert property (not (not (a [* 2] |-> b)))
      else dnot2++;
      assert property (a |-> not (not (b until c)))
      else dnotu2++;
      assert property (a [* 2] |=> b until c)
      else anteu2++;
    end
  end

  // In a procedure with several events, and in one with no inferred clock
  int untilEv = 0, anteEv = 0, untilNc = 0, anteNc = 0;
  always @(posedge clk or negedge rst_n) begin
    x <= rst_n;
    assert property (a |-> b until c)
    else untilEv++;
    assert property (a [* 2] |-> b)
    else anteEv++;
  end
  always @(posedge clk) begin
    x <= clk;
    assert property (a |-> b until c)
    else untilNc++;
    assert property (a [* 2] |-> b)
    else anteNc++;
  end

  // Models, from the values sampled on each tick
  int exp_until = 0, exp_with = 0, exp_ante = 0, exp_ante3 = 0, exp_rep1 = 0, exp_nrep = 0;
  int exp_whole1 = 0, exp_anteu = 0;
  int anteu_pending = 0;
  int until_pending = 0, with_pending = 0;
  bit a_1 = 0, a_2 = 0, c_1 = 0;
  always @(posedge clk) begin
    // a |-> b until c: attempts pending since a, failing when b ends before c
    until_pending += int'(a);
    if (c) until_pending = 0;
    else if (!b) begin
      exp_until += until_pending;
      until_pending = 0;
    end
    // a[*2] |=> b until c: attempts pending from the tick after a on two ticks
    anteu_pending += int'(a_2 && a_1);
    if (c) anteu_pending = 0;
    else if (!b) begin
      exp_anteu += anteu_pending;
      anteu_pending = 0;
    end
    // a |=> b until_with c: from the tick after a, b up to and including the tick of c
    with_pending += int'(a_1);
    if (!b) begin
      exp_with += with_pending;
      with_pending = 0;
    end
    else if (c) with_pending = 0;
    if (a_1 && a && !b) ++exp_ante;
    if (a_2 && a_1 && a && !b) ++exp_ante3;
    if (a && !b) ++exp_rep1;
    if (c_1 && c) ++exp_nrep;
    if (!c) ++exp_whole1;
    a_2 = a_1;
    a_1 = a;
    c_1 = c;
  end

  // Counts read in final (Postponed) to avoid same-timestep races.
  final begin
    `checkd(until1, exp_until);
    `checkd(until2, 2 * exp_until);
    `checkd(with1, exp_with);
    `checkd(with2, 2 * exp_with);
    `checkd(ante1, exp_ante);
    `checkd(ante2, 2 * exp_ante);
    `checkd(ante3_1, exp_ante3);
    `checkd(ante3_2, 2 * exp_ante3);
    `checkd(rep1_1, exp_rep1);
    `checkd(rep1_2, 2 * exp_rep1);
    `checkd(nrep1, exp_nrep);
    `checkd(nrep2, 2 * exp_nrep);
    `checkd(whole1_1, exp_whole1);
    `checkd(whole1_2, 2 * exp_whole1);
    `checkd(dnot1, exp_ante);
    `checkd(dnot2, 2 * exp_ante);
    `checkd(dnotu1, exp_until);
    `checkd(dnotu2, 2 * exp_until);
    `checkd(anteu1, exp_anteu);
    `checkd(anteu2, 2 * exp_anteu);
    `checkd(untilEv, exp_until);
    `checkd(anteEv, exp_ante);
    `checkd(untilNc, exp_until);
    `checkd(anteNc, exp_ante);
    `checkd(exp_until, 8);
    `checkd(exp_with, 19);
    `checkd(exp_ante, 11);
    `checkd(exp_ante3, 4);
    `checkd(exp_rep1, 13);
    `checkd(exp_nrep, 46);
    `checkd(exp_whole1, 21);
    `checkd(exp_anteu, 1);
    $write("*-* All Finished *-*\n");
  end
endmodule

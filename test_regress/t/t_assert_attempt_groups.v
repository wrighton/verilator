// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Pass, fail and cover counts of properties whose attempts have several threads at a time,
// against a model of each attempt. An attempt starts on every tick (IEEE 1800-2023 16.14.6).
// An implication attempt fails once if the consequent fails for some match of the
// antecedent, and passes once when no more matches can come and each consequent matched
// (IEEE 1800-2023 16.12.7). A cover counts the attempts passing nonvacuously, and its pass
// statement runs on each attempt passing, as the pass action of an assertion (16.14.3).

module t;
  logic clk = 0;
  always #5 clk = ~clk;

  int cyc = 0;
  logic a = 0, b = 0, c = 0, d = 0, w = 0, x = 0, y = 0, z = 0, q = 0, r = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    a <= cyc % 4 == 1;
    b <= cyc % 3 != 0;
    c <= cyc % 5 != 2;
    d <= cyc % 7 < 4;
    w <= ((cyc * 31 + 2) % 9) < 2;
    x <= ((cyc * 23 + 1) % 6) < 2;
    y <= ((cyc * 19 + 4) % 7) < 3;
    z <= ((cyc * 43 + 6) % 5) < 4;
    q <= ((cyc * 47 + 9) % 8) < 6;
    r <= cyc % 23 == 7 || cyc % 31 == 12;
  end

  // Antecedents of several matches, then a later step
  int p_goto_range = 0, f_goto_range = 0;
  assert property (@(posedge clk) a [-> 1:2] ##2 b |-> c) p_goto_range++;
  else f_goto_range++;
  int p_noncons = 0, f_noncons = 0;
  assert property (@(posedge clk) a [= 2] ##1 b |-> c) p_noncons++;
  else f_noncons++;
  int p_goto = 0, f_goto = 0;
  assert property (@(posedge clk) a [-> 2] ##1 b |-> c) p_goto++;
  else f_goto++;
  // Without a pass action, each failing attempt still fails once
  int f_goto_fail_only = 0, f_goto_cons_fail_only = 0;
  assert property (@(posedge clk) a [-> 2] ##1 b |-> c)
  else f_goto_fail_only++;
  assert property (@(posedge clk) a [-> 2] |-> b ##1 c)
  else f_goto_cons_fail_only++;
  int p_goto_end = 0, f_goto_end = 0;
  assert property (@(posedge clk) a [-> 1:2] |-> c) p_goto_end++;
  else f_goto_end++;
  int p_nonoverlap = 0, f_nonoverlap = 0;
  assert property (@(posedge clk) a [-> 1:2] ##2 b |=> c) p_nonoverlap++;
  else f_nonoverlap++;
  int p_disable = 0, f_disable = 0;
  assert property (@(posedge clk) disable iff (r) a [-> 1:2] ##2 b |-> c) p_disable++;
  else f_disable++;

  // Consequents of a later step after a nonconsecutive repetition
  int p_cons_range = 0, f_cons_range = 0;
  assert property (@(posedge clk) a |-> b [= 2:3] ##1 c) p_cons_range++;
  else f_cons_range++;
  int p_cons_fused = 0, f_cons_fused = 0;
  assert property (@(posedge clk) a |-> b [= 2] ##0 c) p_cons_fused++;
  else f_cons_fused++;
  int p_seq = 0, f_seq = 0;
  assert property (@(posedge clk) b [= 2] ##1 c) p_seq++;
  else f_seq++;

  // Antecedents of a repetition range or of an 'or' of one length, and an element after a goto
  // repetition of one count
  int p_rep_ante = 0, f_rep_ante = 0, f_rep_ante_only = 0, c_rep_ante = 0;
  assert property (@(posedge clk) (a [* 1:3]) ##1 b |-> c) p_rep_ante++;
  else f_rep_ante++;
  assert property (@(posedge clk) (a [* 1:3]) ##1 b |-> c)
  else f_rep_ante_only++;
  cover property (@(posedge clk) (a [* 1:3]) ##1 b |-> c) c_rep_ante++;
  int p_or_ante = 0, f_or_ante = 0, c_or_ante = 0;
  assert property (@(posedge clk) ((a ##1 b) or (c ##1 d)) |-> w) p_or_ante++;
  else f_or_ante++;
  cover property (@(posedge clk) ((a ##1 b) or (c ##1 d)) |-> w) c_or_ante++;
  // An explicit null fail action, which calls no $error, with an antecedent of several lengths
  // and of one
  int p_or_len = 0, f_or_len = 0, p_or_len_null = 0, p_or_len_pass = 0;
  assert property (@(posedge clk) (a ##1 c or c ##2 a) |-> c) p_or_len++;
  else f_or_len++;
  assert property (@(posedge clk) (a ##1 c or c ##2 a) |-> c) p_or_len_null++;
  else;
  assert property (@(posedge clk) (a ##1 c or c ##2 a) |-> c || a) p_or_len_pass++;
  int p_one = 0, f_one = 0, p_one_null = 0;
  assert property (@(posedge clk) a |-> c) p_one++;
  else f_one++;
  assert property (@(posedge clk) a |-> c) p_one_null++;
  else;
  int p_goto_one = 0, f_goto_one = 0, f_goto_one_only = 0, c_goto_one = 0;
  assert property (@(posedge clk) a |-> (d [-> 1] ##1 c)) p_goto_one++;
  else f_goto_one++;
  assert property (@(posedge clk) a |-> (d [-> 1] ##1 c))
  else f_goto_one_only++;
  cover property (@(posedge clk) a |-> (d [-> 1] ##1 c)) c_goto_one++;

  // A consequent under an even number of 'not's, which cancel
  int p_not_not = 0, f_not_not = 0, f_not_not_only = 0, c_not_not = 0;
  assert property (@(posedge clk) a [-> 2] |=> not not (b ##1 c)) p_not_not++;
  else f_not_not++;
  assert property (@(posedge clk) a [-> 2] |=> not not (b ##1 c))
  else f_not_not_only++;
  cover property (@(posedge clk) a [-> 2] |=> not not (b ##1 c)) c_not_not++;
  // A property 'or' or 'and' of operands decides when its operands do, an implication operand
  // passing vacuously where its antecedent does not hold (IEEE 1800-2023 16.12, 16.14.8)
  int p_or_not = 0, f_or_not = 0, f_or_not_only = 0, c_or_not = 0;
  assert property (@(posedge clk) w or (not (a ##1 b))) p_or_not++;
  else f_or_not++;
  assert property (@(posedge clk) w or (not (a ##1 b)))
  else f_or_not_only++;
  cover property (@(posedge clk) w or (not (a ##1 b))) c_or_not++;
  int p_or_nimp = 0, f_or_nimp = 0, c_or_nimp = 0;
  assert property (@(posedge clk) w or (not (c |-> (a ##1 b)))) p_or_nimp++;
  else f_or_nimp++;
  cover property (@(posedge clk) w or (not (c |-> (a ##1 b)))) c_or_nimp++;
  int c_or_nimp1 = 0;
  cover property (@(posedge clk) w or (not (c |-> b))) c_or_nimp1++;
  int p_and_not = 0, f_and_not = 0;
  assert property (@(posedge clk) w and (not (a ##1 b))) p_and_not++;
  else f_and_not++;
  int p_or_imps = 0, f_or_imps = 0, c_or_imps = 0;
  assert property (@(posedge clk) (c |=> (a ##1 b)) or (not (d |-> b))) p_or_imps++;
  else f_or_imps++;
  cover property (@(posedge clk) (c |=> (a ##1 b)) or (not (d |-> b))) c_or_imps++;
  int p_and_imps = 0, f_and_imps = 0, c_and_imps = 0;
  assert property (@(posedge clk) (c |-> (a ##[1:2] b)) and (d |-> (b ##1 w))) p_and_imps++;
  else f_and_imps++;
  cover property (@(posedge clk) (c |-> (a ##[1:2] b)) and (d |-> (b ##1 w))) c_and_imps++;
  int p_not_and = 0, f_not_and = 0;
  assert property (@(posedge clk) not ((c |-> (a ##1 b)) and w)) p_not_and++;
  else f_not_and++;
  // A negated sequence of several lengths fails an attempt on its first match
  int p_not_seq = 0, f_not_seq = 0;
  assert property (@(posedge clk) not (a ##[1:2] b)) p_not_seq++;
  else f_not_seq++;
  // 'not not p' is p, and 'not not not p' is 'not p' (IEEE 1800-2023 16.12.3)
  int p_nn_impl = 0, f_nn_impl = 0, c_nn_impl = 0;
  assert property (@(posedge clk) not not (a [-> 2] |=> (b ##1 c))) p_nn_impl++;
  else f_nn_impl++;
  cover property (@(posedge clk) not not (a [-> 2] |=> (b ##1 c))) c_nn_impl++;
  int f_not3 = 0, f_not1 = 0;
  assert property (@(posedge clk) not not not (a |=> (b ##1 c)))
  else f_not3++;
  assert property (@(posedge clk) not (a |=> (b ##1 c)))
  else f_not1++;

  // Elements after a ranged delay, and a pass action and cover of a ranged delay ending it
  int p_range_seq = 0, f_range_seq = 0, p_range_cons = 0, f_range_cons = 0;
  int f_range_cons_only = 0, c_range_cons = 0, f_range_nonover = 0;
  int p_range_paren = 0, f_range_paren = 0, p_range_end = 0, f_range_end = 0, c_range_end = 0;
  assert property (@(posedge clk) a ##[0:2] b ##1 c) p_range_seq++;
  else f_range_seq++;
  assert property (@(posedge clk) a |-> b ##[1:3] c ##1 d) p_range_cons++;
  else f_range_cons++;
  assert property (@(posedge clk) a |-> b ##[1:3] c ##1 d)
  else f_range_cons_only++;
  cover property (@(posedge clk) a |-> b ##[1:3] c ##1 d) c_range_cons++;
  assert property (@(posedge clk) a |=> b ##[0:2] c ##1 d)
  else f_range_nonover++;
  assert property (@(posedge clk) a |-> (b ##[1:2] c) ##1 d) p_range_paren++;
  else f_range_paren++;
  assert property (@(posedge clk) a |-> b ##[1:3] c) p_range_end++;
  else f_range_end++;
  cover property (@(posedge clk) a |-> b ##[1:3] c) c_range_end++;

  // An intersect with an operand of no length bound
  property p_intersect;
    x ##1 ((y) [-> 1] intersect ((z) [* 1:$] or (w) [-> 1])) |-> q;
  endproperty
  int p_isect = 0, f_isect = 0;
  assert property (@(posedge clk) p_intersect) p_isect++;
  else f_isect++;

  // Consequents of several threads after a goto repetition
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;
  logic ca = 0, cb = 0, cc = 0;
  always @(posedge clk) begin
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    ca <= crc[0];
    cb <= crc[4];
    cc <= crc[8];
  end
  int p_goto_delay = 0, f_goto_delay = 0, f_goto_delay_only = 0, c_goto_delay = 0;
  assert property (@(posedge clk) ca |-> cb [-> 2] ##[0:1] cc) p_goto_delay++;
  else f_goto_delay++;
  assert property (@(posedge clk) ca |-> cb [-> 2] ##[0:1] cc)
  else f_goto_delay_only++;
  cover property (@(posedge clk) ca |-> cb [-> 2] ##[0:1] cc) c_goto_delay++;
  int p_goto_nonover = 0, f_goto_nonover = 0, f_goto_nonover_only = 0, c_goto_nonover = 0;
  assert property (@(posedge clk) ca |=> cb [-> 1] ##[1:2] cc) p_goto_nonover++;
  else f_goto_nonover++;
  assert property (@(posedge clk) ca |=> cb [-> 1] ##[1:2] cc)
  else f_goto_nonover_only++;
  cover property (@(posedge clk) ca |=> cb [-> 1] ##[1:2] cc) c_goto_nonover++;

  int c_goto_range = 0, c_noncons = 0, c_cons_fused = 0, c_seq = 0, c_isect = 0;
  cover property (@(posedge clk) a [-> 1:2] ##2 b |-> c) c_goto_range++;
  cover property (@(posedge clk) a [= 2] ##1 b |-> c) c_noncons++;
  cover property (@(posedge clk) a |-> b [= 2] ##0 c) c_cons_fused++;
  cover property (@(posedge clk) b [= 2] ##1 c) c_seq++;
  cover property (@(posedge clk) p_intersect) c_isect++;

  always @(posedge clk) begin
    if (cyc == 80) begin
      `checkd(p_goto_range, 48);
      `checkd(f_goto_range, 23);
      `checkd(p_noncons, 32);
      `checkd(f_noncons, 39);
      `checkd(p_goto, 67);
      `checkd(f_goto, 8);
      `checkd(f_goto_fail_only, 8);
      `checkd(f_goto_cons_fail_only, 32);
      `checkd(p_goto_end, 47);
      `checkd(f_goto_end, 32);
      `checkd(p_nonoverlap, 47);
      `checkd(f_nonoverlap, 24);
      `checkd(p_disable, 16);
      `checkd(f_disable, 10);
      `checkd(p_cons_range, 79);
      `checkd(f_cons_range, 0);
      `checkd(p_cons_fused, 77);
      `checkd(f_cons_fused, 2);
      `checkd(p_seq, 73);
      `checkd(f_seq, 5);
      `checkd(p_isect, 72);
      `checkd(f_isect, 7);
      `checkd(p_goto_delay, 69);
      `checkd(f_goto_delay, 10);
      `checkd(f_goto_delay_only, 10);
      `checkd(c_goto_delay, p_goto_delay);
      `checkd(p_goto_nonover, 70);
      `checkd(f_goto_nonover, 9);
      `checkd(f_goto_nonover_only, 9);
      `checkd(c_goto_nonover, p_goto_nonover);
      `checkd(c_goto_range, 48);
      `checkd(c_noncons, 32);
      `checkd(c_cons_fused, p_cons_fused);
      `checkd(c_seq, 73);
      `checkd(c_isect, p_isect);
      `checkd(p_rep_ante, 77);
      `checkd(f_rep_ante, 3);
      `checkd(f_rep_ante_only, 3);
      `checkd(c_rep_ante, p_rep_ante);
      `checkd(p_or_ante, 47);
      `checkd(f_or_ante, 32);
      `checkd(c_or_ante, p_or_ante);
      `checkd(p_or_len, 75);
      `checkd(f_or_len, 4);
      `checkd(p_or_len_null, 75);
      `checkd(p_or_len_pass, 79);
      `checkd(p_one, 76);
      `checkd(f_one, 4);
      `checkd(p_one_null, 76);
      `checkd(p_goto_one, 77);
      `checkd(f_goto_one, 3);
      `checkd(f_goto_one_only, 3);
      `checkd(c_goto_one, p_goto_one);
      `checkd(p_or_not, 69);
      `checkd(f_or_not, 11);
      `checkd(f_or_not_only, 11);
      `checkd(c_or_not, 69);
      `checkd(p_or_nimp, 58);
      `checkd(f_or_nimp, 22);
      `checkd(c_or_nimp, 58);
      `checkd(c_or_nimp1, 40);
      `checkd(p_and_not, 16);
      `checkd(f_and_not, 64);
      `checkd(p_or_imps, 37);
      `checkd(f_or_imps, 43);
      // The pass statement of a cover runs on its vacuous successes too, as the pass action
      `checkd(c_or_imps, 37);
      `checkd(p_and_imps, 18);
      `checkd(f_and_imps, 62);
      `checkd(c_and_imps, 18);
      `checkd(p_not_and, 74);
      `checkd(f_not_and, 6);
      `checkd(p_not_seq, 60);
      `checkd(f_not_seq, 19);
      `checkd(p_nn_impl, 40);
      `checkd(f_nn_impl, 35);
      `checkd(c_nn_impl, 40);
      `checkd(f_not3, f_not1);
      `checkd(p_not_not, 40);
      `checkd(f_not_not, 35);
      `checkd(f_not_not_only, 35);
      `checkd(c_not_not, 40);
      `checkd(p_range_seq, 20);
      `checkd(f_range_seq, 60);
      `checkd(p_range_cons, 70);
      `checkd(f_range_cons, 9);
      `checkd(f_range_cons_only, 9);
      `checkd(c_range_cons, p_range_cons);
      `checkd(f_range_nonover, 10);
      `checkd(p_range_paren, 67);
      `checkd(f_range_paren, 12);
      `checkd(p_range_end, 74);
      `checkd(f_range_end, 6);
      `checkd(c_range_end, p_range_end);
    end
  end

  t_noncons_consequent noncons_consequent (.clk);
  t_range_antecedent range_antecedent (.clk);
  t_first_match first_match_inst (.clk);
  t_first_match_boolean first_match_boolean (.clk);
  t_supported supported (.clk);
  t_negated negated (.clk);
endmodule

// A negated consequent of matches of several lengths fails an attempt on its first match, and
// passes it when it cannot match (IEEE 1800-2023 16.12.3): counts against a model
module t_negated (
    input clk
);
  localparam int END = 100;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[3] & crc[9];
  wire b = crc[13] | crc[19];
  bit rst_n = 1'b1;
  bit ha[END + 8], hb[END + 8];
  always @(posedge clk) begin
    if (cyc < END + 8) begin
      ha[cyc] = a;
      hb[cyc] = b;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  int f_neg = 0, f_neg_only = 0, p_neg = 0;
  assert property (@(posedge clk) disable iff (!rst_n || cyc > END) a |-> not (##[0:2] $fell(b)))
    p_neg++;
  else f_neg++;
  assert property (@(posedge clk) disable iff (!rst_n || cyc > END) a |-> not (##[0:2] $fell(b)))
  else f_neg_only++;

  always @(posedge clk) begin
    if (cyc == END + 2) begin
      // The attempt of tick 0 has no fall of b on its tick
      automatic int fails = 0, passes = int'(!ha[0]);
      for (int s = 1; s <= END; ++s) begin
        if (!ha[s]) begin
          ++passes;
        end else begin
          automatic bit failed = 0;
          for (int t = s; t <= s + 2; ++t) begin
            if (!hb[t] && hb[t-1]) begin
              if (t <= END) ++fails;
              failed = 1;
              break;
            end
          end
          if (!failed && s + 2 <= END) ++passes;
        end
      end
      `checkd(fails, 14);
      `checkd(f_neg, fails);
      `checkd(f_neg_only, fails);
      `checkd(p_neg, passes);
    end
  end
endmodule

// An attempt of c, with its first d at tick 3, fails at tick 4 without e (IEEE 1800-2023 16.9.8)
module t_first_match (
    input clk
);
  int cyc = 0;
  wire c = cyc == 1;
  wire d = cyc == 3 || cyc == 6;
  wire e = cyc == 7;
  always @(posedge clk) cyc <= cyc + 1;

  int f_first_match = 0, f_first_match_range = 0;
  // first_match decides the failures of each attempt
  assert property (@(posedge clk) c |-> first_match(##[0:$] d) ##1 e)
  else f_first_match++;
  assert property (@(posedge clk) c |-> first_match(##[0:$] d) ##[1:2] e)
  else f_first_match_range++;

  always @(posedge clk) begin
    if (cyc == 12) begin
      `checkd(f_first_match, 1);
      `checkd(f_first_match_range, 1);
    end
  end
endmodule

// Nonconsecutive repetition antecedents of a multi-cycle consequent, each attempt failing once
module t_noncons_consequent (
    input clk
);
  int cyc = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] & crc[1];
  wire c = crc[13] | crc[14] | crc[15];
  wire d = crc[20] | crc[21] | crc[23];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  int f_noncons2 = 0, f_noncons2_overlap = 0, f_noncons1 = 0, f_goto2 = 0;
  assert property (@(posedge clk) disable iff (cyc > 150) a [= 2] |=> (c ##1 d))
  else f_noncons2++;
  assert property (@(posedge clk) disable iff (cyc > 150) a [= 2] |-> (c ##1 d))
  else f_noncons2_overlap++;
  assert property (@(posedge clk) disable iff (cyc > 150) a [= 1] |=> (c ##1 d))
  else f_noncons1++;
  assert property (@(posedge clk) disable iff (cyc > 150) a [-> 2] |=> (c ##1 d))
  else f_goto2++;

  always @(posedge clk) begin
    if (cyc == 180) begin
      `checkd(f_noncons2, 80);
      `checkd(f_noncons2_overlap, 56);
      `checkd(f_noncons1, 62);
      `checkd(f_goto2, 62);
    end
  end
endmodule

// Antecedents of several match lengths, each attempt failing once
module t_range_antecedent (
    input clk
);
  int cyc = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4496;
  wire a = crc[0] | crc[5];
  wire b = crc[9] | crc[11];
  wire c = crc[13] | crc[14] | crc[15];
  wire e = crc[30] | crc[33];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  int f_range01 = 0, f_range12 = 0, f_range02 = 0, f_range13 = 0;
  assert property (@(posedge clk) disable iff (cyc > 200) (a ##[0:1] b) |-> ##1 c)
  else f_range01++;
  assert property (@(posedge clk) disable iff (cyc > 200) (a ##[1:2] b) |-> c)
  else f_range12++;
  assert property (@(posedge clk) disable iff (cyc > 200) (a ##[0:2] b) |=> (c ##1 e))
  else f_range02++;
  assert property (@(posedge clk) disable iff (cyc > 200) (a ##[1:3] b) |-> ##2 c)
  else f_range13++;

  always @(posedge clk) begin
    if (cyc == 220) begin
      `checkd(f_range01, 26);
      `checkd(f_range12, 26);
      `checkd(f_range02, 90);
      `checkd(f_range13, 30);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

// The first match of a boolean is the boolean, also in a nested property and a bounded always
module t_first_match_boolean (
    input clk
);
  int cyc = 0;
  logic a = 0, b = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    a <= cyc % 3 == 0;
    b <= cyc % 4 != 1;
  end
  property p_first_match;
    first_match(b);
  endproperty
  property p_plain;
    b;
  endproperty
  int p_nested = 0, f_nested = 0, p_nested_plain = 0, f_nested_plain = 0;
  assert property (@(posedge clk) a |-> p_first_match) p_nested++;
  else f_nested++;
  assert property (@(posedge clk) a |-> p_plain) p_nested_plain++;
  else f_nested_plain++;
  int p_always = 0, f_always = 0, p_always_plain = 0, f_always_plain = 0;
  assert property (@(posedge clk) a |-> always [0:2] first_match(b)) p_always++;
  else f_always++;
  assert property (@(posedge clk) a |-> always [0:2] b) p_always_plain++;
  else f_always_plain++;
  always @(posedge clk) begin
    if (cyc == 40) begin
      `checkd(p_nested, p_nested_plain);
      `checkd(f_nested, f_nested_plain);
      `checkd(f_nested, 3);
      `checkd(p_always, p_always_plain);
      `checkd(f_always, f_always_plain);
      `checkd(f_always, 10);
    end
  end
endmodule

// Shapes of repetitions and intersects counted attempt by attempt: pass and fail counts
module t_supported (
    input clk
);
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[5], b = crc[9] | crc[11], c = crc[13] & crc[14], d = crc[20] | crc[21];
  wire e = crc[30] | crc[33];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  int p[11], f[11];
  assert property (@(posedge clk) disable iff (cyc > 90) a [= 2] ##1 b) p[0]++;
  else f[0]++;
  assert property (@(posedge clk) disable iff (cyc > 90) c |-> a [= 2] ##1 b) p[1]++;
  else f[1]++;
  assert property (@(posedge clk) disable iff (cyc > 90) c |-> (a [= 2] or d) ##1 b) p[2]++;
  else f[2]++;
  assert property (@(posedge clk) disable iff (cyc > 90) c |-> (a [= 2] ##1 b) and d) p[3]++;
  else f[3]++;
  assert property (@(posedge clk) disable iff (cyc > 90) (a [-> 1] ##1 b [= 1]) |-> c) p[4]++;
  else f[4]++;
  assert property (@(posedge clk) disable iff (cyc > 90) (c ##1 a [= 1:2]) |-> d) p[5]++;
  else f[5]++;
  assert property (@(posedge clk) disable iff (cyc > 90) (c ##1 (a [= 2] and b)) |-> d) p[6]++;
  else f[6]++;
  assert property (@(posedge clk) disable iff (cyc > 90) (a ##1 b) [* 2:$] |-> a) p[8]++;
  else f[8]++;
  assert property (@(posedge clk) disable iff (cyc > 90) (a ##[1:3] b ##[1:2] c) intersect (d ##2 e)) p[9]++;
  else f[9]++;
  assert property (@(posedge clk) disable iff (cyc > 90) (a ##[1:3] (b ##1 c)) intersect (d ##[2:4] e)) p[10]++;
  else f[10]++;
  always @(posedge clk) begin
    if (cyc == 100) begin
      `checkd(p[0], 72);
      `checkd(f[0], 15);
      `checkd(p[1], 87);
      `checkd(f[1], 4);
      `checkd(p[2], 89);
      `checkd(f[2], 2);
      `checkd(p[3], 84);
      `checkd(f[3], 7);
      `checkd(p[4], 14);
      `checkd(f[4], 75);
      `checkd(p[5], 81);
      `checkd(f[5], 10);
      `checkd(p[6], 88);
      `checkd(f[6], 3);
      `checkd(p[8], 72);
      `checkd(f[8], 17);
      `checkd(p[9], 11);
      `checkd(f[9], 79);
      `checkd(p[10], 24);
      `checkd(f[10], 65);
    end
  end
endmodule

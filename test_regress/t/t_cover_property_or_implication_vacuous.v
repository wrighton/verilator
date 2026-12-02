// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A property 'or' of implications succeeds vacuously where no antecedent of them matches: an
// attempt of it is nonvacuous where one of its operands is, an implication where its antecedent
// matches, a sequence always, so the 'or' always if an operand is one (IEEE 1800-2023 16.14.8).
// The coverage of a cover property counts the attempts succeeding nonvacuously (16.14.3), as
// do the pass actions of an assertion under $assertvacuousoff (see the .py); the pass
// statement of a cover runs on every success. The reference evaluates each attempt from the
// sampled history of the inputs; the attempts not decided before 'done' disables them are not
// counted. An attempt is taken as nonvacuous where an antecedent matched by the tick it
// succeeds: an operand of a longer window of antecedents, which 16.14.8 evaluates to its end
// also after the 'or' succeeds, can match after it, so of the last row the counts are shown,
// not checked.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  wire a = crc[0] & crc[1];
  wire b = crc[4] | crc[6];
  wire c = crc[8] & crc[9];
  wire d = crc[12] | crc[13];
  wire e = crc[16] | crc[19];
  wire f = crc[20] & crc[21];
  localparam int N = 300;
  bit done = 0;
  always @(negedge clk) if (cyc >= N) done <= 1;

  localparam int R = 5;
  int cpass[R];
  int apass[R];
  int nonvac[R];
  // A count-only cover, a cover with a pass statement, an assertion, and an assertion under
  // $assertvacuousoff of each property
`define ROW(k, name, prop) \
  name: cover property (@(posedge clk) disable iff (done) prop); \
  cover property (@(posedge clk) disable iff (done) prop) cpass[k]++; \
  assert property (@(posedge clk) disable iff (done) prop) apass[k]++; else ; \
  nv_``name: assert property (@(posedge clk) disable iff (done) prop) nonvac[k]++; else ;
  `ROW(0, c_or, (a |=> b [-> 1]) or (c |=> d [-> 1]))
  `ROW(1, c_range, (##[1:3] a |-> b [-> 1]) or (##[1:3] c |-> e [-> 1]))
  `ROW(2, c_impl, f |-> ((a |=> b [-> 1]) or (c |-> d)))
  `ROW(3, c_seq, (a |=> b [-> 1]) or c)
  `ROW(4, c_window, (##[1:2] a |-> b [-> 1]) or (##[1:5] c |-> e [-> 1]))
`undef ROW

  // Reference
  localparam int H = N + 6;
  bit ha[H];
  bit hb[H];
  bit hc[H];
  bit hd[H];
  bit he[H];
  bit hf[H];
  always @(posedge clk) begin
    if (cyc < H) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
      he[cyc] = e;
      hf[cyc] = f;
    end
  end
  // The tick of the first of boolean k (1 b, 3 d, 4 e) from tick s, or N if none before N
  function automatic int first(int k, int s);
    for (int j = s; j < N; ++j) begin
      if ((k == 1 && hb[j]) || (k == 3 && hd[j]) || (k == 4 && he[j])) return j;
    end
    return N;
  endfunction
  // The tick an implication of antecedent b0 on tick s and consequent of the first of k from
  // tick s + shift passes, or N if not before N
  function automatic int implPass(bit b0, int s, int shift, int k);
    return b0 ? first(k, s + shift) : s;
  endfunction
  // The tick the implications, of each delay of 1 to n from tick s, of antecedent k (0 a, 2 c)
  // and consequent of the first of kc pass, or N if not before N, and whether an antecedent of
  // them matches by tick last
  function automatic int rangePass(int s, int n, int k, int kc, int last, output bit matched);
    int pass = s + n;
    matched = 0;
    for (int i = 1; i <= n; ++i) begin
      const bit ant = k == 0 ? ha[s + i] : hc[s + i];
      const int q = implPass(ant, s + i, 0, kc);
      if (q > pass) pass = q;
      if (s + i <= last) matched = matched || ant;
    end
    return pass;
  endfunction
  // Of row r, the attempt of tick t: 1 a vacuous pass, 2 a nonvacuous pass, 0 none before N;
  // strict, of the last row, whether nonvacuous with each operand evaluated to its end
  function automatic int outcome(int r, int t, output bit strict);
    int p1;
    int p2;
    int pass;
    bit nonvacuous;
    strict = 0;
    case (r)
      0: begin
        p1 = implPass(ha[t], t, 1, 1);
        p2 = implPass(hc[t], t, 1, 3);
        nonvacuous = ha[t] || hc[t];
      end
      1: begin
        p1 = t + 3;
        p2 = t + 3;
        nonvacuous = 0;
        for (int k = 1; k <= 3; ++k) begin
          const int q1 = implPass(ha[t + k], t + k, 0, 1);
          const int q2 = implPass(hc[t + k], t + k, 0, 4);
          if (q1 > p1) p1 = q1;
          if (q2 > p2) p2 = q2;
          nonvacuous = nonvacuous || ha[t + k] || hc[t + k];
        end
      end
      2: begin
        if (!hf[t]) return 1;
        p1 = implPass(ha[t], t, 1, 1);
        // Of c && !d the implication fails, so the 'or' waits for the other operand
        p2 = hc[t] && !hd[t] ? N : t;
        nonvacuous = ha[t] || hc[t];
      end
      3: begin
        p1 = implPass(ha[t], t, 1, 1);
        p2 = hc[t] ? t : N;
        nonvacuous = 1;
      end
      default: begin
        bit m1;
        bit m2;
        p1 = rangePass(t, 2, 0, 1, N, m1);
        p2 = rangePass(t, 5, 2, 4, N, m2);
        strict = m1 || m2;
        pass = p1 < p2 ? p1 : p2;
        p1 = rangePass(t, 2, 0, 1, pass, m1);
        p2 = rangePass(t, 5, 2, 4, pass, m2);
        nonvacuous = m1 || m2;
      end
    endcase
    pass = p1 < p2 ? p1 : p2;
    if (pass >= N) return 0;
    return nonvacuous ? 2 : 1;
  endfunction

  int refPasses[R];
  int refNonvacuous[R];
  int refStrict;

  initial begin
    $assertvacuousoff(0, nv_c_or, nv_c_range, nv_c_impl, nv_c_seq, nv_c_window);
    repeat (N + 8) @(negedge clk);
    for (int r = 0; r < R; ++r) begin
      for (int t = 0; t < N; ++t) begin
        bit strict;
        case (outcome(r, t, strict))
          1: ++refPasses[r];
          2: begin
            ++refPasses[r];
            ++refNonvacuous[r];
          end
          default: ;
        endcase
        if (r == 4 && outcome(r, t, strict) != 0 && strict) ++refStrict;
      end
      `checkd(cpass[r], refPasses[r]);
      `checkd(apass[r], refPasses[r]);
      if (r < 4) `checkd(nonvac[r], refNonvacuous[r]);
    end
    $display("c_window nonvacuous: %0d, by the tick it succeeds %0d, each operand to its end %0d",
             nonvac[4], refNonvacuous[4], refStrict);
    // The counts of the reference on this stimulus
    `checkd(refPasses[0], 300);
    `checkd(refNonvacuous[0], 141);
    `checkd(refPasses[1], 297);
    `checkd(refNonvacuous[1], 234);
    `checkd(refPasses[2], 300);
    `checkd(refNonvacuous[2], 31);
    `checkd(refNonvacuous[3], 300);
    $display("COVEXP c_or %0d", refNonvacuous[0]);
    $display("COVEXP c_range %0d", refNonvacuous[1]);
    $display("COVEXP c_impl %0d", refNonvacuous[2]);
    $display("COVEXP c_seq %0d", refNonvacuous[3]);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

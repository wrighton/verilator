// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A property 'or' of implications, also under an if/else: an implication whose antecedent is a
// boolean after a ranged delay has an obligation of each tick of the range the boolean holds on,
// and succeeds vacuously without one; the 'or' passes an attempt as an operand passes, and fails
// it once both have failed (IEEE 1800-2023 16.12.4, 16.12.7, 16.12.8, 16.14.1). The reference
// evaluates each attempt from the sampled history of the inputs; the attempts not decided
// before 'done' disables them are not counted.

// Attempts of an 'or' in one branch of an 'if', and with 'throughout' in one operand
module sub (
    output bit done
);
  localparam int N = 300;
  localparam int H = 4;  // Ticks after its start by which every attempt is due

  logic clk = 0;
  always #5 clk = ~clk;

  logic x = 0, en = 0, c = 0, y = 0;
  int pass1 = 0, fail1 = 0, pass2 = 0, fail2 = 0;

  // 'or' of implications in one branch of an 'if'; 'c' is taken at the attempt's first tick
  assert property (@(posedge clk)
      if (c) ((##[1:2] x |-> y) or (##[1:2] en |=> y)) else (##[1:3] en |-> x))
    pass1++;
  else fail1++;

  // 'or' where only one arm has a 'throughout'
  assert property (@(posedge clk) (##[0:1] en |-> (x throughout ##2 y)) or (##[1:2] x |=> y [*2]))
    pass2++;
  else fail2++;

  // Values sampled at each tick
  bit sx[N + 16], sen[N + 16], sc[N + 16], sy[N + 16];
  int n = 0;
  always @(posedge clk) begin
    sx[n] = x; sen[n] = en; sc[n] = c; sy[n] = y;
    ++n;
  end

  // Consequent starting at tick s: 0 'x', 1 'y', 2 'x throughout ##2 y', 3 'y [*2]'
  function automatic bit cons(int q, int s);
    case (q)
      0: return sx[s];
      1: return sy[s];
      2: return sx[s] && sx[s+1] && sx[s+2] && sy[s+2];
      default: return sy[s] && sy[s+1];
    endcase
  endfunction

  // '##[lo:hi] p |-> q' (off 0) or '|=>' (off 1) of the attempt at tick k; p: 0 'x', 1 'en'
  function automatic bit imp(int k, int p, int lo, int hi, int off, int q);
    for (int i = lo; i <= hi; ++i)
      if ((p == 0 ? sx[k+i] : sen[k+i]) && !cons(q, k + i + off)) return 0;
    return 1;
  endfunction

  initial begin
    int epass1, efail1, epass2, efail2, due;
    for (int k = 0; k < N; ++k) begin
      @(negedge clk);
      {x, en, c, y} = 4'($urandom);
    end
    @(negedge clk);
    {x, en, c, y} = '0;
    repeat (2 * H) @(negedge clk);

    // Model: one result per attempt, a vacuous success is a pass
    due = n - H;
    for (int k = 0; k < due; ++k) begin
      bit p1, p2;
      p1 = sc[k] ? (imp(k, 0, 1, 2, 0, 1) || imp(k, 1, 1, 2, 1, 1)) : imp(k, 1, 1, 3, 0, 0);
      p2 = imp(k, 1, 0, 1, 0, 2) || imp(k, 0, 1, 2, 1, 3);
      if (p1) ++epass1; else ++efail1;
      if (p2) ++epass2; else ++efail2;
    end
    `checkd(fail1, efail1);
    `checkd(fail2, efail2);
    // The H attempts not yet due are vacuous; each may have passed already
    if (pass1 < epass1 || pass1 > epass1 + H) `checkd(pass1, epass1);
    if (pass2 < epass2 || pass2 > epass2 + H) `checkd(pass2, epass2);
    done = 1;
  end
endmodule

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  wire x = crc[0];
  wire en = crc[3] | crc[5];
  wire c = crc[7];
  wire y = crc[9] & crc[11];
  wire sub_done;
  sub u_sub (.done(sub_done));
  localparam int N = 300;
  bit done = 0;
  always @(negedge clk) if (cyc >= N) done <= 1;

  int passes[4], fails[4];
  // An obligation is open for one to three ticks here, so those of an attempt overlap
  assert property (@(posedge clk) disable iff (done)
                   (##[0:3] x |-> ##[1:2] y) or (##[2:3] !en |-> c ##[0:2] !x))
    ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) disable iff (done)
                   (##[1:4] y |=> ##[0:1] x) or (##[2:2] c |=> en ##[1:3] c))
    ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) disable iff (done) (##[1:2] x |-> en throughout y [-> 1]) or y)
    ++passes[2];
  else ++fails[2];
  // Negated: failing on a tick the 'or' passes, also vacuously
  assert property (@(posedge clk) disable iff (done) not ((x |=> en [* 1:$]) or y)) ++passes[3];
  else ++fails[3];

  // Reference
  localparam int H = N + 2;
  bit hx[H];
  bit hen[H];
  bit hc[H];
  bit hy[H];
  always @(posedge clk) begin
    if (cyc < H) begin
      hx[cyc] = x;
      hen[cyc] = en;
      hc[cyc] = c;
      hy[cyc] = y;
    end
  end
  // The booleans: 0 x, 1 !x, 2 en, 3 !en, 4 $stable(x) == 0, 5 c, 6 y, 7 true
  function automatic bit at(int kind, int j);
    case (kind)
      0: return hx[j];
      1: return !hx[j];
      2: return hen[j];
      3: return !hen[j];
      4: return j > 0 && hx[j] != hx[j - 1];
      5: return hc[j];
      7: return 1;
      default: return hy[j];
    endcase
  endfunction
  // Outcomes: 0 none before N, 1 pass, 2 fail, on the tick in tick
  // thr throughout e[->1] from tick s
  function automatic int seqOutcome(int thr, int e, int s, output int tick);
    for (int j = s; j < N; ++j) begin
      tick = j;
      if (!at(thr, j)) return 2;
      if (at(e, j)) return 1;
    end
    return 0;
  endfunction
  // ##[lo:hi] b |-> (or |=>, if !ov) thr throughout e[->1] from tick t
  function automatic int implOutcome(int lo, int hi, int b, bit ov, int thr, int e, int t,
                                     output int tick);
    int failAt;
    int passAt;
    bit pending;
    failAt = -1;
    passAt = t + hi;
    pending = t + hi >= N;
    for (int k = lo; k <= hi; ++k) begin
      int r;
      int rt;
      if (t + k >= N) continue;
      if (!at(b, t + k)) continue;
      if (t + k + (ov ? 0 : 1) >= N) begin
        pending = 1;
        continue;
      end
      r = seqOutcome(thr, e, t + k + (ov ? 0 : 1), rt);
      if (r == 0) pending = 1;
      else if (r == 2 && (failAt < 0 || rt < failAt)) failAt = rt;
      else if (r == 1 && rt > passAt) passAt = rt;
    end
    if (failAt >= 0) begin
      tick = failAt;
      return 2;
    end
    if (pending) return 0;
    tick = passAt;
    return 1;
  endfunction
  function automatic int orOutcome(int r1, int t1, int r2, int t2, output int tick);
    if (r1 == 1 && (r2 != 1 || t1 <= t2)) begin
      tick = t1;
      return 1;
    end
    if (r2 == 1) begin
      tick = t2;
      return 1;
    end
    if (r1 == 2 && r2 == 2) begin
      tick = t1 > t2 ? t1 : t2;
      return 2;
    end
    return 0;
  endfunction
  // first ##[from:to] last, begun on tick s
  function automatic int chain(int first, int from, int to, int last, int s);
    if (s >= N) return 0;
    if (!at(first, s)) return 2;
    for (int j = s + from; j <= s + to; ++j) begin
      if (j >= N) return 0;
      if (at(last, j)) return 1;
    end
    return 2;
  endfunction
  // ##[lo:hi] b |-> the chain, or |=> with a gap of 1
  function automatic int owed(int t, int lo, int hi, int b, int gap, int first, int from, int to,
                              int last);
    bit open;
    open = t + hi >= N;
    for (int k = t + lo; k <= t + hi && k < N; ++k) begin
      if (at(b, k)) begin
        case (chain(first, from, to, last, k + gap))
          0: open = 1;
          2: return 2;
          default: ;
        endcase
      end
    end
    return open ? 0 : 1;
  endfunction
  function automatic int either(int r1, int r2);
    return r1 == 1 || r2 == 1 ? 1 : r1 == 0 || r2 == 0 ? 0 : 2;
  endfunction
  function automatic int outcome(int row, int t);
    int r1;
    int r2;
    int t1;
    int t2;
    int tick;
    case (row)
      0: return either(owed(t, 0, 3, 0, 0, 7, 1, 2, 6), owed(t, 2, 3, 3, 0, 5, 0, 2, 1));
      1: return either(owed(t, 1, 4, 6, 1, 7, 0, 1, 0), owed(t, 2, 2, 5, 1, 2, 1, 3, 5));
      2: begin
        r1 = implOutcome(1, 2, 0, 1, 2, 6, t, t1);
        r2 = hy[t] ? 1 : 2;
        t2 = t;
      end
      default: begin
        // The 'or' passes on the tick of the attempt, of y or of a vacuous implication, or on
        // the next, as en holds there, and else fails there; the negation the other way round
        if (hy[t] || !hx[t]) return 2;
        if (t + 1 >= N) return 0;
        return hen[t + 1] ? 2 : 1;
      end
    endcase
    return orOutcome(r1, t1, r2, t2, tick);
  endfunction

  int refPasses;
  int refFails;
  initial begin
    repeat (N + 4) @(negedge clk);
    for (int row = 0; row < 4; ++row) begin
      refPasses = 0;
      refFails = 0;
      for (int t = 0; t < N; ++t) begin
        case (outcome(row, t))
          1: ++refPasses;
          2: ++refFails;
          default: ;
        endcase
      end
      `checkd(passes[row], refPasses);
      `checkd(fails[row], refFails);
    end
    // The counts of the reference on this stimulus
    `checkd(passes[0], 247);
    `checkd(fails[0], 50);
    `checkd(passes[1], 286);
    `checkd(fails[1], 12);
    `checkd(passes[2], 207);
    `checkd(fails[2], 91);
    `checkd(passes[3], 24);
    `checkd(fails[3], 276);
    wait (sub_done);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

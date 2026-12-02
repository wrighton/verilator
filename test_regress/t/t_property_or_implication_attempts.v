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
  localparam int N = 300;
  bit done = 0;
  always @(negedge clk) if (cyc >= N) done <= 1;

  int passes[6], fails[6];
  assert property (@(posedge clk) disable iff (done)
                   (##[8:9] x |-> x throughout en [-> 1])
                   or (##[8:9] !x |-> !x throughout en [-> 1]))
    ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) disable iff (done)
                   (##[2:4] x |=> ($stable(x) == 0) throughout !en [-> 1])
                   or (##[2:4] !x |=> ($stable(x) == 0) throughout !en [-> 1]))
    ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) disable iff (done)
                   if (c) (##[2:3] x |-> x throughout en [-> 1])
                          or (##[2:3] !x |-> !x throughout en [-> 1])
                   else (##[1:2] x |=> ($stable(x) == 0) throughout !en [-> 1])
                        or (##[1:2] !x |=> ($stable(x) == 0) throughout !en [-> 1]))
  else ++fails[2];
  assert property (@(posedge clk) disable iff (done)
                   (x |=> y throughout en [-> 1]) or (y |=> x throughout !en [-> 1]))
    ++passes[3];
  else ++fails[3];
  assert property (@(posedge clk) disable iff (done) (##[1:2] x |-> en throughout y [-> 1]) or y)
    ++passes[4];
  else ++fails[4];
  // Negated: failing on a tick the 'or' passes, also vacuously
  assert property (@(posedge clk) disable iff (done) not ((x |=> en [* 1:$]) or y)) ++passes[5];
  else ++fails[5];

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
  // The booleans: 0 x, 1 !x, 2 en, 3 !en, 4 $stable(x) == 0, 6 y
  function automatic bit at(int kind, int j);
    case (kind)
      0: return hx[j];
      1: return !hx[j];
      2: return hen[j];
      3: return !hen[j];
      4: return j > 0 && hx[j] != hx[j - 1];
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
  function automatic int outcome(int row, int t);
    int r1;
    int r2;
    int t1;
    int t2;
    int tick;
    case (row)
      0: begin
        r1 = implOutcome(8, 9, 0, 1, 0, 2, t, t1);
        r2 = implOutcome(8, 9, 1, 1, 1, 2, t, t2);
      end
      1: begin
        r1 = implOutcome(2, 4, 0, 0, 4, 3, t, t1);
        r2 = implOutcome(2, 4, 1, 0, 4, 3, t, t2);
      end
      2:
      if (hc[t]) begin
        r1 = implOutcome(2, 3, 0, 1, 0, 2, t, t1);
        r2 = implOutcome(2, 3, 1, 1, 1, 2, t, t2);
      end
      else begin
        r1 = implOutcome(1, 2, 0, 0, 4, 3, t, t1);
        r2 = implOutcome(1, 2, 1, 0, 4, 3, t, t2);
      end
      3: begin
        r1 = implOutcome(0, 0, 0, 0, 6, 2, t, t1);
        r2 = implOutcome(0, 0, 6, 0, 0, 3, t, t2);
      end
      4: begin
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
    for (int row = 0; row < 6; ++row) begin
      refPasses = 0;
      refFails = 0;
      for (int t = 0; t < N; ++t) begin
        case (outcome(row, t))
          1: ++refPasses;
          2: ++refFails;
          default: ;
        endcase
      end
      if (row != 2) `checkd(passes[row], refPasses);
      `checkd(fails[row], refFails);
    end
    // The counts of the reference on this stimulus
    `checkd(passes[0], 283);
    `checkd(fails[0], 8);
    `checkd(passes[1], 146);
    `checkd(fails[1], 150);
    `checkd(fails[2], 42);
    `checkd(passes[3], 272);
    `checkd(fails[3], 28);
    `checkd(passes[4], 207);
    `checkd(fails[4], 91);
    `checkd(passes[5], 24);
    `checkd(fails[5], 276);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

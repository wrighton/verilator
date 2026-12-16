// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An attempt of a property 'or' or 'and' with the negation of a multi-cycle sequence as an
// operand passes or fails when its operands decide it (IEEE 1800-2023 16.12.3, 16.12.5,
// 16.12.6): a negated sequence passes where the sequence cannot match and fails on its match
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  wire a = crc[0];
  wire b = crc[5];
  wire c = crc[9] | crc[12];
  wire d = crc[17];

  localparam int LAST = 200;  // Outcomes are counted up to this tick
  int pass[9], fail[9];
  function automatic void count(int k, bit passed);
    if ($sampled(cyc) <= LAST) begin
      if (passed) ++pass[k];
      else ++fail[k];
    end
  endfunction
  assert property (@(posedge clk) c or (not (a ##1 b))) count(0, 1);
  else count(0, 0);
  assert property (@(posedge clk) c and (not (a ##1 b))) count(1, 1);
  else count(1, 0);
  assert property (@(posedge clk) (not (a ##1 b)) or (not (c ##2 d))) count(2, 1);
  else count(2, 0);
  assert property (@(posedge clk) (a ##1 b) or (not (c ##1 d))) count(3, 1);
  else count(3, 0);
  assert property (@(posedge clk) not (c or (not (a ##1 b)))) count(4, 1);
  else count(4, 0);
  assert property (@(posedge clk) (not (a ##1 b)) and (not (c ##1 d))) count(5, 1);
  else count(5, 0);
  assert property (@(posedge clk) ((a ##1 b) and (c ##1 d)) or (not (a ##1 b) and not (c ##1 d)))
    count(6, 1);
  else count(6, 0);
  // An implication passes vacuously where its antecedent does not match, on that tick
  assert property (@(posedge clk) b or (not (c ##1 d)) or (a |=> b)) count(7, 1);
  else count(7, 0);
  assert property (@(posedge clk) (b ##1 c) or (not (c ##1 d)) or first_match(a ##[1:2] b))
    count(8, 1);
  else count(8, 0);

  // The values of each tick, and the expected outcome of each attempt and its tick
  bit sa[LAST + 3], sb[LAST + 3], sc[LAST + 3], sd[LAST + 3];
  always @(posedge clk) begin
    if (cyc <= LAST + 2) begin
      sa[cyc] = a;
      sb[cyc] = b;
      sc[cyc] = c;
      sd[cyc] = d;
    end
  end
  typedef struct {
    bit ok;
    int at;
  } res_t;
  // x ##n y of an attempt on tick t: fails on t without x, else decides on t + n
  function automatic res_t seq(bit x, bit y, int t, int n);
    res_t r;
    r.ok = x && y;
    r.at = x ? t + n : t;
    return r;
  endfunction
  function automatic res_t neg(res_t r);
    r.ok = !r.ok;
    return r;
  endfunction
  // An 'or' passes on the first pass of an operand, and fails when both fail
  function automatic res_t or_(res_t l, res_t r);
    res_t o;
    o.ok = l.ok || r.ok;
    if (l.ok && r.ok) o.at = l.at < r.at ? l.at : r.at;
    else if (l.ok || r.ok) o.at = l.ok ? l.at : r.at;
    else o.at = l.at > r.at ? l.at : r.at;
    return o;
  endfunction
  function automatic res_t and_(res_t l, res_t r);
    return neg(or_(neg(l), neg(r)));
  endfunction
  int exp_pass[9], exp_fail[9];
  function automatic void expect_outcome(int k, res_t r);
    if (r.at > LAST) return;
    if (r.ok) ++exp_pass[k];
    else ++exp_fail[k];
  endfunction
  initial begin
    repeat (LAST + 3) @(negedge clk);
    for (int t = 0; t <= LAST; ++t) begin
      automatic res_t ab = seq(sa[t], sb[t + 1], t, 1);
      automatic res_t cd = seq(sc[t], sd[t + 1], t, 1);
      automatic res_t cd2 = seq(sc[t], sd[t + 2], t, 2);
      automatic res_t cb = '{sc[t], t};
      expect_outcome(0, or_(cb, neg(ab)));
      expect_outcome(1, and_(cb, neg(ab)));
      expect_outcome(2, or_(neg(ab), neg(cd2)));
      expect_outcome(3, or_(ab, neg(cd)));
      expect_outcome(4, neg(or_(cb, neg(ab))));
      expect_outcome(5, and_(neg(ab), neg(cd)));
      expect_outcome(6, or_(and_(ab, cd), and_(neg(ab), neg(cd))));
      begin
        automatic res_t bb = '{sb[t], t};
        automatic res_t impl = sa[t] ? res_t'{sb[t + 1], t + 1} : res_t'{1'b1, t};
        automatic res_t bc = seq(sb[t], sc[t + 1], t, 1);
        // first_match(a ##[1:2] b): its first match, on t + 1 or t + 2
        automatic res_t fm = !sa[t] ? res_t'{1'b0, t}
                           : sb[t + 1] ? res_t'{1'b1, t + 1} : res_t'{sb[t + 2], t + 2};
        expect_outcome(7, or_(or_(bb, neg(cd)), impl));
        expect_outcome(8, or_(or_(bc, neg(cd)), fm));
      end
    end
    for (int k = 0; k < 9; ++k) begin
      `checkd(pass[k], exp_pass[k]);
      `checkd(fail[k], exp_fail[k]);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

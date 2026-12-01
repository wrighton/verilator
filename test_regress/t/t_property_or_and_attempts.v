// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An attempt of a property 'or' or 'and' of implications or sequences of more than one tick
// passes or fails once, when its operands decide it (IEEE 1800-2023 16.12.5, 16.12.6,
// 16.14.1), also with an operand that had first_match or is a negated sequence, and under
// aborts, the outermost holding deciding (16.12.14). The counts are those of a per-attempt
// reference.

module t (
    input clk
);
  localparam int TICKS = 300;
  localparam int N = 9;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[1];
  wire b = crc[4] ^ crc[6];
  wire c = crc[8] | crc[9];
  wire d = crc[12] & crc[13];
  wire e = crc[16] ^ crc[19];
  wire r = crc[22] & crc[23];
  wire q = crc[26] & crc[29];

  always @(posedge clk) crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};

  int passes[N];
  int fails[N];
  assert property (@(posedge clk) (a |=> b) or (c |-> b)) ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) (a |-> b) and (c |=> d)) ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) (a ##1 b) or (c |-> d)) ++passes[2];
  else ++fails[2];
  assert property (@(posedge clk) first_match(a ##[1:2] b) or (d |-> e)) ++passes[3];
  else ++fails[3];
  assert property (@(posedge clk) first_match(a ##[1:2] b) and (d |=> e)) ++passes[4];
  else ++fails[4];
  assert property (@(posedge clk) c or (not (a ##1 b))) ++passes[5];
  else ++fails[5];
  assert property (@(posedge clk) accept_on (r) ((a |=> b) or (c |-> b))) ++passes[6];
  else ++fails[6];
  assert property (@(posedge clk) sync_reject_on (r) ((a |-> b) and (c |=> d))) ++passes[7];
  else ++fails[7];
  assert property (@(posedge clk) reject_on (q) accept_on (r) ((a ##1 b) or (c |-> d)))
    ++passes[8];
  else ++fails[8];
  // Over the operands attempt groups take, counted as before, so not checked
  assert property (@(posedge clk) accept_on (r) ((a |-> ##1 b) or (b |-> ##2 c) or (c |-> ##3 d)
      or (d |-> ##4 e) or (e |-> ##5 a) or (a |-> ##6 c) or (b |-> ##7 d) or (c |-> ##8 e)
      or (d |-> ##1 a)))
  else;

  // Sampled values of each tick
  bit ah[TICKS + 4], bh[TICKS + 4], ch[TICKS + 4], dh[TICKS + 4], eh[TICKS + 4];
  bit rh[TICKS + 4], qh[TICKS + 4];
  int ticks = 0;
  always @(posedge clk) begin
    if (ticks <= TICKS) begin
      ah[ticks] = a;
      bh[ticks] = b;
      ch[ticks] = c;
      dh[ticks] = d;
      eh[ticks] = e;
      rh[ticks] = r;
      qh[ticks] = q;
    end
    ++ticks;
  end

  // Outcome of an implication of antecedent ant on tick s into cons, checked delay ticks later:
  // 1 passing, 0 failing; t is the tick it is decided on
  function automatic int imp(bit ant, bit cons, int s, int delay, output int t);
    t = ant ? s + delay : s;
    return int'(!ant || cons);
  endfunction

  // Of operand k of property p, started on tick s
  function automatic int operand(int p, int k, int s, output int t);
    case (p * 2 + k)
      0: return imp(ah[s], bh[s+1], s, 1, t);
      1, 2: return imp(p == 0 ? ch[s] : ah[s], bh[s], s, 0, t);
      3: return imp(ch[s], dh[s+1], s, 1, t);
      4: begin
        // a ##1 b
        t = ah[s] ? s + 1 : s;
        return int'(ah[s] && bh[s+1]);
      end
      5: return imp(ch[s], dh[s], s, 0, t);
      6, 8: begin
        // first_match(a ##[1:2] b) ends at the first match of its attempt
        t = !ah[s] ? s : bh[s+1] ? s + 1 : s + 2;
        return int'(ah[s] && (bh[s+1] || bh[s+2]));
      end
      7: return imp(dh[s], eh[s], s, 0, t);
      9: return imp(dh[s], eh[s+1], s, 1, t);
      10: begin
        t = s;
        return int'(ch[s]);
      end
      11: begin
        // not (a ##1 b)
        t = ah[s] ? s + 1 : s;
        return int'(!(ah[s] && bh[s+1]));
      end
      default: begin
        `stop;
        return 0;
      end
    endcase
  endfunction

  // Outcome of property p started on tick s: an 'or' passes on the first operand passing and
  // fails once both fail, an 'and' the other way; under aborts, the outermost holding on a tick
  // before decides
  function automatic int outcome(int p, int s, output int t);
    int t0, t1;
    const int o = operands(p >= 6 ? p - 6 : p, s, t);
    for (int u = s; u <= t && p >= 6; ++u) begin
      if (p == 8 && qh[u]) begin
        t = u;
        return 0;
      end
      if (rh[u]) begin
        t = u;
        return p == 7 ? 0 : 1;
      end
    end
    return o;
  endfunction

  // Of the operands of property p
  function automatic int operands(int p, int s, output int t);
    int t0, t1;
    const bit isAnd = p == 1 || p == 4;
    const int o0 = operand(p, 0, s, t0);
    const int o1 = operand(p, 1, s, t1);
    if (o0 == o1) begin
      // Both deciding decide on the first, else the attempt waits for both
      t = (o0 == (isAnd ? 0 : 1)) == (t0 < t1) ? t0 : t1;
      return o0;
    end
    // The operand deciding alone
    t = (o0 == (isAnd ? 0 : 1)) ? t0 : t1;
    return isAnd ? 0 : 1;
  endfunction

  function automatic int expCount(int p, int outc);
    int count = 0;
    int t;
    for (int s = 0; s < TICKS; ++s) if (outcome(p, s, t) == outc && t < TICKS) ++count;
    return count;
  endfunction

  always @(negedge clk) begin
    if (ticks == TICKS) begin
      for (int p = 0; p < N; ++p) begin
        `checkd(passes[p], expCount(p, 1));
        `checkd(fails[p], expCount(p, 0));
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

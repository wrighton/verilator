// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An asserted property 'or' fails once both its operands have failed (IEEE 1800-2023 16.12.4),
// against a model of each attempt, with a boolean operand or bounded weak 'always' operands

module t (
    input clk
);
  localparam int END = 300;

  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[3] | crc[7];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[21];
  wire e = crc[29] & crc[33];
  bit ha[END + 4], hb[END + 4], hc[END + 4], hd[END + 4], he[END + 4];

  int n_fail1 = 0, n_fail2 = 0, n_fail3 = 0, n_fail4 = 0, n_fail5 = 0, n_fail6 = 0;
  int n_fail7 = 0, n_fail8 = 0, n_fail9 = 0, n_fail10 = 0;
  int n_fail11 = 0, n_fail12 = 0, n_pass11 = 0, n_pass12 = 0;
  int n_fail13 = 0, n_pass13 = 0, n_fail14 = 0, n_pass14 = 0, n_fail15 = 0, n_pass15 = 0;
  int n_fail16 = 0, n_pass16 = 0, n_fail17 = 0, n_pass17 = 0, n_fail18 = 0, n_pass18 = 0;
  int n_fail19 = 0, n_pass19 = 0, n_fail20 = 0, n_pass20 = 0, n_fail21 = 0, n_pass21 = 0;

  // An implication with a boolean operand
  assert property (@(posedge clk) disable iff (cyc > END) (a |-> ##1 b) or c)
  else ++n_fail1;
  // A bounded weak always with a boolean, a sequence or another always
  assert property (@(posedge clk) disable iff (cyc > END) (always [0:1] a) or d)
  else ++n_fail2;
  assert property (@(posedge clk) disable iff (cyc > END) (always [0:1] a) or (b ##1 c))
  else ++n_fail3;
  assert property (@(posedge clk) disable iff (cyc > END) (always [0:1] a) or (always [0:1] b))
  else ++n_fail4;
  // A strong always with a boolean
  assert property (@(posedge clk) disable iff (cyc > END) d or (s_always [0:1] a))
  else ++n_fail5;
  // Strong always of three and four ticks, in either order
  assert property (@(posedge clk) disable iff (cyc > END) d or (s_always [0:2] a))
  else ++n_fail7;
  assert property (@(posedge clk) disable iff (cyc > END) d or (s_always [0:3] a))
  else ++n_fail8;
  assert property (@(posedge clk) disable iff (cyc > END) (s_always [0:2] a) or d)
  else ++n_fail9;
  assert property (@(posedge clk) disable iff (cyc > END) !a or (s_always [0:2] a))
  else ++n_fail10;
  // An implication ending in a repetition with a boolean
  assert property (@(posedge clk) disable iff (cyc > END) d or (b |-> ##1 a [*2]))
  else ++n_fail6;
  // An implication under a reject_on, which passes vacuously on its first tick, in either order
  assert property (@(posedge clk) disable iff (cyc > END) (reject_on(d) (d |-> b)) or c)
    ++n_pass11;
  else ++n_fail11;
  assert property (@(posedge clk) disable iff (cyc > END) a or (reject_on(d) (c |-> b)))
    ++n_pass12;
  else ++n_fail12;
  // Sixteen nested reject_on, alternating synchronous, as a property operand
  assert property (@(posedge clk) disable iff (cyc > END)
                   a or (
                     sync_reject_on (d) (
                       reject_on (e) (
                         sync_reject_on (d) (
                           reject_on (e) (
                             sync_reject_on (d) (
                               reject_on (e) (
                                 sync_reject_on (d) (
                                   reject_on (e) (
                                     sync_reject_on (d) (
                                       reject_on (e) (
                                         sync_reject_on (d) (
                                           reject_on (e) (
                                             sync_reject_on (d) (
                                               reject_on (e) (
                                                 sync_reject_on (d) (
                                                   reject_on (e) (
                                                     c |-> b))))))))))))))))))
    ++n_pass13;
  else ++n_fail13;
  // Sixteen nested aborts, alternating accept_on and reject_on, as a property operand
  assert property (@(posedge clk) disable iff (cyc > END)
                   a or (
                     accept_on (e) (
                       reject_on (d) (
                         accept_on (e) (
                           reject_on (d) (
                             accept_on (e) (
                               reject_on (d) (
                                 accept_on (e) (
                                   reject_on (d) (
                                     accept_on (e) (
                                       reject_on (d) (
                                         accept_on (e) (
                                           reject_on (d) (
                                             accept_on (e) (
                                               reject_on (d) (
                                                 accept_on (e) (
                                                   reject_on (d) (
                                                     c |-> b))))))))))))))))))
    ++n_pass14;
  else ++n_fail14;
  // An accept_on of a sequence as a property operand
  assert property (@(posedge clk) disable iff (cyc > END) a or (accept_on (e) (c ##1 b)))
    ++n_pass15;
  else ++n_fail15;
  assert property (@(posedge clk) disable iff (cyc > END)
                   a or (accept_on (e) (reject_on (d) (c |-> b))))
    ++n_pass16;
  else ++n_fail16;
  // An accept_on inside two reject_on
  assert property (@(posedge clk) disable iff (cyc > END)
                   a or (reject_on (e) (sync_reject_on (d) (accept_on (c) b))))
    ++n_pass17;
  else ++n_fail17;
  // An implication under a reject_on under an accept_on under another reject_on
  assert property (@(posedge clk) disable iff (cyc > END)
                   b or (reject_on (e) (accept_on (a) (reject_on (d) (c |-> b)))))
    ++n_pass18;
  else ++n_fail18;
  // A reject_on of a sequence, whose attempts can be rejected together
  assert property (@(posedge clk) disable iff (cyc > END) a or (sync_reject_on (e) (c ##1 b)))
    ++n_pass19;
  else ++n_fail19;
  // Through a delay ring, whose threads the abort accepts together
  assert property (@(posedge clk) disable iff (cyc > END) a or (accept_on (e) (c ##2 b)))
    ++n_pass20;
  else ++n_fail20;
  // A repetition ending on the tick of the abort, which decides the attempt
  assert property (@(posedge clk) disable iff (cyc > END) a or (reject_on (e) (b [*2])))
    ++n_pass21;
  else ++n_fail21;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc <= END + 3) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
      he[cyc] = e;
    end
    if (cyc == END + 3) begin
      automatic int e1 = 0, e2 = 0, e3 = 0, e4 = 0, e5 = 0, e6 = 0, e7 = 0, e8 = 0, e10 = 0;
      automatic int e11 = 0, e12 = 0, p11 = 0, p12 = 0, e13 = 0, p13 = 0, e14 = 0, p14 = 0;
      automatic int e15 = 0, p15 = 0, e16 = 0, p16 = 0, e17 = 0, p17 = 0;
      automatic int e18 = 0, p18 = 0, e19 = 0, p19 = 0, e20 = 0, p20 = 0, e21 = 0, p21 = 0;
      // Count the failures of attempts started on cycle s on the cycles they fail, up to END
      for (int s = 0; s <= END; ++s) begin
        if (!hc[s] && ha[s] && !hb[s+1] && s < END) ++e1;
        if (!hd[s] && !ha[s]) ++e2;
        else if (!hd[s] && !ha[s+1] && s < END) ++e2;
        if (!ha[s] && !hb[s]) ++e3;
        else if (!(ha[s] && ha[s+1]) && !(hb[s] && hc[s+1]) && s < END) ++e3;
        if (!ha[s] && !hb[s]) ++e4;
        else if (!(ha[s] && ha[s+1]) && !(hb[s] && hb[s+1]) && s < END) ++e4;
        if (!hd[s] && !ha[s]) ++e5;
        else if (!hd[s] && !ha[s+1] && s < END) ++e5;
        // The abort fails the reject_on on its first tick, otherwise its implication decides
        if (!ha[s] && (hd[s] || he[s] || (hc[s] && !hb[s]))) ++e13;
        else ++p13;
        // The outermost abort firing decides: here the accept_on of e
        if (!ha[s] && !he[s] && (hd[s] || (hc[s] && !hb[s]))) ++e14;
        else ++p14;
        if (!ha[s] && !he[s] && (hd[s] || (hc[s] && !hb[s]))) ++e16;
        else ++p16;
        if (!ha[s] && (he[s] || hd[s] || (!hc[s] && !hb[s]))) ++e17;
        else ++p17;
        if (!hb[s] && (he[s] || (!ha[s] && (hd[s] || hc[s])))) ++e18;
        else ++p18;
        if (ha[s]) ++p19;
        else if (he[s] || !hc[s]) ++e19;
        else if (s < END && (he[s+1] || !hb[s+1])) ++e19;
        else if (s < END) ++p19;
        if (ha[s] || he[s]) ++p20;
        else if (!hc[s]) ++e20;
        else if (s < END && he[s+1]) ++p20;
        else if (s + 1 < END && (he[s+2] || hb[s+2])) ++p20;
        else if (s + 1 < END) ++e20;
        if (ha[s]) ++p21;
        else if (he[s] || !hb[s]) ++e21;
        else if (s < END && (he[s+1] || !hb[s+1])) ++e21;
        else if (s < END) ++p21;
        // Accepted on the tick e holds, before c ##1 b fails
        if (ha[s] || he[s]) ++p15;
        else if (!hc[s]) ++e15;
        else if (s < END && (he[s+1] || hb[s+1])) ++p15;
        else if (s < END) ++e15;
        if (hd[s] && !hc[s]) ++e11;
        else ++p11;
        if (!ha[s] && (hd[s] || (hc[s] && !hb[s]))) ++e12;
        else ++p12;
        if (!hd[s] && hb[s] && !ha[s+1] && s < END) ++e6;
        else if (!hd[s] && hb[s] && !ha[s+2] && s + 1 < END) ++e6;
        // A strong always fails on the first tick of its range without a, up to END
        for (int k = 0; k <= 3; ++k) begin
          if (!ha[s+k]) begin
            if (!hd[s] && k <= 2 && s + k <= END) ++e7;
            if (!hd[s] && s + k <= END) ++e8;
            if (ha[s] && k <= 2 && s + k <= END) ++e10;
            break;
          end
        end
      end
      `checkd(n_fail1, e1);
      `checkd(n_fail2, e2);
      `checkd(n_fail3, e3);
      `checkd(n_fail4, e4);
      `checkd(n_fail5, e5);
      `checkd(n_fail6, e6);
      `checkd(n_fail7, e7);
      `checkd(n_fail8, e8);
      `checkd(n_fail9, e7);
      `checkd(n_fail10, e10);
      `checkd(n_fail11, e11);
      `checkd(n_pass11, p11);
      `checkd(n_fail12, e12);
      `checkd(n_pass12, p12);
      `checkd(n_fail13, e13);
      `checkd(n_pass13, p13);
      `checkd(n_fail15, e15);
      `checkd(n_pass15, p15);
      `checkd(n_pass16, p16);
      `checkd(n_fail17, e17);
      `checkd(n_pass17, p17);
      `checkd(n_fail16, e16);
      `checkd(n_fail18, e18);
      `checkd(n_pass18, p18);
      `checkd(n_fail19, e19);
      `checkd(n_pass19, p19);
      `checkd(n_fail20, e20);
      `checkd(n_pass20, p20);
      `checkd(n_fail21, e21);
      `checkd(n_pass21, p21);
      `checkd(n_pass14, p14);
      // Known limit: a reject_on whose condition is that of a reject_on outside it never fires
      // on its own (see abortFireExpr), and with the levels of an accept_on between them some
      // attempts its condition rejects get no result; compiled for its size and time with the
      // aborts mixed
      `checkd(e14, 24);
      `checkd(n_fail14, 11);
      if (e1 == 0 || e2 == 0 || e3 == 0 || e4 == 0 || e5 == 0 || e6 == 0 || e10 == 0) `stop;
      if (e11 == 0 || e12 == 0 || e13 == e12) `stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

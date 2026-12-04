// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A property 'or' of a boolean and a nest of aborts with an accept_on fails once both its
// operands have failed (IEEE 1800-2023 16.12.4), the outermost abort firing on a tick deciding
// the attempt (16.12.14), against a model of each attempt. The pass action runs for each attempt
// passing (16.14.1), where each attempt is decided on its first tick, also negated (16.12.3).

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
  wire f = crc[37] & crc[41];
  bit ha[END + 4], hb[END + 4], hc[END + 4], hd[END + 4], he[END + 4], hf[END + 4];

  int n_fail1 = 0, n_pass1 = 0, n_fail2 = 0, n_pass2 = 0, n_fail3 = 0, n_pass3 = 0;
  int n_fail4 = 0, n_pass4 = 0, n_fail5 = 0, n_pass5 = 0, n_fail6 = 0, n_fail7 = 0;
  int n_fail8 = 0, n_pass8 = 0;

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
    ++n_pass1;
  else ++n_fail1;
  // An accept_on of an implication under a reject_on
  assert property (@(posedge clk) disable iff (cyc > END)
                   a or (accept_on (e) (reject_on (d) (c |-> b))))
    ++n_pass2;
  else ++n_fail2;
  // An accept_on inside two reject_on
  assert property (@(posedge clk) disable iff (cyc > END)
                   a or (reject_on (e) (sync_reject_on (d) (accept_on (c) b))))
    ++n_pass3;
  else ++n_fail3;
  // An implication under a reject_on under an accept_on under another reject_on
  assert property (@(posedge clk) disable iff (cyc > END)
                   b or (reject_on (e) (accept_on (a) (reject_on (d) (c |-> b)))))
    ++n_pass4;
  else ++n_fail4;
  // Negated, which fails where the 'or' passes
  assert property (@(posedge clk) disable iff (cyc > END)
                   not (a or (reject_on (e) (sync_reject_on (d) (accept_on (c) b)))))
    ++n_pass5;
  else ++n_fail5;
  // An accept_on of a sequence inside two reject_on, and inside a reject_on under another
  // accept_on, deciding on a later tick
  assert property (@(posedge clk) disable iff (cyc > END)
                   a or (reject_on (d) (reject_on (f) (accept_on (e) (c ##1 b)))))
  else ++n_fail6;
  assert property (@(posedge clk) disable iff (cyc > END)
                   a or (accept_on (e) (reject_on (d) (accept_on (f) (c ##2 b)))))
  else ++n_fail7;
  // The same nest of four kinds without the 'or'
  assert property (@(posedge clk) disable iff (cyc > END)
                   reject_on (e) (sync_reject_on (d) (accept_on (c) b)))
    ++n_pass8;
  else ++n_fail8;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc <= END + 3) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
      he[cyc] = e;
      hf[cyc] = f;
    end
    if (cyc == END + 3) begin
      automatic int e1 = 0, p1 = 0, e2 = 0, p2 = 0, e3 = 0, p3 = 0, e4 = 0, p4 = 0;
      automatic int e6 = 0, e7 = 0, e8 = 0, p8 = 0;
      // Count the outcomes of attempts started on cycle s on the cycles they are decided, up
      // to END
      for (int s = 0; s <= END; ++s) begin
        // The outermost abort firing decides: here the accept_on of e
        if (!ha[s] && !he[s] && (hd[s] || (hc[s] && !hb[s]))) ++e1;
        else ++p1;
        if (!ha[s] && !he[s] && (hd[s] || (hc[s] && !hb[s]))) ++e2;
        else ++p2;
        if (!ha[s] && (he[s] || hd[s] || (!hc[s] && !hb[s]))) ++e3;
        else ++p3;
        if (!hb[s] && (he[s] || (!ha[s] && (hd[s] || hc[s])))) ++e4;
        else ++p4;
        if (he[s] || hd[s] || (!hc[s] && !hb[s])) ++e8;
        else ++p8;
        // On each tick from the start, the reject_on of d, then of f, fail, and the accept_on
        // of e passes; otherwise c ##1 b decides
        if (!ha[s]) begin
          if (hd[s] || hf[s]) ++e6;
          else if (he[s]) begin
          end
          else if (!hc[s]) ++e6;
          else if (s < END && (hd[s+1] || hf[s+1] || (!he[s+1] && !hb[s+1]))) ++e6;
        end
        // The accept_on of e passes, then the reject_on of d fails, then the accept_on of f
        // passes; otherwise c ##2 b decides
        if (!ha[s]) begin
          if (he[s]) begin
          end
          else if (hd[s]) ++e7;
          else if (hf[s]) begin
          end
          else if (!hc[s]) ++e7;
          else if (s < END && hd[s+1] && !he[s+1]) ++e7;
          else if (s + 1 < END && !he[s+1] && !hf[s+1]
                   && !he[s+2] && (hd[s+2] || (!hf[s+2] && !hb[s+2]))) ++e7;
        end
      end
      `checkd(n_fail1, e1);
      `checkd(n_pass1, p1);
      `checkd(n_fail2, e2);
      `checkd(n_pass2, p2);
      `checkd(n_fail3, e3);
      `checkd(n_pass3, p3);
      `checkd(n_fail4, e4);
      `checkd(n_pass4, p4);
      `checkd(n_fail5, p3);
      `checkd(n_pass5, e3);
      `checkd(n_fail6, e6);
      `checkd(n_fail7, e7);
      `checkd(n_fail8, e8);
      `checkd(n_pass8, p8);
      // The counts of the model on this stimulus
      `checkd(e1, 24);
      `checkd(e3, 24);
      `checkd(e6, 35);
      `checkd(e7, 23);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

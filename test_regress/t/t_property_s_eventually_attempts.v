// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An s_eventually of a boolean in the consequent of an implication starts with the consequent, on
// each match of the antecedent, and passes on the first tick its operand holds; one pending at
// the end of simulation fails, as it is strong (IEEE 1800-2023 16.12.13). Each attempt passes or
// fails once (16.14.1), also after a multi-cycle or nonoverlapped antecedent, and a cover runs
// its pass statement as the pass action. The counts are those of a per-attempt reference.

module t (
    input clk
);
  localparam int END = 200;
  localparam int N = 5;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire a = crc[0] | crc[9];
  wire b = crc[4] | crc[17];
  // Rare, so that some attempts are pending at the end
  wire c = crc[8] & crc[23] & crc[40] & crc[2];
  wire d = crc[12] & crc[30] & crc[50] & crc[5];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END) $finish;
  end

  // The failures pending at the end are reported after the final blocks, so the driver counts
  // the failures each assertion reports
  int passes[N], coverPasses = 0;
  assert property (@(posedge clk) a ##1 b |-> s_eventually c) ++passes[0];
  else $write("FAIL 0\n");
  assert property (@(posedge clk) a |=> s_eventually c) ++passes[1];
  else $write("FAIL 1\n");
  assert property (@(posedge clk) a ##[1:2] b |-> s_eventually c) ++passes[2];
  else $write("FAIL 2\n");
  assert property (@(posedge clk) (a ##1 b or c) |-> s_eventually d) ++passes[3];
  else $write("FAIL 3\n");
  assert property (@(posedge clk) a |-> b |=> s_eventually s_eventually c) ++passes[4];
  else $write("FAIL 4\n");
  cover property (@(posedge clk) a ##1 b |-> s_eventually c) ++coverPasses;

  // Sampled values of each tick
  bit ah[END + 1], bh[END + 1], ch[END + 1], dh[END + 1];
  always @(posedge clk) begin
    if (cyc <= END) begin
      ah[cyc] = a;
      bh[cyc] = b;
      ch[cyc] = c;
      dh[cyc] = d;
    end
  end

  // Whether the s_eventually of property q starting on tick u passes by the end
  function automatic bit passesBy(int q, int u);
    for (int t = u; t <= END; ++t) begin
      if (q == 3 ? dh[t] : ch[t]) return 1;
    end
    return 0;
  endfunction

  // Outcome of the attempt of property p started on tick s: 1 passing, 0 failing, -1 neither by
  // the end, as of an antecedent that may still match
  function automatic int outcome(int p, int s);
    int starts[2];
    int nStarts = 0;
    bit pending = 0;
    case (p)
      0: begin
        if (s + 1 > END) pending = ah[s];
        else if (ah[s] && bh[s+1]) starts[nStarts++] = s + 1;
      end
      1: if (ah[s]) starts[nStarts++] = s + 1;
      2: begin
        if (ah[s]) begin
          for (int k = 1; k <= 2; ++k) begin
            if (s + k > END) pending = 1;
            else if (bh[s+k]) starts[nStarts++] = s + k;
          end
        end
      end
      3: begin
        if (ch[s]) starts[nStarts++] = s;
        if (ah[s]) begin
          if (s + 1 > END) pending = 1;
          else if (bh[s+1]) starts[nStarts++] = s + 1;
        end
      end
      default: if (ah[s] && bh[s]) starts[nStarts++] = s + 1;
    endcase
    for (int k = 0; k < nStarts; ++k) begin
      if (starts[k] > END) pending = 1;
      else if (!passesBy(p, starts[k])) return 0;
    end
    return pending ? -1 : 1;
  endfunction

  int expPasses[N], expFails[N];
  final begin
    for (int p = 0; p < N; ++p) begin
      for (int s = 0; s <= END; ++s) begin
        expPasses[p] += int'(outcome(p, s) == 1);
        expFails[p] += int'(outcome(p, s) == 0);
      end
      `checkd(passes[p], expPasses[p]);
      $write("EXPFAIL %0d %0d\n", p, expFails[p]);
    end
    `checkd(coverPasses, expPasses[0]);
    $write("*-* All Finished *-*\n");
  end
endmodule

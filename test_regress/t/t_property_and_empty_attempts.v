// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An 'and' of sequences of an empty match next to a cycle delay matches where both operands do,
// on the later end, of the empty match too (IEEE 1800-2023 16.9.2.1, 16.9.5), and fails when an
// operand does. Each tick's passes and failures are checked against a model of each attempt.
module t (
    input clk
);
  localparam int END = 90;
  localparam int ROWS = 5;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[21] | crc[25];
  bit ha[END + 8], hb[END + 8], hc[END + 8], hd[END + 8];
  int passes[ROWS][END + 1];
  int fails[ROWS][END + 1];
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b [*0:1]) and (d ##1 b))
    ++passes[0][$sampled(cyc)];
  else ++fails[0][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) (b [*0:1] ##1 a) and (d ##1 b))
    ++passes[1][$sampled(cyc)];
  else ++fails[1][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b [*0:1]) and (d ##1 b) and c)
    ++passes[2][$sampled(cyc)];
  else ++fails[2][$sampled(cyc)];
  // Lowered so before, under an implication and of an 'intersect'
  assert property (@(posedge clk) disable iff (cyc > END) c |-> (a ##1 b [*0:1]) and (d ##1 b))
    ++passes[3][$sampled(cyc)];
  else ++fails[3][$sampled(cyc)];
  assert property (@(posedge clk) disable iff (cyc > END) (a ##1 b [*0:1]) intersect (d ##1 b))
    ++passes[4][$sampled(cyc)];
  else ++fails[4][$sampled(cyc)];

  // The tick an attempt of the row from s resolves on, passed set if it passes
  function automatic int resolve(input int row, input int s, output bit passed);
    int failL, failR;
    bit matchL;
    passed = 0;
    case (row)
      1: begin
        // b [*0:1] ##1 a matches on s (empty b) or s + 1; d ##1 b on s + 1
        matchL = ha[s] || (hb[s] && ha[s + 1]);
        failL = !ha[s] && !hb[s] ? s : s + 1;
        failR = !hd[s] ? s : !hb[s + 1] ? s + 1 : -1;
        if (matchL && failR < 0) begin
          passed = 1;
          return s + 1;
        end
        if (matchL) return failR;
        return failR >= 0 && failR < failL ? failR : failL;
      end
      default: begin
        // a ##1 b [*0:1] matches on s (empty b) or s + 1; d ##1 b on s + 1; c on s
        if (row == 3 && !hc[s]) begin
          passed = 1;  // A vacuous success
          return s;
        end
        if (!ha[s] || !hd[s] || (row == 2 && !hc[s])) return s;
        if (!hb[s + 1]) return s + 1;
        passed = 1;
        return s + 1;
      end
    endcase
  endfunction

  always @(posedge clk) begin
    if (cyc < END + 8) begin
      ha[cyc] = a;
      hb[cyc] = b;
      hc[cyc] = c;
      hd[cyc] = d;
    end
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == END + 7) begin
      int expPasses[ROWS][END + 1];
      int expFails[ROWS][END + 1];
      for (int i = 0; i < ROWS; ++i) begin
        for (int s = 0; s <= END; ++s) begin
          int r;
          bit passed;
          r = resolve(i, s, passed);
          if (r > END) continue;
          if (passed) ++expPasses[i][r];
          else ++expFails[i][r];
        end
      end
      for (int i = 0; i < ROWS; ++i) begin
        for (int k = 0; k <= END; ++k) begin
          `checkd(passes[i][k], expPasses[i][k]);
          `checkd(fails[i][k], expFails[i][k]);
        end
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

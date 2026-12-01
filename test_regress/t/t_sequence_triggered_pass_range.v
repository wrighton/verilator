// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The triggered state of a sequence read by an implication with a pass action whose consequent
// has matches of several lengths is that of the tick read (IEEE 1800-2023 16.13.6): each
// assertion passes and fails as one reading, instead, a boolean of the same ticks
module t (
    input clk
);
  localparam int N = 7;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[5];
  wire b = crc[9] & crc[11];
  wire c = crc[13] | crc[14] | crc[15];
  wire d = crc[20] ^ crc[21];
  wire e = crc[30] & crc[33];
  wire f = crc[40] | crc[41];
  wire dis = cyc < 4 || (crc[50] & crc[51] & crc[52] & crc[53]);
  int passes[N], fails[N], twinPasses[N], twinFails[N];

  sequence q0;
    @(posedge clk) e;
  endsequence
  sequence q1;
    @(posedge clk) f ##[0:2] a;
  endsequence
  sequence q2;
    @(posedge clk) !a ##[0:1] c;
  endsequence
  sequence q3;
    @(posedge clk) d;
  endsequence
  sequence q4;
    @(posedge clk) !d ##0 e;
  endsequence
  sequence q5;
    @(posedge clk) e ##0 b;
  endsequence

  assert property (@(posedge clk) disable iff (dis) d |-> f ##[2:3] q0.triggered) ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) disable iff (dis) d |-> f ##[2:3] e) ++twinPasses[0];
  else ++twinFails[0];
  assert property (@(posedge clk) disable iff (dis) d |=> e ##[0:3] q1.triggered) ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) disable iff (dis)
                   d |=> e ##[0:3] (a && (f || $past(f, 1) || $past(f, 2)))) ++twinPasses[1];
  else ++twinFails[1];
  assert property (@(posedge clk) disable iff (dis) a |=> f ##[0:3] q2.triggered) ++passes[2];
  else ++fails[2];
  assert property (@(posedge clk) disable iff (dis) a |=> f ##[0:3] (c && (!a || !$past(a, 1))))
    ++twinPasses[2];
  else ++twinFails[2];
  assert property (@(posedge clk) disable iff (dis) e |=> d ##[2:3] q0.triggered) ++passes[3];
  else ++fails[3];
  assert property (@(posedge clk) disable iff (dis) e |=> d ##[2:3] e) ++twinPasses[3];
  else ++twinFails[3];
  assert property (@(posedge clk) disable iff (dis) !c |-> f ##[1:3] q3.triggered) ++passes[4];
  else ++fails[4];
  assert property (@(posedge clk) disable iff (dis) !c |-> f ##[1:3] d) ++twinPasses[4];
  else ++twinFails[4];
  assert property (@(posedge clk) disable iff (dis) e |=> c ##[1:2] q4.triggered) ++passes[5];
  else ++fails[5];
  assert property (@(posedge clk) disable iff (dis) e |=> c ##[1:2] (!d && e)) ++twinPasses[5];
  else ++twinFails[5];
  assert property (@(posedge clk) disable iff (dis) a |=> b ##[2:3] q5.triggered) ++passes[6];
  else ++fails[6];
  assert property (@(posedge clk) disable iff (dis) a |=> b ##[2:3] (e && b)) ++twinPasses[6];
  else ++twinFails[6];

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 300) begin
      for (int i = 0; i < N; ++i) begin
        `checkd(passes[i], twinPasses[i]);
        `checkd(fails[i], twinFails[i]);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

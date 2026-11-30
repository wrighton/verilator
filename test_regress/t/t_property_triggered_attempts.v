// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Properties reading a sequence's triggered state, which is set on the tick of an attempt (IEEE
// 1800-2023 16.13.6): their passes, failures, pass statements and coverage are those of the same
// properties of the sequence's boolean, where the merged automaton, which lowers them, counts
// these by attempt (see the .py for the coverage).

/* verilator lint_off ASYNCABORT */
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  wire a = crc[0] | crc[5];
  wire d = crc[20] ^ crc[21];
  wire e = crc[30] & crc[33];
  wire f = crc[40] | crc[41];
  wire r = crc[44] & crc[45];
  localparam int END = 300;
  sequence q0;
    @(posedge clk) e;
  endsequence
  sequence q3;
    @(posedge clk) d;
  endsequence
  localparam int N = 12;
  // Of each row, [0] reads the triggered state and [1] is of the boolean
  int passes[N][2], fails[N][2], stmts[N][2];
`define ROW(k, j, name, prop) \
  assert property (@(posedge clk) disable iff (cyc > END) prop) ++passes[k][j]; \
  else ++fails[k][j]; \
  name: cover property (@(posedge clk) disable iff (cyc > END) prop) ++stmts[k][j]; \
  name``_q: cover property (@(posedge clk) disable iff (cyc > END) prop);
  `ROW(0, 0, trig0, a ##[1:2] q3.triggered)
  `ROW(0, 1, twin0, a ##[1:2] d)
  `ROW(1, 0, trig1, d |-> f ##[1:$] q0.triggered)
  `ROW(1, 1, twin1, d |-> f ##[1:$] e)
  `ROW(2, 0, trig2, d |-> (f [-> 1]) ##1 q0.triggered)
  `ROW(2, 1, twin2, d |-> (f [-> 1]) ##1 e)
  `ROW(3, 0, trig3, accept_on (r) (f ##1 q0.triggered))
  `ROW(3, 1, twin3, accept_on (r) (f ##1 e))
  `ROW(4, 0, trig4, accept_on (r) (f ##[1:$] q0.triggered))
  `ROW(4, 1, twin4, accept_on (r) (f ##[1:$] e))
  `ROW(5, 0, trig5, reject_on (r) (f ##[1:2] q0.triggered))
  `ROW(5, 1, twin5, reject_on (r) (f ##[1:2] e))
  `ROW(6, 0, trig6, not (f ##1 q0.triggered))
  `ROW(6, 1, twin6, not (f ##1 e))
  `ROW(7, 0, trig7, d |-> f ##[2:3] q0.triggered)
  `ROW(7, 1, twin7, d |-> f ##[2:3] e)
  `ROW(8, 0, trig8, (f or a) ##1 q0.triggered)
  `ROW(8, 1, twin8, (f or a) ##1 e)
  `ROW(9, 0, trig9, f ##1 q0.triggered)
  `ROW(9, 1, twin9, f ##1 e)
  `ROW(10, 0, trig10, d |-> accept_on (r) (f ##[1:$] q0.triggered))
  `ROW(10, 1, twin10, d |-> accept_on (r) (f ##[1:$] e))
  `ROW(11, 0, trig11, q0.triggered |-> f ##[1:2] a)
  `ROW(11, 1, twin11, e |-> f ##[1:2] a)
`undef ROW
  initial begin
    repeat (END + 10) @(negedge clk);
    `checkd(stmts[0][0], stmts[0][1]);
    `checkd(passes[1][0], passes[1][1]);
    `checkd(fails[1][0], fails[1][1]);
    `checkd(stmts[1][0], stmts[1][1]);
    `checkd(passes[2][0], passes[2][1]);
    `checkd(fails[2][0], fails[2][1]);
    `checkd(stmts[2][0], stmts[2][1]);
    `checkd(fails[3][0], fails[3][1]);
    `checkd(fails[4][0], fails[4][1]);
    `checkd(fails[5][0], fails[5][1]);
    `checkd(passes[6][0], passes[6][1]);
    `checkd(fails[6][0], fails[6][1]);
    `checkd(passes[7][0], passes[7][1]);
    `checkd(fails[7][0], fails[7][1]);
    `checkd(stmts[7][0], stmts[7][1]);
    `checkd(passes[8][0], passes[8][1]);
    `checkd(fails[8][0], fails[8][1]);
    `checkd(stmts[8][0], stmts[8][1]);
    `checkd(passes[9][0], passes[9][1]);
    `checkd(fails[9][0], fails[9][1]);
    `checkd(stmts[9][0], stmts[9][1]);
    `checkd(fails[10][0], fails[10][1]);
    `checkd(passes[11][0], passes[11][1]);
    `checkd(fails[11][0], fails[11][1]);
    `checkd(stmts[11][0], stmts[11][1]);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

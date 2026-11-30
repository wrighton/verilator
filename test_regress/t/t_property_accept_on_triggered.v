// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An accept_on over a sequence reading a sequence's triggered state, which is set on the tick of
// an attempt (IEEE 1800-2023 16.13.6): its attempts fail as those of the same property of the
// sequence's boolean do (16.12.14). The failures are those of a per-attempt reference.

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
  int passes[4], fails[4];
  // With a pass action, which the lowering per attempt takes of the property of the boolean
`define ROW(k, prop) \
  assert property (@(posedge clk) disable iff (cyc > END) prop) ++passes[k]; else ++fails[k];
  `ROW(0, accept_on (r) (f ##1 q0.triggered))
  `ROW(1, accept_on (r) (f ##1 e))
  `ROW(2, accept_on (r) (a ##[1:2] q3.triggered))
  `ROW(3, accept_on (r) (a ##[1:2] d))
`undef ROW
  initial begin
    repeat (END + 10) @(negedge clk);
    `checkd(fails[0], fails[1]);
    `checkd(fails[2], fails[3]);
    `checkd(fails[0], 169);
    `checkd(fails[2], 92);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The subroutine calls of a sequence match item of an operand of an 'or', or of an 'and' at the
// end of the property, run at each end point of their subsequence, also after the attempt is
// decided, where the other operand of the 'or' has matched or of the 'and' has failed (IEEE
// 1800-2023 16.11), once a tick, against a model; and the outcomes are those of the property
// without its match items
module t (
    input clk
);
  int cyc = 0;
  bit [31:0] crc = 32'h1;
  bit a, b, c, d;
  int calls[13], exp[13];
  int passes[9], fails[9], freePasses[9], freeFails[9];
  int orCalls = 0;
  function automatic void f(int k);
    ++calls[k];
  endfunction
  function automatic void g();
    ++orCalls;
  endfunction
  // The values of the tick before, and the one before that
  bit a1, a2, c1, c2, d1;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[30:0], crc[31] ^ crc[21] ^ crc[1] ^ crc[0]};
    a <= crc[0] & crc[3];
    b <= crc[2] | crc[5];
    c <= crc[7];
    d <= crc[9] | crc[11];
    if (cyc >= 1) begin
      if (a1 && b) ++exp[0];
      if (a2 && b) ++exp[1];
      if (a1 && b) ++exp[2];
      if (a2 && b) ++exp[3];
      if (b) ++exp[4];
      if (b) ++exp[5];
      if (a1 && c1 && b) ++exp[6];
      if (a1 && b) ++exp[7];
      if (c2 && d1 && b) ++exp[8];
      if (a1 && b) ++exp[9];
      if ((a1 || a2) && b) ++exp[10];
      if (c1 && d) ++exp[11];
      if (a1 && b) ++exp[12];
    end
    a2 = a1;
    a1 = a;
    c2 = c1;
    c1 = c;
    d1 = d;
    if (cyc == 99) begin
      for (int i = 0; i < 13; ++i) `checkd(calls[i], exp[i]);
      // Of one attempt, at each end point of the 'or', of different lengths
      `checkd(orCalls, 2);
      for (int i = 0; i < 9; ++i) begin
        `checkd(passes[i], freePasses[i]);
        `checkd(fails[i], freeFails[i]);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  /* verilator lint_off SIDEEFFECT */
  assert property (@(posedge clk) (a ##1 (b, f(0))) or (a ##2 (b, f(1)))) ++passes[0];
  else ++fails[0];
  assert property (@(posedge clk) (a ##1 b) or (a ##2 b)) ++freePasses[0];
  else ++freeFails[0];
  assert property (@(posedge clk) a |-> ((##1 (b, f(2))) or (##2 (b, f(3))))) ++passes[1];
  else ++fails[1];
  assert property (@(posedge clk) a |-> ((##1 b) or (##2 b))) ++freePasses[1];
  else ++freeFails[1];
  assert property (@(posedge clk) (1 ##1 (b, f(4))) and a) ++passes[2];
  else ++fails[2];
  assert property (@(posedge clk) (1 ##1 b) and a) ++freePasses[2];
  else ++freeFails[2];
  assert property (@(posedge clk) (1 ##1 (b, f(5))) and (a ##1 1)) ++passes[3];
  else ++fails[3];
  assert property (@(posedge clk) (1 ##1 b) and (a ##1 1)) ++freePasses[3];
  else ++freeFails[3];
  assert property (@(posedge clk) a |-> ((c ##1 (b, f(6))) and (d ##2 1))) ++passes[4];
  else ++fails[4];
  assert property (@(posedge clk) a |-> ((c ##1 b) and (d ##2 1))) ++freePasses[4];
  else ++freeFails[4];
  assert property (@(posedge clk) (a ##1 (b, f(7))) or (c ##1 d ##1 (b, f(8)))) ++passes[5];
  else ++fails[5];
  assert property (@(posedge clk) (a ##1 b) or (c ##1 d ##1 b)) ++freePasses[5];
  else ++freeFails[5];
  assert property (@(posedge clk) a |=> ((b, f(9)) and (c ##1 d))) ++passes[6];
  else ++fails[6];
  assert property (@(posedge clk) a |=> (b and (c ##1 d))) ++freePasses[6];
  else ++freeFails[6];
  assert property (@(posedge clk) (a ##[1:2] (b, f(10))) or (c ##1 (d, f(11)))) ++passes[7];
  else ++fails[7];
  assert property (@(posedge clk) (a ##[1:2] b) or (c ##1 d)) ++freePasses[7];
  else ++freeFails[7];
  assert property (@(posedge clk) (a ##1 (b, f(12))) and (c ##[0:2] d)) ++passes[8];
  else ++fails[8];
  assert property (@(posedge clk) (a ##1 b) and (c ##[0:2] d)) ++freePasses[8];
  else ++freeFails[8];
  assert property (@(posedge clk) cyc == 1 |-> ((##1 (1, g())) or (##2 (1, g()))));
  /* verilator lint_on SIDEEFFECT */
endmodule

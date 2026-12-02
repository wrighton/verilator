// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A subroutine call of a sequence match item passes a ref or const ref argument by reference,
// and an input one its sampled value, and runs in the Reactive region, like an action block, so
// reads by reference what the action block reads, the calls of a match item in list order
// (IEEE 1800-2023 16.11); counted against a model of the attempts reaching it
module t (
    input clk
);
  int cyc = 0;
  bit [31:0] crc = 32'h1;
  bit a, b;
  int refCount = 0, refCount2 = 0, valCount = 0, seen = 0, fails = 0;
  int x = 0;
  int constSum = 0, actSum = 0, expX = 0;
  int expRef = 0, expRef2 = 0, expSeen = 0;
  bit a_1 = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[30:0], crc[31] ^ crc[21] ^ crc[1] ^ crc[0]};
    a <= crc[0];
    b <= crc[3];
    x <= cyc * 3;
    if (cyc >= 1) ++expRef;
    if (a_1 && b) begin
      ++expRef2;
      expSeen += cyc;
    end
    a_1 = a;
  end
  function automatic void recRef(ref int counter);
    ++counter;
  endfunction
  function automatic void recConstRef(const ref int v);
    constSum += v;
  endfunction
  // Logs a tag with the value read, by value or by reference
  int log[$];
  function automatic void logIn(int v, int tag);
    log.push_back(tag * 1000 + v);
  endfunction
  function automatic void logRef(const ref int v, input int tag);
    log.push_back(tag * 1000 + v);
  endfunction
  function automatic void recVal(int v);
    ++valCount;
    seen += v;
  endfunction
  /* verilator lint_off SIDEEFFECT */
  assert property (@(posedge clk) 1 ##1 (1, recRef(refCount)));
  assert property (@(posedge clk) a ##1 (b, recRef(refCount2)))
  else ++fails;
  assert property (@(posedge clk) a ##1 (b, recVal(cyc)))
  else ++fails;
  assert property (@(posedge clk) 1 ##1 (1, recConstRef(x))) actSum += x;
  // x read sampled, 3 * (cyc - 1), or there, 3 * cyc
  assert property (@(posedge clk) cyc == 2 |-> (1, logIn(x, 1), logRef(x, 2), logIn(x, 3)));
  assert property (@(posedge clk)
    cyc == 4 |-> (1, logIn(x, 4)) ##1 (1, logRef(x, 5), logIn(x, 6)));
  /* verilator lint_on SIDEEFFECT */
  // The value of x after the clock, which the attempts reaching the item read
  always @(negedge clk) begin
    if (cyc >= 2) expX += x;
    if (cyc == 60) begin
      `checkd(refCount, expRef);
      `checkd(refCount2, expRef2);
      `checkd(constSum, actSum);
      `checkd(constSum, expX);
      `checkd(log.size(), 6);
      `checkd(log[0], 1003);
      `checkd(log[1], 2006);
      `checkd(log[2], 3003);
      `checkd(log[3], 4009);
      `checkd(log[4], 5015);
      `checkd(log[5], 6012);
      `checkd(valCount, expRef2);
      `checkd(seen, expSeen);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

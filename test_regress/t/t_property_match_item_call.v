// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// A match item assigning a value with side effects is evaluated once by each attempt reaching
// it (IEEE 1800-2023 16.10, 16.11): each check is the number of calls of a match item
module t (
    input clk
);
  localparam int N = 60;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] & crc[1];
  wire b = crc[3];
  int calls[16];

  function automatic int f(int k);
    ++calls[k];
    return k;
  endfunction

  // verilog_format: off
  property p1;
    int w;
    (1, w = f(1)) and b;
  endproperty
  assert property (@(posedge clk) p1) else;
  property p2;
    int w;
    ((1, w = f(2)) ##1 b) and (1 ##1 1);
  endproperty
  assert property (@(posedge clk) p2) else;
  property p3;
    int w;
    (1, w = f(3)) intersect (b ##0 1);
  endproperty
  assert property (@(posedge clk) p3) else;
  property p4;
    int w;
    1 ##1 (1, w = f(4));
  endproperty
  assert property (@(posedge clk) p4) else;
  property p5;
    int w;
    not ((1, w = f(5)) ##1 b);
  endproperty
  assert property (@(posedge clk) p5) else;
  property p6;
    int w;
    ((1, w = f(6)) ##1 1) |-> b;
  endproperty
  assert property (@(posedge clk) p6) else;
  property p7;
    int w;
    (1, w = f(7));
  endproperty
  assert property (@(posedge clk) p7) else;
  property p8;
    int w;
    a |-> (1, w = f(8));
  endproperty
  assert property (@(posedge clk) p8) else;
  property p9;
    int w;
    a |-> not ((1, w = f(9)) ##1 b);
  endproperty
  assert property (@(posedge clk) p9) else;
  property p10;
    int w;
    a ##1 (1, w = f(10)) |-> b;
  endproperty
  assert property (@(posedge clk) p10) else;
  property p12;
    int w;
    1 |-> ##1 (1, w = f(12));
  endproperty
  assert property (@(posedge clk) p12) else;
  property p13;
    int w;
    1 and (1, w = f(13));
  endproperty
  assert property (@(posedge clk) p13) else;
  property p14;
    int v, w;
    (1, v = cyc) and (1, w = f(14));
  endproperty
  assert property (@(posedge clk) p14) else;
  property p15;
    int w;
    1 intersect (1, w = f(15));
  endproperty
  assert property (@(posedge clk) p15) else;
  // verilog_format: on

  bit ha[N];
  always @(posedge clk) begin
    if (cyc < N) ha[cyc] = a;
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  always @(negedge clk) begin
    if (cyc == N) begin
      automatic int na = 0, na1 = 0;
      for (int t = 0; t < N; ++t) begin
        if (ha[t]) ++na;
        if (t >= 1 && ha[t - 1]) ++na1;
      end
      `checkd(calls[1], N);
      `checkd(calls[2], N);
      `checkd(calls[3], N);
      `checkd(calls[4], N - 1);
      `checkd(calls[5], N);
      `checkd(calls[6], N);
      `checkd(calls[7], N);
      `checkd(calls[8], na);
      `checkd(calls[9], na);
      `checkd(calls[10], na1);
      `checkd(calls[12], N - 1);
      `checkd(calls[13], N);
      `checkd(calls[14], N);
      `checkd(calls[15], N);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

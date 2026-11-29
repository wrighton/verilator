// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Match items assigning local variables in a consequent (IEEE 1800-2023 16.10) compile without
// a side effect warning, and each attempt reads the value its own match item assigned

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [31:0] crc = 32'h5aa5_1234;
  // Attempts do not overlap: overlapping attempts share a local variable here
  wire a = cyc % 4 == 1 && (crc[0] ^ crc[5]);
  wire b = crc[3] | crc[9];
  wire c = crc[7];
  wire d = crc[11] ^ crc[2];
  wire e = crc[13];
  wire g = crc[17];
  localparam int END = 120;
  bit as[END + 3], bs[END + 3], cs[END + 3], ds[END + 3], es[END + 3], gs[END + 3];
  int fails1 = 0;
  int fails2 = 0;
  int fails3 = 0;
  int fails4 = 0;
  int fails5 = 0;
  int fails6 = 0;

  property p1;
    bit v;
    @(posedge clk) disable iff (cyc >= END) a |=> (b, v = c) ##1 (d == v);
  endproperty
  property p2;
    bit v;
    bit w;
    @(posedge clk) disable iff (cyc >= END) a |-> (b, v = c, w = e) ##1 (d == (v ^ w));
  endproperty
  property p3;
    bit v;
    @(posedge clk) disable iff (cyc >= END) a |-> (b, v = c) ##2 (d == v);
  endproperty
  // Reading another local variable, and assigning a local variable again
  property p4;
    bit v;
    bit w;
    @(posedge clk) disable iff (cyc >= END) a |-> (b, v = c) ##1 (e, w = v ^ g) ##1 (d == w);
  endproperty
  property p5;
    bit v;
    @(posedge clk) disable iff (cyc >= END) a |-> (b, v = c) ##1 (e, v = g) ##1 (d == v);
  endproperty
  // Reading a local variable an earlier assignment of the same match item assigns
  property p6;
    bit v;
    bit w;
    @(posedge clk) disable iff (cyc >= END) a |-> (b, v = c, w = !v) ##1 (d == w);
  endproperty
  assert property (p1)
  else ++fails1;
  assert property (p2)
  else ++fails2;
  assert property (p3)
  else ++fails3;
  assert property (p4)
  else ++fails4;
  assert property (p5)
  else ++fails5;
  assert property (p6)
  else ++fails6;

  always @(posedge clk) begin
    if (cyc < END + 3) begin
      as[cyc] = a;
      bs[cyc] = b;
      cs[cyc] = c;
      ds[cyc] = d;
      es[cyc] = e;
      gs[cyc] = g;
    end
    cyc <= cyc + 1;
    crc <= {crc[30:0], crc[31] ^ crc[21] ^ crc[1] ^ crc[0]};
    if (cyc == END + 4) begin
      automatic int exp1 = 0;
      automatic int exp2 = 0;
      automatic int exp3 = 0;
      automatic int exp4 = 0;
      automatic int exp5 = 0;
      automatic int exp6 = 0;
      // Attempts starting on tick k resolve by k + 2, before END disables the checks
      for (int k = 0; k + 2 < END; ++k) begin
        if (as[k] && (!bs[k + 1] || ds[k + 2] != cs[k + 1])) ++exp1;
        if (as[k] && (!bs[k] || ds[k + 1] != (cs[k] ^ es[k]))) ++exp2;
        if (as[k] && (!bs[k] || ds[k + 2] != cs[k])) ++exp3;
        if (as[k] && (!bs[k] || !es[k + 1] || ds[k + 2] != (cs[k] ^ gs[k + 1]))) ++exp4;
        if (as[k] && (!bs[k] || !es[k + 1] || ds[k + 2] != gs[k + 1])) ++exp5;
        if (as[k] && (!bs[k] || ds[k + 1] != !cs[k])) ++exp6;
      end
      `checkd(fails1, exp1);
      `checkd(fails2, exp2);
      `checkd(fails3, exp3);
      `checkd(fails4, exp4);
      `checkd(fails5, exp5);
      `checkd(fails6, exp6);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

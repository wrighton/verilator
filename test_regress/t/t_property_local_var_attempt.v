// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Local variables assigned on the fixed cycle delays from the start of an attempt and read
// after a range delay, in an operand of 'and' or 'intersect', or in a nested implication,
// read for each attempt the value it assigned (IEEE 1800-2023 16.10). The passes and
// failures of each property are those of a model of each attempt on the same stimulus.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'hc7cd19076311c5d1;
  wire a = crc[0] | crc[3], b = crc[5] | crc[9], c = crc[13] | crc[17], d = crc[21] | crc[25];
  wire [1:0] x = crc[31:30], y = {crc[33], crc[36]};
  bit en = 0;
  initial begin
    repeat (3) @(negedge clk);
    en = 1;
  end
  int npass[18];
  int nfail[18];

  property p_r23;
    logic [1:0] v, u, w;
    logic bv;
    ((a, v = x)) |-> (##[1:3] (y > v));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_r23)
    begin if ($sampled(cyc) <= 200) ++npass[0]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[0]; end

  property p_r33;
    logic [1:0] v, u, w;
    logic bv;
    ((a, v = x)) |-> ((((y == v)) and (##1 (y == v + 1))));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_r33)
    begin if ($sampled(cyc) <= 200) ++npass[1]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[1]; end

  property p_r44;
    logic [1:0] v, u, w;
    logic bv;
    ((a, v = x)) |-> (1'b1 ##[1:3] (y > v) ##2 (x > v));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_r44)
    begin if ($sampled(cyc) <= 200) ++npass[2]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[2]; end

  property p_r55;
    logic [1:0] v, u, w;
    logic bv;
    ((a, v = x)) |-> (##2 1'b1 ##[1:3] (y > v));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_r55)
    begin if ($sampled(cyc) <= 200) ++npass[3]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[3]; end

  property p_r62;
    logic [1:0] v, u, w;
    logic bv;
    (b) |-> ((1'b1, v = x) ##[1:3] (y > v));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_r62)
    begin if ($sampled(cyc) <= 200) ++npass[4]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[4]; end

  property p_rep;
    logic [1:0] v, u, w;
    logic bv;
    (a) |-> ((1'b1, v = x) ##1 b [*2] ##1 (y > v));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_rep)
    begin if ($sampled(cyc) <= 200) ++npass[5]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[5]; end

  property p_r193;
    logic [1:0] v, u, w;
    logic bv;
    ((a, v = x) ##[1:2] (y > v && y < v + 3)) |-> (1'b1);
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_r193)
    begin if ($sampled(cyc) <= 200) ++npass[6]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[6]; end

  property p_r203;
    logic [1:0] v, u, w;
    logic bv;
    (a) |-> ((1'b1, v = x) ##[1:2] ((y > v), u = 2'd1) ##1 (u != 0));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_r203)
    begin if ($sampled(cyc) <= 200) ++npass[7]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[7]; end

  property p_r213;
    logic [1:0] v, u, w;
    logic bv;
    ((a, v = x) ##[1:2] 1'b1) |-> ((1'b1) |-> (1'b1 ##1 (y == v)));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_r213)
    begin if ($sampled(cyc) <= 200) ++npass[8]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[8]; end

  property p_r221;
    logic [1:0] v, u, w;
    logic bv;
    (a) |-> ((1'b1, v = x) ##1 ((b ##1 1'b1) and (1'b1)) ##1 (y > v));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_r221)
    begin if ($sampled(cyc) <= 200) ++npass[9]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[9]; end

  property p_r155;
    logic [1:0] v, u, w;
    logic bv;
    (1'b1, w = x) ##1 (((1'b1, u = y) ##1 b) intersect (c ##1 d)) ##1 (y != w);
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_r155)
    begin if ($sampled(cyc) <= 200) ++npass[10]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[10]; end

  property p_n1;
    logic [1:0] v, u, w;
    logic bv;
    ((a, v = x)) |=> (##[0:2] (b && y == v));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_n1)
    begin if ($sampled(cyc) <= 200) ++npass[11]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[11]; end

  property p_n2;
    logic [1:0] v, u, w;
    logic bv;
    ((a, v = x)) |-> (((##[1:2] (y == v)) and (##2 b)));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_n2)
    begin if ($sampled(cyc) <= 200) ++npass[12]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[12]; end

  property p_n3;
    logic [1:0] v, u, w;
    logic bv;
    ((a, v = x)) |-> (((##[1:2] (y == v)) intersect (##[1:3] b)));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_n3)
    begin if ($sampled(cyc) <= 200) ++npass[13]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[13]; end

  property p_n4;
    logic [1:0] v, u, w;
    logic bv;
    ((a, v = x) ##[0:2] (y == v)) |-> (##1 (x != v));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_n4)
    begin if ($sampled(cyc) <= 200) ++npass[14]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[14]; end

  property p_n5;
    logic [1:0] v, u, w;
    logic bv;
    (a) |=> ((b, v = x) ##[1:2] (y == v));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_n5)
    begin if ($sampled(cyc) <= 200) ++npass[15]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[15]; end

  property p_n6;
    logic [1:0] v, u, w;
    logic bv;
    ((a, bv = b)) |-> (##[1:2] bv);
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_n6)
    begin if ($sampled(cyc) <= 200) ++npass[16]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[16]; end

  property p_thru;
    logic [1:0] v, u, w;
    logic bv;
    (a) |=> ((##1 (c, v = y)) |=> ((((x == v)) throughout (c))));
  endproperty
  assert property (@(posedge clk) disable iff (!en) p_thru)
    begin if ($sampled(cyc) <= 200) ++npass[17]; end
  else begin if ($sampled(cyc) <= 200) ++nfail[17]; end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 212) begin
      `checkd(npass[0], 161);
      `checkd(nfail[0], 34);
      `checkd(npass[1], 71);
      `checkd(nfail[1], 127);
      `checkd(npass[2], 114);
      `checkd(nfail[2], 81);
      `checkd(npass[3], 160);
      `checkd(nfail[3], 34);
      `checkd(npass[4], 149);
      `checkd(nfail[4], 46);
      `checkd(npass[5], 93);
      `checkd(nfail[5], 102);
      `checkd(npass[6], 196);
      `checkd(nfail[6], 0);
      `checkd(npass[7], 137);
      `checkd(nfail[7], 59);
      `checkd(npass[8], 74);
      `checkd(nfail[8], 122);
      `checkd(npass[9], 95);
      `checkd(nfail[9], 100);
      `checkd(npass[10], 50);
      `checkd(nfail[10], 146);
      `checkd(npass[11], 146);
      `checkd(nfail[11], 50);
      `checkd(npass[12], 134);
      `checkd(nfail[12], 62);
      `checkd(npass[13], 134);
      `checkd(nfail[13], 63);
      `checkd(npass[14], 167);
      `checkd(nfail[14], 29);
      `checkd(npass[15], 119);
      `checkd(nfail[15], 77);
      `checkd(npass[16], 157);
      `checkd(nfail[16], 40);
      `checkd(npass[17], 123);
      `checkd(nfail[17], 72);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

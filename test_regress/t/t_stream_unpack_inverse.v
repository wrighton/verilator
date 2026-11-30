// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// IEEE 1800-2023 11.4.14.3: a stream target unpacks the leftmost bits of its source with the
// reverse of the re-ordering a stream packs with (11.4.14.2), also when the slice size does
// not divide the width of the target
module t (
    input clk
);
  typedef struct {
    logic [2:0] p;
    logic [1:0] q;
  } s_t;

  initial begin
    logic [3:0] t4;
    logic [2:0] a;
    logic [1:0] b;
    s_t s;
    {<<3{t4}} = 5'b10110;
    `checkh(t4, 4'b1101);
    {<<3{t4}} = 4'b0001;
    `checkh(t4, 4'b1000);
    {<<3{a, b}} = 7'b1011001;
    `checkh(a, 3'b101);
    `checkh(b, 2'b01);
    {<<3{s}} = 7'b1011001;
    `checkh(s.p, 3'b101);
    `checkh(s.q, 2'b01);
  end

  int cyc = 0;
  logic [127:0] crc = 128'h5aef0c8d_d70a4497_3c1f2e4d_8b6a7f01;

  // Each unpack recovers the values the same stream packed
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[126:0], crc[127] ^ crc[125] ^ crc[100] ^ crc[98]};
    begin
      logic [3:0] y4;
      logic [32:0] y33;
      logic [96:0] y97;
      {<<3{y4}} = {<<3{crc[3:0]}};
      `checkh(y4, crc[3:0]);
      {<<5{y33}} = {<<5{crc[32:0]}};
      `checkh(y33, crc[32:0]);
      {<<7{y97}} = {<<7{crc[96:0]}};
      `checkh(y97, crc[96:0]);
    end
    begin
      // A wider source gives its leftmost bits
      logic [3:0] w4;
      {<<3{w4}} = {4'({<<3{crc[3:0]}}), crc[10:4]};
      `checkh(w4, crc[3:0]);
    end
    begin
      logic [2:0] a;
      logic [1:0] b;
      {<<3{a, b}} = {<<3{crc[4:2], crc[1:0]}};
      `checkh(a, crc[4:2]);
      `checkh(b, crc[1:0]);
      {<<3{a, b}} = {5'({<<3{crc[9:7], crc[6:5]}}), crc[4:0]};
      `checkh(a, crc[9:7]);
      `checkh(b, crc[6:5]);
    end
    begin
      // Nested stream targets unpack in turn
      logic [2:0] c;
      logic [3:0] d;
      logic [4:0] e;
      logic [6:0] f;
      {<<3{{<<2{c}}, d}} = {<<3{{<<2{crc[2:0]}}, crc[6:3]}};
      `checkh(c, crc[2:0]);
      `checkh(d, crc[6:3]);
      {<<5{{>>{e}}, {<<3{f}}}} = {12'({<<5{{>>{crc[4:0]}}, {<<3{crc[11:5]}}}}), crc[14:12]};
      `checkh(e, crc[4:0]);
      `checkh(f, crc[11:5]);
    end
    begin
      logic [2:0] arr[2];
      logic [2:0] desc[1:0];
      s_t st;
      {<<4{arr}} = {<<4{crc[5:3], crc[2:0]}};
      `checkh(arr[0], crc[5:3]);
      `checkh(arr[1], crc[2:0]);
      {<<4{desc}} = {6'({<<4{crc[5:3], crc[2:0]}}), crc[12:6]};
      `checkh(desc[1], crc[5:3]);
      `checkh(desc[0], crc[2:0]);
      {<<3{st}} = {<<3{crc[4:2], crc[1:0]}};
      `checkh(st.p, crc[4:2]);
      `checkh(st.q, crc[1:0]);
    end
    begin
      // A dynamically sized target takes the whole stream
      logic [2:0] q[$];
      logic [2:0] d[];
      bit bits[$];
      {<<4{q}} = {<<4{crc[8:0]}};
      `checkh(q.size(), 3);
      `checkh({q[0], q[1], q[2]}, crc[8:0]);
      {<<5{d}} = {<<5{crc[11:0]}};
      `checkh(d.size(), 4);
      `checkh({d[0], d[1], d[2], d[3]}, crc[11:0]);
      bits = {<<4{crc[8:6], crc[5:3], crc[2:0]}};
      {<<4{q}} = bits;
      `checkh(q.size(), 3);
      `checkh({q[0], q[1], q[2]}, crc[8:0]);
    end
    if (cyc == 20) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule

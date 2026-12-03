// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An inout port read through a streaming concatenation into an inout port of an instance
module leaf (
    inout wire [2:0] p
);
endmodule

module mid (
    inout wire [2:0] io
);
  wire [2:0] b = {<<{io}};
  leaf l (b);
endmodule

// Streams of other orders and slice sizes; a floating bit of the port floats where the stream
// moves it
module leaf4 (
    inout wire [3:0] p
);
endmodule

module leaf6 (
    inout wire [5:0] p
);
endmodule

module mids (
    inout wire [2:0] io,
    inout wire [3:0] io4
);
  wire [2:0] br = {>>{io}};
  wire [3:0] b2 = {<<2{io4}};
  wire [5:0] bc = {<<{io4[1:0], io4[3:2], 2'b10}};
  leaf r (br);
  leaf4 l2 (b2);
  leaf6 lc (bc);
endmodule

// Values of an input port, through operators passing its high impedance on, drive nets that
// inout ports of instances read
module mi (
    input wire [3:0] i4,
    input wire c
);
  wire [3:0] pl = i4;
  wire [3:0] co = {i4[1:0], i4[3:2]};
  wire [3:0] rp = {2{i4[0], i4[1]}};
  wire [3:0] cd = c ? i4 : {i4[0], i4[3:1]};
  wire [3:0] s1 = {<<{i4}};
  wire [3:0] s3 = {<<3{i4}};
  wire [3:0] sc = {<<{i4[1:0], i4[3:2]}};
  wire [3:0] se = {2'b10, i4[1:0]};
  leaf4 l0 (pl);
  leaf4 l1 (co);
  leaf4 l2 (rp);
  leaf4 l3 (cd);
  leaf4 l4 (s1);
  leaf4 l5 (s3);
  leaf4 l6 (sc);
  leaf4 l7 (se);
endmodule

module t;
  logic [2:0] d = 3'b011;
  logic [3:0] d4 = 4'b0001;
  logic e = 1;
  logic e0 = 1;
  wire [2:0] n = e ? d : 3'bzzz;
  wire [3:0] n4 = e ? d4 : 4'bzzzz;
  wire [2:0] h = {d[2:1], e0 ? d[0] : 1'bz};
  mid m (n);
  mids s (
      n,
      n4
  );
  mid hm (h);
  logic [3:0] i4d = 4'b0000;
  logic i4e = 1;
  wire [3:0] i4n = i4e ? i4d : 4'bzzzz;
  mi im (
      i4n,
      1'b1
  );
  // Of the nets of im, each bit that reads z
  `define MI_Z {im.pl === 4'bzzzz, im.co === 4'bzzzz, im.rp === 4'bzzzz, im.cd === 4'bzzzz, \
                im.s1 === 4'bzzzz, im.s3 === 4'bzzzz, im.sc === 4'bzzzz, im.se === 4'b10zz}
  initial begin
    #1;
    `checkh(m.b, 3'b110);
    `checkh({s.br, s.b2, s.bc}, 13'b0110100_010010);
    d = 3'b001;
    #1;
    `checkh(m.l.p, 3'b100);
    e = 0;
    #1;
    `checkh({m.b === 3'bzzz, m.l.p === 3'bzzz, s.br === 3'bzzz, s.b2 === 4'bzzzz,
             s.bc === 6'b01zzzz}, 5'b11111);
    e = 1;
    e0 = 0;
    #1;
    `checkh({hm.b[2] === 1'bz, hm.b[1:0]}, 3'b100);
    // Driven with zeros, nothing reads z; floating, each reads z where the port does
    `checkh(`MI_Z, 8'b00000000);
    i4e = 0;
    #1;
    `checkh(`MI_Z, 8'b11111111);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

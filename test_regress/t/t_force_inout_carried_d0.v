// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%h exp=%h\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// A forced input port fed from an inout port reads as its source is driven, 0 included
module cd_slice_leaf (
    input wire p
);
endmodule

module cd_sext_leaf (
    input wire p
);
endmodule

module cd_stream_leaf (
    input wire p
);
endmodule

module cd_sgn_leaf (
    input wire p
);
endmodule

module cd_hops_leaf (
    input wire p
);
endmodule

module cd_leaf4 (
    input wire [3:0] p
);
endmodule

module cd_signed_src (
    input wire p,
    output wire signed q
);
  assign q = p;
endmodule

module cd_relay (
    inout wire io,
    input bit d
);
  wire [1:0] cat = {d, io};
  wire slice = cat[0];
  cd_slice_leaf slice_leaf (slice);
  wire signed [1:0] sio = {io, d};
  wire signed [3:0] sext = 4'(sio);
  wire sext3 = sext[3];
  cd_sext_leaf sext_leaf (sext3);
  wire [2:0] sv = {<<2{{d, d, io}}};
  wire sw = sv[1];
  cd_stream_leaf stream_leaf (sw);
  wire signed [2:0] sgn3;
  // verilator lint_off WIDTHEXPAND
  // verilator lint_off WIDTHTRUNC
  cd_signed_src sgn_src (
      io,
      sgn3
  );
  // verilator lint_on WIDTHTRUNC
  // verilator lint_on WIDTHEXPAND
  wire sgn2 = sgn3[2];
  cd_sgn_leaf sgn_leaf (sgn2);
endmodule

module cd_multi (
    inout wire [3:0] io
);
  // verilator lint_off MULTIDRIVEN
  wire [3:0] ovl;
  assign ovl[2:0] = io[2:0];
  assign ovl[3:1] = io[3:1];
  // verilator lint_on MULTIDRIVEN
  cd_leaf4 ovl_leaf (ovl);
endmodule

module cd_hops (
    inout wire src
);
  wire first = src;
  wire second = first;
  cd_hops_leaf leaf (second);
endmodule

module t;
  logic en = 1;
  logic val = 0;
  wire carry_net = en ? val : 1'bz;
  cd_relay relay (
      carry_net,
      1'b0
  );
  wire [3:0] multi_net = en ? {4{val}} : 'z;
  cd_multi multi (multi_net);
  wire [1:0] n2 = en ? {val, ~val} : 2'bzz;
  cd_hops h0 (n2[0]);
  cd_hops h1 (n2[1]);
  `define CD {relay.slice_leaf.p, relay.sext_leaf.p, relay.stream_leaf.p, relay.sgn_leaf.p}
  `define CD_Z {relay.slice_leaf.p === 1'bz, relay.sext_leaf.p === 1'bz, \
      relay.stream_leaf.p === 1'bz, relay.sgn_leaf.p === 1'bz}
  initial begin
    #1;
    // Driven 0
    `checkh(`CD, 4'b0000);
    `checkh(`CD_Z, 4'b0000);
    `checkh(multi.ovl_leaf.p, 4'h0);
    `checkh(multi.ovl_leaf.p === 4'bz, 1'b0);
    `checkh({h1.leaf.p, h0.leaf.p}, 2'b01);
    `checkh({h1.leaf.p === 1'bz, h0.leaf.p === 1'bz}, 2'b00);
    // Driven 1
    val = 1;
    #1;
    `checkh(`CD, 4'b1111);
    `checkh(`CD_Z, 4'b0000);
    `checkh(multi.ovl_leaf.p, 4'hf);
    `checkh({h1.leaf.p === 1'bz, h0.leaf.p === 1'bz}, 2'b00);
    // Forced 0 while driven 1
    force relay.slice_leaf.p = 1'b0;
    force relay.sgn_leaf.p = 1'b0;
    force h1.leaf.p = 1'b0;
    #1;
    `checkh({relay.slice_leaf.p, relay.sgn_leaf.p, h1.leaf.p}, 3'b000);
    `checkh({relay.slice_leaf.p === 1'bz, relay.sgn_leaf.p === 1'bz, h1.leaf.p === 1'bz}, 3'b000);
    release relay.slice_leaf.p;
    release relay.sgn_leaf.p;
    release h1.leaf.p;
    // Undriven
    en = 0;
    #1;
    `checkh(`CD_Z, 4'b1111);
    `checkh(multi.ovl_leaf.p === 4'bz, 1'b1);
    `checkh({h1.leaf.p === 1'bz, h0.leaf.p === 1'bz}, 2'b11);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

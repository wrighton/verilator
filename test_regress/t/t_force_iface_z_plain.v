// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%b exp=%b\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%0d exp=%0d\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// A force through an inout port of an interface, z bits included, and its release are seen on
// the module net the port is joined to, on the port, and on nets fed by either, also where
// that net has no driver of z, or no driver (IEEE 1800-2023 10.6.2, 11.4.5, 12.5, 23.3.3.7)

interface ifc #(
    parameter int W = 4
) (
    inout wire [W-1:0] p
);
  wire [W-1:0] seen;
  assign seen = p;
endinterface

module user #(
    parameter int W = 4
) (
    ifc x
);
  wire [W-1:0] copy;
  assign copy = x.p;
  task frc_z();
    force x.p = 'z;
  endtask
endmodule

module t;
  logic [3:0] v;
  logic [64:0] wv;
  logic en;

  // Always driven, driven by z at times, driven in part, and not driven
  wire [3:0] n;
  assign n = v;
  ifc #(4) i (.p(n));
  wire [64:0] w;
  assign w = en ? wv : 'z;
  ifc #(65) k (.p(w));
  wire [3:0] part;
  assign part[1:0] = v[1:0];
  ifc #(4) ip (.p(part));
  user #(4) u (.x(ip));
  wire [32:0] open;
  ifc #(33) io (.p(open));

  // Nets the port and the net feed
  wire [3:0] n_copy = n;
  wire [3:0] p_copy = i.p;
  wire [3:0] pulled = i.p;
  pullup pu[3:0] (pulled);
  tri0 [3:0] part_copy = ip.p;

  int r_n, r_p, r_copy;

  initial begin
    v = 4'b1111;
    wv = '1;
    en = 1'b1;
    #1;
    `checkb(n, 4'b1111);
    `checkb(part, 4'bzz11);
    `checkb(ip.p, 4'bzz11);
    `checkb(open, {33{1'bz}});
    `checkb(part_copy, 4'b0011);
    `checkb(u.copy, 4'bzz11);

    force i.p = 4'b1z0z;
    force k.p = 'z;
    force ip.p[2:1] = 2'b1z;
    force io.p = 33'h1_2345_6789;
    #1;
    `checkb(i.p, 4'b1z0z);
    `checkb(i.seen, 4'b1z0z);
    `checkb(n, 4'b1z0z);
    `checkb(n_copy, 4'b1z0z);
    `checkb(p_copy, 4'b1z0z);
    `checkb(pulled, 4'b1101);
    `checkb(k.p, {65{1'bz}});
    `checkb(w, {65{1'bz}});
    `checkb(ip.p, 4'bz1z1);
    `checkb(part, 4'bz1z1);
    `checkb(part_copy, 4'b0101);
    `checkb(u.copy, 4'bz1z1);
    `checkb(open, 33'h1_2345_6789);
    r_n = 0;
    r_p = 0;
    r_copy = 0;
    case (n)
      4'b1000: r_n = 1;
      4'b1z0z: r_n = 2;
      default: r_n = 3;
    endcase
    case (i.p)
      4'b1000: r_p = 1;
      4'b1z0z: r_p = 2;
      default: r_p = 3;
    endcase
    case (p_copy)
      4'b1000: r_copy = 1;
      4'b1z0z: r_copy = 2;
      default: r_copy = 3;
    endcase
    `checkd(r_n, 2);
    `checkd(r_p, 2);
    `checkd(r_copy, 2);

    // A new driver value doesn't show through, and a second force replaces the first
    v = 4'b0110;
    force io.p[3:0] = 4'bzz01;
    #1;
    `checkb(n, 4'b1z0z);
    `checkb(open, {29'h1234_5678, 4'bzz01});
    `checkb(io.seen, {29'h1234_5678, 4'bzz01});

    release i.p;
    release k.p;
    release ip.p;
    release io.p;
    #1;
    `checkb(n, 4'b0110);
    `checkb(i.p, 4'b0110);
    `checkb(pulled, 4'b0110);
    `checkb(w, {65{1'b1}});
    `checkb(part, 4'bzz10);
    `checkb(u.copy, 4'bzz10);
    `checkb(open, {33{1'bz}});
    `checkb(io.p, {33{1'bz}});

    // From another module, and through the net
    u.frc_z();
    force n = 4'bzz11;
    #1;
    `checkb(part, 4'bzzzz);
    `checkb(ip.p, 4'bzzzz);
    `checkb(n, 4'bzz11);
    `checkb(i.p, 4'bzz11);
    release part;
    release n;
    #1;
    `checkb(ip.p, 4'bzz10);
    `checkb(i.p, 4'b0110);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

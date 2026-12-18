// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%b exp=%b\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// A force of z, or of part of the net, through any inout port of interfaces inside each other
// is seen on all of them and on the module net, whatever the strengths of their drivers, and so
// is a release (IEEE 1800-2023 10.6.2, 23.3.3.7)

interface leaf_if #(
    parameter int W = 4
) (
    inout wire [W-1:0] p
);
  logic en = 1'b0;
  logic [W-1:0] d = '0;
  assign (strong0, strong1) p = en ? d : 'z;
  wire [W-1:0] seen = p;
  task frc_z();
    force p = 'z;
  endtask
endinterface

// Forces its own port outside of a task
interface forcing_if (
    inout wire [3:0] p
);
  logic on = 1'b0;
  logic [3:0] f = 4'b0101;
  always @(posedge on) force p = f;
  always @(negedge on) release p;
endinterface

interface forcing_mid_if (
    inout wire [3:0] p
);
  logic en = 1'b0;
  assign p = en ? 4'b1100 : 'z;
  forcing_if c (.p(p));
endinterface

interface mid_if #(
    parameter int W = 4
) (
    inout wire [W-1:0] p
);
  leaf_if #(W) c (.p(p));
endinterface

interface top_if #(
    parameter int W = 4
) (
    inout wire [W-1:0] p
);
  mid_if #(W) c (.p(p));
endinterface

module pass_m (
    inout wire [3:0] q
);
  leaf_if #(4) c (.p(q));
endmodule

module t;
  logic [3:0] v = 4'b1111;
  wire [3:0] n = v;
  wire [64:0] w;
  wire [3:0] open;
  top_if #(4) o (.p(n));
  top_if #(65) k (.p(w));
  top_if #(4) q (.p(open));
  // Left open, which is a net of its own
  top_if #(4) lone ();
  forcing_mid_if own (.p());
  forcing_mid_if own2 ();
  // Through a port of a module, from a net that is always driven
  wire [3:0] m = v;
  pass_m pass (.q(m));

  // verilog_format: off
`define ALL(expv) \
    `checkb(n, expv); \
    `checkb(o.p, expv); \
    `checkb(o.c.p, expv); \
    `checkb(o.c.c.p, expv); \
    `checkb(o.c.c.seen, expv)
  // verilog_format: on

  initial begin
    #1;
    `ALL(4'b1111);
    `checkb(k.c.c.p, {65{1'bz}});
    force o.p = 4'b1z0z;
    #1;
    `ALL(4'b1z0z);
    force o.c.p[1:0] = 2'b1z;
    v = 4'b0000;
    #1;
    `ALL(4'b1z1z);
    force o.c.c.p = 4'bzz01;
    #1;
    `ALL(4'bzz01);
    release o.c.p;
    #1;
    `ALL(4'b0000);
    o.c.c.frc_z();
    #1;
    `ALL(4'bzzzz);
    release n;
    #1;
    `ALL(4'b0000);

    `checkb(m, 4'b0000);
    force pass.c.p = 4'bz01z;
    #1;
    `checkb(m, 4'bz01z);
    `checkb(pass.q, 4'bz01z);
    `checkb(pass.c.seen, 4'bz01z);
    release pass.c.p;
    #1;
    `checkb(m, 4'b0000);
    `checkb(pass.q, 4'b0000);

    // Wide, driven only in the innermost interface
    k.c.c.d = {1'b1, 64'h0123_4567_89ab_cdef};
    k.c.c.en = 1'b1;
    #1;
    `checkb(w, {1'b1, 64'h0123_4567_89ab_cdef});
    force k.p[64:60] = 5'bz01z1;
    #1;
    `checkb(w, {5'bz01z1, 60'h123_4567_89ab_cdef});
    `checkb(k.c.c.p, {5'bz01z1, 60'h123_4567_89ab_cdef});
    release k.c.p;
    k.c.c.en = 1'b0;
    #1;
    `checkb(w, {65{1'bz}});
    `checkb(k.c.p, {65{1'bz}});

    // Not driven
    force q.c.c.p = 4'b0110;
    #1;
    `checkb(open, 4'b0110);
    release q.c.c.p;
    #1;
    `checkb(open, 4'bzzzz);
    `checkb(q.c.p, 4'bzzzz);

    // Left open
    `checkb(lone.p, 4'bzzzz);
    force lone.c.p = 4'b10z1;
    own.c.on = 1'b1;
    own2.en = 1'b1;
    #1;
    `checkb(lone.p, 4'b10z1);
    `checkb(lone.c.c.p, 4'b10z1);
    `checkb(own.p, 4'b0101);
    `checkb(own.c.p, 4'b0101);
    `checkb(own2.p, 4'b1100);
    own.c.f = 4'b1010;
    own.en = 1'b1;
    own2.en = 1'b0;
    #1;
    `checkb(own.p, 4'b1010);
    `checkb(own2.c.p, 4'bzzzz);
    release lone.p;
    own.c.on = 1'b0;
    #1;
    `checkb(lone.c.c.p, 4'bzzzz);
    `checkb(own.p, 4'b1100);
    `checkb(own.c.p, 4'b1100);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

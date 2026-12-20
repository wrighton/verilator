// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An inout port of an interface driven across hierarchy, through an interface port of
// another module, is one more driver of the net it connects to, resolved with the other
// drivers of that net, and reads the resolved net back (IEEE 1800-2023 6.6.1, 23.3.3, 28.12)

interface ifc (
    inout [6:0] d
);
  modport m(inout d);
endinterface

// An interface also driving its port
interface ifc_own (
    inout [4:0] d,
    input oe,
    input [4:0] v
);
  assign d = oe ? v : 'z;
endinterface

// An interface pulling its port up
interface ifc_pull (
    inout [6:0] d
);
  pullup (d);
endinterface

module drv (
    ifc i,
    input en,
    input [6:0] v,
    output [6:0] seen
);
  assign i.d = en ? v : 7'bz;
  assign seen = i.d;
endmodule

module drvm (
    ifc.m i,
    input en,
    input [6:0] v
);
  assign i.d = en ? v : 7'bz;
endmodule

module drv_own (
    ifc_own i,
    input en,
    input [4:0] v
);
  assign i.d = en ? v : 5'bz;
endmodule

module drv_pull (
    ifc_pull i,
    input en,
    input [6:0] v
);
  assign i.d = en ? v : 7'bz;
endmodule

module t;
  // One driver through the interface port
  logic ea = 0;
  logic [6:0] va = 7'h00;
  wire [6:0] bus_a;
  wire [6:0] seen_a;
  ifc ia (.d(bus_a));
  drv ua (
      .i(ia),
      .en(ea),
      .v(va),
      .seen(seen_a)
  );

  // A driver in the parent too
  logic eb = 0;
  logic tb = 0;
  logic [6:0] vb = 7'h00;
  logic [6:0] tvb = 7'h00;
  wire [6:0] bus_b;
  wire [6:0] seen_b;
  ifc ib (.d(bus_b));
  drv ub (
      .i(ib),
      .en(eb),
      .v(vb),
      .seen(seen_b)
  );
  assign bus_b = tb ? tvb : 7'bz;

  // Through a modport
  logic ec = 0;
  logic [6:0] vc = 7'h00;
  wire [6:0] bus_c;
  ifc ic (.d(bus_c));
  drvm uc (
      .i(ic.m),
      .en(ec),
      .v(vc)
  );

  // A driver in the interface too
  logic oed = 0;
  logic ed = 0;
  logic [4:0] vd = 5'h00;
  logic [4:0] ved = 5'h00;
  wire [4:0] bus_d;
  ifc_own id (
      .d(bus_d),
      .oe(oed),
      .v(vd)
  );
  drv_own ud (
      .i(id),
      .en(ed),
      .v(ved)
  );

  // A net pulled up in the parent
  logic ee = 0;
  logic [6:0] ve = 7'h00;
  wire [6:0] bus_e;
  wire [6:0] seen_e;
  pullup (bus_e);
  ifc ie (.d(bus_e));
  drv ue (
      .i(ie),
      .en(ee),
      .v(ve),
      .seen(seen_e)
  );

  // Two modules driving one interface
  logic ef1 = 0;
  logic ef2 = 0;
  logic [6:0] vf1 = 7'h00;
  logic [6:0] vf2 = 7'h00;
  wire [6:0] bus_f;
  wire [6:0] seen_f;
  ifc if2 (.d(bus_f));
  drv uf1 (
      .i(if2),
      .en(ef1),
      .v(vf1),
      .seen(seen_f)
  );
  drvm uf2 (
      .i(if2.m),
      .en(ef2),
      .v(vf2)
  );

  // A port pulled up in its interface
  logic eg = 0;
  logic [6:0] vg = 7'h00;
  wire [6:0] bus_g;
  ifc_pull ig (.d(bus_g));
  drv_pull ug (
      .i(ig),
      .en(eg),
      .v(vg)
  );

  // An unconnected port
  logic eu = 0;
  logic [6:0] vu = 7'h00;
  wire [6:0] seen_u;
  // verilator lint_off PINMISSING
  ifc iu ();
  // verilator lint_on PINMISSING
  drv uu (
      .i(iu),
      .en(eu),
      .v(vu),
      .seen(seen_u)
  );

  initial begin
    #1;
    `checkh(bus_a, 7'hzz);
    `checkh(bus_a === 7'hzz, 1'b1);
    `checkh(seen_a, 7'hzz);
    `checkh(bus_b, 7'hzz);
    `checkh(bus_c, 7'hzz);
    `checkh(bus_d, 5'hzz);
    `checkh(bus_e, 7'h7f);
    `checkh(bus_e === 7'h7f, 1'b1);
    `checkh(seen_e, 7'h7f);
    `checkh(bus_f, 7'hzz);
    `checkh(seen_f, 7'hzz);
    `checkh(bus_g, 7'h7f);
    `checkh(ig.d, 7'h7f);
    `checkh(seen_u, 7'hzz);

    ea = 1;
    eb = 1;
    vb = 7'h5a;
    ec = 1;
    ed = 1;
    ved = 5'h13;
    ee = 1;
    ve = 7'h3e;
    ef1 = 1;
    vf1 = 7'h21;
    eg = 1;
    vg = 7'h05;
    eu = 1;
    vu = 7'h4c;
    #1;
    `checkh(bus_a, 7'h00);
    `checkh(bus_a === 7'h00, 1'b1);
    `checkh(bus_a === 7'hzz, 1'b0);
    `checkh(bus_a === 7'h0z, 1'b0);
    `checkh(ia.d === 7'hzz, 1'b0);
    `checkh(seen_a, 7'h00);
    `checkh(bus_b, 7'h5a);
    `checkh(seen_b, 7'h5a);
    `checkh(bus_c, 7'h00);
    `checkh(bus_c === 7'h00, 1'b1);
    `checkh(bus_d, 5'h13);
    `checkh(bus_e, 7'h3e);
    `checkh(seen_e, 7'h3e);
    `checkh(bus_f, 7'h21);
    `checkh(seen_f, 7'h21);
    `checkh(bus_g, 7'h05);
    `checkh(ig.d, 7'h05);
    `checkh(seen_u, 7'h4c);
    `checkh(iu.d, 7'h4c);

    va = 7'h12;
    ef1 = 0;
    ef2 = 1;
    vf2 = 7'h46;
    #1;
    `checkh(bus_a, 7'h12);
    `checkh(bus_a === 7'h12, 1'b1);
    `checkh(seen_a, 7'h12);
    `checkh(bus_f, 7'h46);
    `checkh(seen_f, 7'h46);

    eb = 0;
    tb = 1;
    tvb = 7'h43;
    ed = 0;
    oed = 1;
    vd = 5'h09;
    ee = 0;
    ef2 = 0;
    eg = 0;
    #1;
    `checkh(bus_b, 7'h43);
    `checkh(bus_b === 7'h43, 1'b1);
    `checkh(seen_b, 7'h43);
    `checkh(bus_d, 5'h09);
    `checkh(bus_d === 5'h09, 1'b1);
    `checkh(bus_e, 7'h7f);
    `checkh(seen_e, 7'h7f);
    `checkh(bus_f, 7'hzz);
    `checkh(seen_f, 7'hzz);
    `checkh(bus_g, 7'h7f);

    ea = 0;
    tb = 0;
    oed = 0;
    #1;
    `checkh(bus_a, 7'hzz);
    `checkh(seen_a, 7'hzz);
    `checkh(bus_b, 7'hzz);
    `checkh(bus_b === 7'hzz, 1'b1);
    `checkh(seen_b, 7'hzz);
    `checkh(bus_d, 5'hzz);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

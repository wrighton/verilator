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
// another module, drives the net it connects to with the value and enable of its drivers
// (IEEE 1800-2023 6.6.1, 23.3.3, 25.4); case equality compares that enable (11.4.5)

interface ifc (
    inout [7:0] d
);
  modport m(inout d);
endinterface

// An interface also driving its port
interface ifc_own (
    inout [3:0] d,
    input oe,
    input [3:0] v
);
  assign d = oe ? v : 'z;
endinterface

module drv (
    ifc i,
    input en,
    input [7:0] v,
    output [7:0] seen
);
  assign i.d = en ? v : 8'bz;
  assign seen = i.d;
endmodule

module drvm (
    ifc.m i,
    input en,
    input [7:0] v
);
  assign i.d = en ? v : 8'bz;
endmodule

module drv_own (
    ifc_own i,
    input en,
    input [3:0] v
);
  assign i.d = en ? v : 4'bz;
endmodule

module t;
  logic ea, eb, tb, ec, oed, ed, ee, eu;
  logic [7:0] va, vb, tvb, vc, ve, vu;
  logic [3:0] vd, ved;

  // One driver through the interface port
  wire [7:0] bus_a;
  wire [7:0] seen_a;
  ifc ia (.d(bus_a));
  drv ua (
      .i(ia),
      .en(ea),
      .v(va),
      .seen(seen_a)
  );

  // A driver in the parent too
  wire [7:0] bus_b;
  wire [7:0] seen_b;
  ifc ib (.d(bus_b));
  drv ub (
      .i(ib),
      .en(eb),
      .v(vb),
      .seen(seen_b)
  );
  assign bus_b = tb ? tvb : 8'bz;

  // Through a modport
  wire [7:0] bus_c;
  ifc ic (.d(bus_c));
  drvm uc (
      .i(ic.m),
      .en(ec),
      .v(vc)
  );

  // A driver in the interface too
  wire [3:0] bus_d;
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

  // A pulled net
  wire [7:0] bus_e;
  wire [7:0] seen_e;
  pullup (bus_e);
  ifc ie (.d(bus_e));
  drv ue (
      .i(ie),
      .en(ee),
      .v(ve),
      .seen(seen_e)
  );

  // An unconnected port
  wire [7:0] seen_u;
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
    ea = 0;
    eb = 0;
    tb = 0;
    ec = 0;
    oed = 0;
    ed = 0;
    ee = 0;
    eu = 0;
    va = 8'h00;
    vb = 8'h00;
    tvb = 8'h00;
    vc = 8'h00;
    vd = 4'h0;
    ved = 4'h0;
    ve = 8'h00;
    vu = 8'h00;
    #1;
    `checkh(bus_a, 8'hzz);
    `checkh(bus_a === 8'hzz, 1'b1);
    `checkh(bus_a !== 8'h00, 1'b1);
    `checkh(seen_a, 8'hzz);
    `checkh(bus_b, 8'hzz);
    `checkh(bus_c, 8'hzz);
    `checkh(bus_c === 8'h00, 1'b0);
    `checkh(bus_d, 4'hz);
    `checkh(bus_e, 8'hff);
    `checkh(bus_e === 8'hff, 1'b1);
    `checkh(seen_e, 8'hff);
    `checkh(seen_u, 8'hzz);

    ea = 1;
    eb = 1;
    vb = 8'h5a;
    ec = 1;
    ed = 1;
    ee = 1;
    ve = 8'h7e;
    eu = 1;
    #1;
    `checkh(bus_a, 8'h00);
    `checkh(bus_a === 8'h00, 1'b1);
    `checkh(bus_a !== 8'h00, 1'b0);
    `checkh(bus_a === 8'hzz, 1'b0);
    `checkh(bus_a === 8'h0z, 1'b0);
    `checkh(ia.d === 8'hzz, 1'b0);
    `checkh(seen_a, 8'h00);
    case (bus_a)
      8'h00: ;
      default: `stop;
    endcase
    `checkh(bus_b, 8'h5a);
    `checkh(bus_b === 8'h5a, 1'b1);
    `checkh(seen_b, 8'h5a);
    `checkh(bus_c, 8'h00);
    `checkh(bus_c === 8'h00, 1'b1);
    `checkh(bus_c !== 8'h00, 1'b0);
    `checkh(bus_d, 4'h0);
    `checkh(bus_d === 4'h0, 1'b1);
    `checkh(bus_e, 8'h7e);
    `checkh(bus_e === 8'h7e, 1'b1);
    `checkh(seen_e, 8'h7e);
    `checkh(seen_u, 8'h00);
    `checkh(iu.d, 8'h00);

    va = 8'h12;
    #1;
    `checkh(bus_a, 8'h12);
    `checkh(bus_a !== 8'h12, 1'b0);
    `checkh(seen_a, 8'h12);

    eb = 0;
    tb = 1;
    tvb = 8'hc3;
    ed = 0;
    oed = 1;
    vd = 4'h9;
    ee = 0;
    #1;
    `checkh(bus_b, 8'hc3);
    `checkh(bus_b === 8'hc3, 1'b1);
    `checkh(seen_b, 8'hc3);
    `checkh(bus_d, 4'h9);
    `checkh(bus_d === 4'h9, 1'b1);
    `checkh(bus_d !== 4'h9, 1'b0);
    `checkh(bus_e, 8'hff);
    `checkh(bus_e === 8'hff, 1'b1);
    `checkh(seen_e, 8'hff);

    ea = 0;
    tb = 0;
    oed = 0;
    #1;
    `checkh(bus_a !== 8'h12, 1'b1);
    `checkh(bus_b, 8'hzz);
    `checkh(bus_b === 8'hzz, 1'b1);
    `checkh(seen_b, 8'hzz);
    `checkh(bus_d, 4'hz);
    `checkh(bus_d === 4'h0, 1'b0);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

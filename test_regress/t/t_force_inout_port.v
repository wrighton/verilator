// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// A force of an inout port forces the net it connects to (IEEE 1800-2023 10.6.2, 23.3.3.7)
module force_harness (
    inout wire [6:0] p,
    input wire take,
    input wire drop
);
  logic [6:0] rhs = 7'h00;
  always @(posedge take) force p = rhs;
  always @(posedge drop) release p;
endmodule

module force_dut (
    input wire [6:0] raw,
    input wire en,
    input wire take,
    input wire drop,
    output wire [6:0] seen
);
  wire [6:0] csr;
  assign csr = en ? raw : 7'bz;
  assign seen = csr;
  force_harness h (
      .p(csr),
      .take(take),
      .drop(drop)
  );
endmodule

module bound_dut (
    input wire [6:0] raw,
    input wire en,
    input wire take,
    input wire drop,
    output wire [6:0] seen
);
  wire [6:0] csr;
  assign csr = en ? raw : 7'bz;
  assign seen = csr;
endmodule
bind bound_dut force_harness h (
    .p(csr),
    .take(take),
    .drop(drop)
);

// A module that drives its inout port, which a force overrides
module driving_harness (
    inout wire [6:0] p,
    input wire en
);
  assign p = en ? 7'h2c : 7'bz;
endmodule

module force_only (
    inout wire [6:0] p
);
endmodule

// A module that forces its inout port and passes it on
module forwarding_harness (
    inout wire [6:0] p,
    input wire en,
    output wire [6:0] y
);
  assign y = en ? p : 7'bz;
  initial begin
    #1 force p = 7'b0z1z0z1;
    #2 release p;
  end
endmodule

// A module processed before the module of the port it reads
module early_observer (
    output logic pattern
);
  initial #2 pattern = t.fw.p === 7'b0z1z0z1;
endmodule

// Inout ports declared without a net kind, which are nets (IEEE 1800-2023 23.2.2.3), as one
// declared a wire is
module kindless_inout (
    inout [6:0] p
);
endmodule

module kindless_inout_nonansi (
    p
);
  inout [6:0] p;
endmodule

module wire_inout_nonansi (
    p
);
  inout wire [6:0] p;
endmodule

module t;
  // Forced zero is driven, also with the raw driver off; each instance is independent
  logic [6:0] raw0 = 7'h11, raw1 = 7'h22;
  logic en0 = 1, en1 = 1, take0 = 0, take1 = 0, drop0 = 0, drop1 = 0;
  wire [6:0] seen0, seen1;
  force_dut d0 (
      .raw(raw0),
      .en(en0),
      .take(take0),
      .drop(drop0),
      .seen(seen0)
  );
  force_dut d1 (
      .raw(raw1),
      .en(en1),
      .take(take1),
      .drop(drop1),
      .seen(seen1)
  );
  initial begin
    #1;
    `checkh(seen0, 7'h11);
    `checkh(seen1, 7'h22);
    d1.h.rhs = 7'h66;
    take0 = 1;
    take1 = 1;
    #1;
    `checkh(d0.csr, 7'h00);
    `checkh(d0.h.p, 7'h00);
    `checkh(seen1, 7'h66);
    d0.h.rhs = 7'h5a;
    d1.h.rhs = 7'h77;
    #1;
    `checkh(seen0, 7'h5a);
    `checkh(seen1, 7'h77);
    en0 = 0;
    #1;
    `checkh(seen0, 7'h5a);
    `checkh(d0.csr === 7'bz, 1'b0);
    d0.h.rhs = 7'h00;
    #1;
    `checkh(seen0, 7'h00);
    `checkh(d0.csr, 7'h00);
    `checkh(d0.csr === 7'bz, 1'b0);
    `checkh(d0.h.p === 7'bz, 1'b0);
    d0.h.rhs = 7'h25;
    raw0 = 7'h33;
    #1;
    `checkh(seen0, 7'h25);
    // A release restores the current state of the raw driver, here off
    drop0 = 1;
    #1;
    `checkh(d0.csr === 7'bz, 1'b1);
    `checkh(d0.h.p === 7'bz, 1'b1);
    en0 = 1;
    #1;
    `checkh(seen0, 7'h33);
    `checkh(d0.h.p, 7'h33);
    `checkh(seen1, 7'h77);
    // A release through the name of the connected net
    raw1 = 7'h44;
    release d1.csr;
    #1;
    `checkh(seen1, 7'h44);
    `checkh(d1.h.p, 7'h44);
    // A force through the connected net and a release through the port
    force d0.csr = 7'h0f;
    #1;
    `checkh(d0.h.p, 7'h0f);
    raw0 = 7'h55;
    release d0.h.p;
    #1;
    `checkh(d0.csr, 7'h55);
    // Bits forced high impedance, and selects forced and released through either name
    force d0.h.p = 7'bzzz0000;
    en0 = 0;
    #1;
    `checkh(d0.csr === 7'bzzz0000, 1'b1);
    `checkh(d0.h.p === 7'bzzz0000, 1'b1);
    en0 = 1;
    release d0.csr[1:0];
    #1;
    `checkh(d0.csr === 7'bzzz0001, 1'b1);
    force d0.h.p[5:2] = 4'ha;
    #1;
    `checkh(d0.csr === 7'bz101001, 1'b1);
    release d0.csr;
    #1;
    `checkh(d0.csr, 7'h55);
  end

  // The same through a bound instance
  logic [6:0] braw = 7'h19;
  logic ben = 1, btake = 0, bdrop = 0;
  wire [6:0] bseen;
  bound_dut b0 (
      .raw(braw),
      .en(ben),
      .take(btake),
      .drop(bdrop),
      .seen(bseen)
  );
  initial begin
    #1;
    b0.h.rhs = 7'h00;
    btake = 1;
    ben = 0;
    #1;
    `checkh(bseen, 7'h00);
    `checkh(b0.csr === 7'bz, 1'b0);
    braw = 7'h1a;
    bdrop = 1;
    #1;
    `checkh(b0.csr === 7'bz, 1'b1);
    ben = 1;
    #1;
    `checkh(bseen, 7'h1a);
  end

  // A net driven only by the connected ports releases to their drive
  logic hen = 0;
  wire [6:0] port_net;
  driving_harness dh (
      .p(port_net),
      .en(hen)
  );
  driving_harness open_driver (.p(), .en(hen));
  force_only fo (.p(port_net));
  initial begin
    #1;
    `checkh(port_net === 7'bz, 1'b1);
    `checkh(open_driver.p === 7'bz, 1'b1);
    force dh.p = 7'h00;
    #1;
    `checkh(port_net, 7'h00);
    `checkh(dh.p, 7'h00);
    hen = 1;
    #1;
    `checkh(port_net, 7'h00);
    `checkh(open_driver.p, 7'h2c);
    `checkh(open_driver.p === 7'bz, 1'b0);
    release port_net;
    #1;
    `checkh(port_net, 7'h2c);
    `checkh(fo.p, 7'h2c);
    force port_net = 7'h01;
    hen = 0;
    #1;
    `checkh(fo.p, 7'h01);
    release fo.p;
    #1;
    `checkh(port_net === 7'bz, 1'b1);
    `checkh(fo.p === 7'bz, 1'b1);
  end

  // A wire with a constant driver, and a wire with no driver, connected to forced ports
  wire [6:0] const_net, lone_net;
  assign const_net = 7'h11;
  force_only fc (.p(const_net));
  force_only fl (.p(lone_net));
  initial begin
    #1;
    force fc.p = 7'h5a;
    force fl.p = 7'h55;
    #1;
    `checkh(const_net, 7'h5a);
    `checkh(lone_net, 7'h55);
    release fc.p;
    release fl.p;
    #1;
    `checkh(const_net, 7'h11);
    `checkh(lone_net === 7'bz, 1'b1);
  end

  // Each forced through its port forces the wire it connects to
  logic [6:0] kind_raw = 7'h12;
  wire [6:0] kind_a, kind_n, kind_w;
  assign kind_a = kind_raw;
  assign kind_n = kind_raw;
  assign kind_w = kind_raw;
  kindless_inout ka (.p(kind_a));
  kindless_inout_nonansi kn (.p(kind_n));
  wire_inout_nonansi kw (.p(kind_w));
  initial begin
    #1;
    force ka.p = 7'h6d;
    force kn.p = 7'h6d;
    force kw.p = 7'h6d;
    #1;
    `checkh(kind_a, 7'h6d);
    `checkh(kind_n, 7'h6d);
    `checkh(kind_w, 7'h6d);
    kind_raw = 7'h13;
    #1;
    `checkh(kind_a, 7'h6d);
    `checkh(kind_n, 7'h6d);
    `checkh(kind_w, 7'h6d);
    release ka.p;
    release kn.p;
    release kw.p;
    #1;
    `checkh(kind_a, 7'h13);
    `checkh(ka.p, 7'h13);
    `checkh(kind_n, 7'h13);
    `checkh(kn.p, 7'h13);
    `checkh(kind_w, 7'h13);
    `checkh(kw.p, 7'h13);
  end

  // A forced port read through another module, and passed on after its release
  logic fen = 1;
  wire [6:0] fnet, fy;
  wire early_pattern;
  assign fnet = fen ? 7'h06 : 7'bz;
  forwarding_harness fw (
      .p(fnet),
      .en(fen),
      .y(fy)
  );
  early_observer eo (.pattern(early_pattern));
  initial begin
    #2;
    `checkh(fnet === 7'b0z1z0z1, 1'b1);
    `checkh(fy === 7'b0z1z0z1, 1'b1);
    #0.1;
    `checkh(early_pattern, 1'b1);
    #1;
    `checkh(fy, 7'h06);
  end

  // An unconnected port with no local driver remains a floating net after release.
  force_only fu (.p());
  initial begin
    #1;
    force fu.p = 7'h2b;
    #1;
    `checkh(fu.p, 7'h2b);
    release fu.p;
    #1;
    `checkh(fu.p === 7'bz, 1'b1);
  end

  // Force and release of an interface port share the connected net, but leave an open port
  // floating after release (IEEE 1800-2023 10.6.2 and 23.3.3).
  bit if_take = 0;
  bit if_drop = 0;
  bit [6:0] if_value = 7'h15;
  bit [6:0] if_drive = 7'h6a;
  wire [6:0] if_net = if_drive;
  force_inout_if fi (.take(if_take), .drop(if_drop), .value(if_value), .p(if_net), .unused());
  initial begin
    #1;
    `checkh(if_net, 7'h6a);
    `checkh(fi.unused === 7'bz, 1'b1);
    if_take = 1;
    #1;
    `checkh(if_net, 7'h15);
    `checkh(fi.p, 7'h15);
    `checkh(fi.unused, 7'h15);
    if_value = 7'h02;
    if_drive = 7'h04;
    #1;
    `checkh(if_net, 7'h02);
    `checkh(fi.p, 7'h02);
    `checkh(fi.unused, 7'h02);
    if_drop = 1;
    #1;
    `checkh(if_net, 7'h04);
    `checkh(fi.p, 7'h04);
    `checkh(fi.unused === 7'bz, 1'b1);
  end

  // A force and release from an interface below another interface share the outer net.
  // The other instance has an independent force state.
  bit relay_take_a = 0;
  bit relay_take_b = 0;
  bit relay_drop = 0;
  bit [6:0] relay_rhs = 7'h15;
  bit [6:0] relay_drive = 7'h72;
  wire [6:0] relay_a = relay_drive;
  wire [6:0] relay_b = relay_drive;
  force_inout_relay_if ia (relay_take_a, relay_drop, relay_rhs, relay_a);
  force_inout_relay_if ib (relay_take_b, 1'b0, 7'h03, relay_b);
  initial begin
    #1;
    `checkh(relay_a, 7'h72);
    `checkh(relay_b, 7'h72);
    relay_take_a = 1;
    #1;
    `checkh(relay_a, 7'h15);
    `checkh(ia.child.p, 7'h15);
    `checkh(relay_b, 7'h72);
    relay_rhs = 7'h2a;
    relay_drive = 7'h49;
    relay_take_b = 1;
    #1;
    `checkh(relay_a, 7'h2a);
    `checkh(relay_b, 7'h03);
    relay_drop = 1;
    #1;
    `checkh(relay_a, 7'h49);
    `checkh(relay_b, 7'h03);
    release relay_b;
    #1;
    `checkh(relay_b, 7'h49);
    `checkh(ib.child.p, 7'h49);
  end

  // A force of high impedance compares as z, inside the interface and through hierarchy
  bit z_take = 0;
  bit z_drop = 0;
  bit [6:0] z_drive = 7'h3c;
  wire [6:0] z_net = z_drive;
  wire [6:0] z_relay_net = z_drive;
  bit z_is_z;
  bit z_is_zero;
  bit z_case_zero;
  force_inout_z_if iz (z_take, z_drop, z_net, z_is_z, z_is_zero, z_case_zero);
  force_inout_z_relay_if izr (z_take, z_drop, z_relay_net);
  initial begin
    #1;
    `checkh(iz.p, 7'h3c);
    `checkh(izr.p, 7'h3c);
    z_drive = 7'h00;
    z_take = 1;
    #1;
    `checkh(z_is_z, 1'b1);
    `checkh(z_is_zero, 1'b0);
    `checkh(z_case_zero, 1'b0);
    `checkh(iz.p === 7'h00, 1'b0);
    `checkh(izr.p === 7'h00, 1'b0);
    `checkh(izr.p === 7'bz, 1'b1);
    `checkh(izr.child.p !== 7'h00, 1'b1);
    z_drop = 1;
    #1;
    `checkh(iz.p, 7'h00);
    `checkh(izr.p, 7'h00);
  end

  // A force three interfaces down, read through a virtual interface
  bit deep_take = 0;
  bit [6:0] deep_drive = 7'h33;
  wire [6:0] deep_net = deep_drive;
  force_inout_deep_if deep (
      deep_take,
      deep_net
  );
  virtual force_inout_z_leaf_if deep_vif;
  initial begin
    bit [6:0] deep_read;
    deep_vif = deep.mid.child;
    #1;
    deep_read = deep_vif.p;
    `checkh(deep_read, 7'h33);
    deep_take = 1;
    #1;
    `checkh(deep.mid.child.p === 7'bz, 1'b1);
    release deep.mid.child.p;
    #1;
    deep_read = deep_vif.p;
    `checkh(deep_read, 7'h33);
    `checkh(deep_net, 7'h33);
  end

  // A force below a relay that drives the net itself, and its release to the drivers
  bit pad_take = 0;
  bit pad_drop = 0;
  bit pad_own = 0;
  bit pad_drive = 1;
  bit [2:0] pad_value = 3'b111;
  wire [2:0] pad_net;
  assign pad_net = pad_drive ? pad_value : 'z;
  force_inout_pad_if pad (
      pad_take,
      pad_drop,
      pad_own,
      pad_net
  );
  initial begin
    #1;
    `checkh(pad_net, 3'b111);
    pad_take = 1;
    #1;
    `checkh(pad_net === 3'bz0z, 1'b1);
    `checkh(pad.leaf.q === 3'bz0z, 1'b1);
    pad_drive = 0;
    pad_own = 1;
    #1;
    `checkh(pad_net === 3'bz0z, 1'b1);
    pad_drop = 1;
    #1;
    `checkh(pad_net, 3'b001);
    `checkh(pad.leaf.q, 3'b001);
    pad_own = 0;
    #1;
    `checkh(pad_net === 3'bzzz, 1'b1);
  end

  initial begin
    #20;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

interface force_inout_if (
    input bit take,
    input bit drop,
    input bit [6:0] value,
    inout wire [6:0] p,
    inout wire [6:0] unused
);
  always @(posedge take) begin
    force p = value;
    force unused = value;
  end
  always @(posedge drop) begin
    release p;
    release unused;
  end
endinterface

// Forces high impedance and compares the port with constants
interface force_inout_z_if (
    input bit take,
    input bit drop,
    inout wire [6:0] p,
    output bit is_z,
    output bit is_zero,
    output bit case_zero
);
  always @(posedge take) begin
    force p = 'z;
    #0;
    is_z = p === 7'bz;
    is_zero = p === 7'h00;
    case (p)
      7'h00: case_zero = 1'b1;
      default: case_zero = 1'b0;
    endcase
  end
  always @(posedge drop) release p;
endinterface

interface force_inout_z_leaf_if (
    input bit take,
    input bit drop,
    inout wire [6:0] p
);
  always @(posedge take) force p = 'z;
  always @(posedge drop) release p;
endinterface

interface force_inout_z_relay_if (
    input bit take,
    input bit drop,
    inout wire [6:0] p
);
  force_inout_z_leaf_if child (.take(take), .drop(drop), .p(p));
endinterface

// Instantiated only below force_inout_relay_if
interface force_inout_leaf_if (
    input bit take,
    input bit drop,
    input bit [6:0] value,
    inout wire [6:0] p
);
  always @(posedge take) force p = value;
  always @(posedge drop) release p;
endinterface

interface force_inout_relay_if (
    input bit take,
    input bit drop,
    input bit [6:0] value,
    inout wire [6:0] p
);
  force_inout_leaf_if child (.take(take), .drop(drop), .value(value), .p(p));
endinterface

interface force_inout_deep_mid_if (
    input bit take,
    inout wire [6:0] p
);
  force_inout_z_leaf_if child (.take(take), .drop(1'b0), .p(p));
endinterface

interface force_inout_deep_if (
    input bit take,
    inout wire [6:0] p
);
  force_inout_deep_mid_if mid (.take(take), .p(p));
endinterface

interface force_inout_pad_leaf_if (
    input bit take,
    input bit drop,
    inout wire [2:0] q
);
  always @(posedge take) force q = 3'bz0z;
  always @(posedge drop) release q;
endinterface

interface force_inout_pad_if (
    input bit take,
    input bit drop,
    input bit own,
    inout wire [2:0] q
);
  force_inout_pad_leaf_if leaf (
      take,
      drop,
      q
  );
  assign q = own ? 3'b001 : 'z;
endinterface

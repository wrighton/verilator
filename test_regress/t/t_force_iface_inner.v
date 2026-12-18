// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Forces between the nets of interfaces inside an interface, whose port is forced too,
// compared with variables by name, in the interface and through a virtual interface

interface inner_if;
  wire [3:0] p;
  logic [3:0] expected = 0;
  wire same = p === expected;
  wire unknown = $isunknown(p);
endinterface

interface outer_if (
    inout wire [3:0] p,
    input wire take_port,
    input wire take_inner,
    input wire feed
);
  inner_if a ();
  inner_if b ();
  // Another driver of b.p, always on, which a force overrides
  assign b.p = 4'h3;
  assign a.p = feed ? p : 4'bz;
  always @(take_port) begin
    if (take_port) force p = 4'hc;
    else release p;
  end
  always @(take_inner) begin
    if (take_inner) force b.p = a.p;
    else release b.p;
  end
endinterface

interface passed_if;
  wire [3:0] p;
  wire [1:0] mode;
endinterface

// Passes its ports, not forced, to nets inside, one of which is forced to that of a forced
// port. Instances with other parameters each drive the net of their own instance only.
interface pass_if #(
    parameter int WIDTH = 4
) (
    inout wire [3:0] p,
    input wire [1:0] mode = 2'b10
);
  logic [WIDTH-1:0] unused = 0;
  passed_if b ();
  assign b.p = p;
  assign b.mode = mode;
endinterface

// Forces a net inside whose own driver may be on, not joined to the port
interface driven_if;
  wire [3:0] p;
endinterface

interface over_if (
    inout wire [3:0] p,
    input wire take_port,
    input wire take_inner,
    input wire on,
    input wire [3:0] value,
    input wire [3:0] forced
);
  driven_if b ();
  assign b.p = on ? value : 4'bz;
  always @(take_port) begin
    if (take_port) force p = 4'hc;
    else release p;
  end
  always @(take_inner) begin
    if (take_inner) begin
      force b.p = forced;
    end else begin
      release b.p;
    end
  end
endinterface

// Forces a net to one of an interface of the same type, or to the port
interface same_if (
    inout wire [3:0] p,
    input wire take,
    input wire on,
    input wire [3:0] value
);
  driven_if a ();
  driven_if b ();
  driven_if c ();
  assign a.p = on ? value : 4'bz;
  assign b.p = 4'h3;
  assign c.p = on ? 4'h6 : 4'bz;
  always @(take) begin
    if (take) begin
      force b.p = a.p;
      force c.p = p;
    end else begin
      release b.p;
      release c.p;
    end
  end
endinterface

interface same_port_if (
    inout wire [3:0] p
);
endinterface

// Forces a net with a driver of its own interface that is always on to one that may be z
interface self_if;
  wire [3:0] p;
  assign p = 4'h3;
endinterface

interface self_outer_if (
    inout wire [3:0] p,
    input wire take
);
  self_if to ();
  always @(take) begin
    if (take) force to.p = p;
    else release to.p;
  end
endinterface

// Drives its port, which one instance leaves open
module open_driver (
    inout wire [3:0] x
);
  logic on = 1;
  logic [3:0] value = 4'h7;
  assign x = on ? value : 4'bz;
endmodule

// Passes on an input port with a default value that has z bits
interface default_net_if;
  wire [7:0] p;
endinterface

module default_driver (
    input wire [7:0] value = {4'bz, 4'h1},
    input wire off,
    default_net_if i
);
  assign i.p = off ? 8'bz : value;
endmodule

// Drives its port with an input that some of its instances leave to a default with z bits
interface part_default_if #(
    parameter logic [1:0] LOW = 2'b01
) (
    inout wire [3:0] y,
    input wire [3:0] value = {2'bz, LOW}
);
  logic off = 0;
  assign y = off ? 4'bz : value;
endinterface

module sink (
    input wire [3:0] d
);
endmodule

// Passes such an input on to an instance
module part_default #(
    parameter logic [1:0] LOW = 2'b10
) (
    input wire [3:0] value = {2'bz, LOW}
);
  sink u_sink (.d(value));
endmodule

interface port_if (
    inout wire [3:0] p
);
endinterface

module t;
  wire [3:0] n;
  logic oe = 1;
  logic [3:0] data = 4'h5;
  logic take_port = 0;
  logic take_inner = 0;
  logic feed = 1;
  logic [3:0] expected;
  logic [3:0] copied;
  logic [7:0] expected_byte;
  logic clk = 0;
  int passes = 0;
  int fails = 0;

  assign n = oe ? data : 4'bz;
  outer_if w (
      .p(n),
      .take_port(take_port),
      .take_inner(take_inner),
      .feed(feed)
  );
  virtual inner_if vif = w.b;

  wire [3:0] passed;
  wire [3:0] source;
  assign passed = 4'h2;
  assign source = oe ? data : 4'bz;
  pass_if u_pass (.p(passed));
  wire [3:0] passed_other;
  assign passed_other = oe ? 4'h7 : 4'bz;
  pass_if #(.WIDTH(5)) u_pass_other (.p(passed_other));
  port_if u_port (.p(source));

  wire [3:0] over_net;
  logic over_port = 0;
  logic over_inner = 0;
  logic over_on = 1;
  logic [3:0] over_value = 4'h2;
  logic [3:0] over_forced = 4'h5;
  assign over_net = 4'h1;
  over_if u_over (
      .p(over_net),
      .take_port(over_port),
      .take_inner(over_inner),
      .on(over_on),
      .value(over_value),
      .forced(over_forced)
  );

  logic same_take = 0;
  logic same_on = 1;
  // A net that may be z, with a forced port, whose reach those of the same type are in
  wire [3:0] same_net;
  assign same_net = same_on ? 4'h1 : 4'bz;
  same_port_if u_same_port (.p(same_net));
  same_if u_same (
      .p(same_net),
      .take(same_take),
      .on(same_on),
      .value(4'h9)
  );

  wire [3:0] open_net;
  port_if u_open_port (.p(open_net));
  open_driver u_connected (.x(open_net));
  open_driver u_open (.x());

  wire [3:0] part_net;
  port_if u_part_port (.p(part_net));
  part_default_if u_part_connected (.y(part_net));
  part_default_if u_part_open (.y());
  part_default u_part_fed (.value(part_net));
  part_default #(.LOW(2'b01)) u_part_unfed ();

  default_net_if u_default_net ();
  default_driver u_default (
      .off(1'b0),
      .i(u_default_net)
  );

  wire [3:0] self_net;
  logic self_on = 1;
  logic self_take = 0;
  logic self_port = 0;
  assign self_net = self_on ? 4'h5 : 4'bz;
  self_outer_if u_self (
      .p(self_net),
      .take(self_take)
  );
  always @(self_port) begin
    if (self_port) force u_self.p = 4'hc;
    else release u_self.p;
  end

  task check_same(input logic [3:0] b, input logic [3:0] c);
    expected = b;
    #1;
    `checkd(u_same.b.p === expected, 1);
    `checkd($isunknown(u_same.b.p), 0);
    `checkd(u_same.b.p, b);
    expected = c;
    #1;
    `checkd(u_same.c.p === expected, 1);
    `checkd(u_same.c.p, c);
  endtask

  task check_over(input logic [3:0] value, input logic known);
    expected = value;
    #1;
    if (known) begin
      `checkd(u_over.b.p === expected, 1);
      `checkd(u_over.b.p, value);
    end
    else `checkd(u_over.b.p === 4'bz, 1);
  endtask

  task check_pass(input logic [3:0] value, input logic known);
    expected = value;
    #1;
    `checkd(u_pass.b.p === expected, known);
    `checkd($isunknown(u_pass.b.p), !known);
    `checkd(u_pass.b.mode === 2'b10, 1);
    `checkd(u_pass_other.b.mode === 2'b10, 1);
    expected = oe ? 4'h7 : 4'h0;
    #1;
    `checkd(u_pass_other.b.p === expected, oe);
    `checkd($isunknown(u_pass_other.b.p), !oe);
  endtask

  assert property (@(posedge clk) w.b.p === expected) ++passes;
  else ++fails;

  task check(input logic [3:0] value, input logic known);
    expected = value;
    w.b.expected = value;
    #1;
    `checkd(w.b.p === expected, known);
    `checkd(w.b.p !== expected, !known);
    `checkd(vif.p === expected, known);
    `checkd(w.b.same, known);
    `checkd(w.b.unknown, !known);
    passes = 0;
    fails = 0;
    clk = 1;
    #1;
    clk = 0;
    #1;
    `checkd(passes, known ? 1 : 0);
    `checkd(fails, known ? 0 : 1);
    if (known) begin
      expected = value + 4'h1;
      #1;
      `checkd(w.b.p === expected, 0);
      `checkd(vif.p !== expected, 1);
    end
  endtask

  initial begin
    #1;
    check(4'h3, 1);
    take_inner = 1;
    #1;
    check(4'h5, 1);
    data = 4'h9;
    #1;
    check(4'h9, 1);
    oe = 0;
    #1;
    check(4'h0, 0);
    take_port = 1;
    #1;
    check(4'hc, 1);
    feed = 0;
    #1;
    check(4'h0, 0);
    take_inner = 0;
    #1;
    check(4'h3, 1);
    feed = 1;
    take_port = 0;
    take_inner = 1;
    #1;
    check(4'h0, 0);
    oe = 1;
    #1;
    check(4'h9, 1);
    check_pass(4'h2, 1);
    force u_port.p = 4'h6;
    release u_port.p;
    #1;
    check_pass(4'h2, 1);
    force u_pass.b.p = u_port.p;
    #1;
    check_pass(4'h9, 1);
    oe = 0;
    #1;
    check_pass(4'h0, 0);
    release u_pass.b.p;
    #1;
    check_pass(4'h2, 1);
    // A force to a net of an interface of the same type, or to a port that is driven
    check_same(4'h3, 4'h6);
    same_take = 1;
    #1;
    check_same(4'h9, 4'h1);
    force u_same_port.p = 4'ha;
    #1;
    check_same(4'h9, 4'ha);
    release u_same_port.p;
    #1;
    check_same(4'h9, 4'h1);
    same_take = 0;
    #1;
    check_same(4'h3, 4'h6);
    // An open port of an instance is driven as its instance drives it
    force u_open_port.p = 4'hc;
    #1;
    `checkd(u_connected.x === 4'hc, 1);
    `checkd(u_open.x === 4'h7, 1);
    `checkd($isunknown(u_open.x), 0);
    u_open.on = 0;
    #1;
    `checkd($isunknown(u_open.x), 1);
    `checkd(u_connected.x === 4'hc, 1);
    release u_open_port.p;

    // One with a default value of which some bits are z keeps the others
    force u_part_port.p = 4'hc;
    #1;
    `checkd(u_part_connected.y, 4'hc);
    copied = u_part_open.y;  // A variable has no z
    `checkd(copied, 4'h1);
    `checkd(u_part_open.y[1:0] === 2'b01, 1);
    `checkd(u_part_open.y === 4'bzz01, 1);
    `checkd(u_part_unfed.value[1:0] === 2'b01, 1);
    `checkd(u_part_unfed.u_sink.d[1:0] === 2'b01, 1);
    release u_part_port.p;
    #1;
    copied = u_part_connected.y;
    `checkd(copied, 4'h1);
    copied = part_net;
    `checkd(copied, 4'h1);

    // An open input port has the z bits of its default value
    expected_byte = 8'h01;
    #1;
    `checkd(u_default_net.p === expected_byte, 0);

    // Of one with a driver that is always on, forced to a net that may be z
    expected = 4'h3;
    #1;
    `checkd(u_self.to.p === expected, 1);
    self_take = 1;
    expected = 4'h5;
    #1;
    `checkd(u_self.to.p === expected, 1);
    `checkd($isunknown(u_self.to.p), 0);
    self_on = 0;
    #1;
    `checkd($isunknown(u_self.to.p), 1);
    self_take = 0;
    self_on = 1;
    expected = 4'h3;
    #1;
    `checkd(u_self.to.p === expected, 1);

    // A force overrides the driver that is on, and a release returns the net to it
    check_over(4'h2, 1);
    over_inner = 1;
    #1;
    check_over(4'h5, 1);
    over_value = 4'h8;
    #1;
    check_over(4'h5, 1);
    over_inner = 0;
    #1;
    check_over(4'h8, 1);
    over_on = 0;
    #1;
    check_over(4'h0, 0);
    over_inner = 1;
    #1;
    check_over(4'h5, 1);
    over_on = 1;
    over_port = 1;
    #1;
    check_over(4'h5, 1);
    over_inner = 0;
    over_port = 0;
    #1;
    check_over(4'h8, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

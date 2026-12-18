// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Under a force of an interface's port, uses of a high impedance whose enable is not formed

interface ifc (
    inout wire [3:0] p
);
endinterface

interface ifc_released (
    inout wire [3:0] released
);
  task free_p();
    release released;
  endtask
endinterface

interface ifc_driven (
    inout wire [3:0] driven
);
endinterface

interface ifc_out (
    inout wire [3:0] by_out
);
endinterface

interface ifc_other (
    inout wire [3:0] other
);
endinterface

interface ifc_net;
  wire [3:0] net;
  logic oe = 0;
  assign net = oe ? 4'h6 : 'z;
endinterface

interface sink (
    input wire [3:0] s
);
  wire [3:0] m;
  assign m = s;
  assign (weak0, weak1) m = 4'hc;
endinterface

// A net of an interface fed by another one
interface fed (
    input wire [3:0] a
);
  wire [3:0] first;
  wire [3:0] second;
  assign first = a;
  assign second = first;
endinterface

module pass (
    input wire [3:0] a,
    output wire [3:0] o
);
  assign o = a;
endmodule

module pass_twice (
    input wire [3:0] a,
    output wire [3:0] o
);
  pass u (
      .a(a),
      .o(o)
  );
endmodule

module pass_inner (
    input wire [3:0] a,
    output wire [3:0] o
);
  wire [3:0] inner;
  assign inner = a;
  assign o = inner;
endmodule

typedef struct {
  logic [1:0] high;
  logic [1:0] low;
} struct_t;

class Expected;
  logic [3:0] value;
endclass

module upward;
  wire [3:0] y;
  assign y = t.n;
endmodule

module out (
    output wire [3:0] o
);
  logic oe = 0;
  assign o = oe ? 4'h9 : 'z;
endmodule

module t;
  wire [3:0] n;
  wire [3:0] n2;
  wire [3:0] n3;
  tri0 [3:0] down;
  assign down = i_forced.p;
  logic oe = 0;

  ifc i_forced (.p(n));

  // Released through a port with a driver outside its interface
  ifc_released i_released (.released(n));
  assign i_released.released = oe ? 4'h3 : 'z;

  // Compared, and resolved with a pull, through such a port
  ifc_driven i_driven (.driven(n2));
  assign i_driven.driven = oe ? 4'h3 : 'z;
  tri1 [3:0] from_port;
  assign from_port = i_driven.driven;

  // An input port of an interface, and a net of one, resolved with a weaker driver
  sink i_sink (.s(i_forced.p));
  ifc_net i_net ();
  wire [3:0] from_net;
  assign from_net = i_net.net;
  assign (weak0, weak1) from_net = 4'h5;

  // Driven by an output
  ifc_out i_out (.by_out(n3));
  out u_out (.o(i_out.by_out));

  // Pulled against the net's type
  for (genvar i = 0; i < 4; ++i) begin : gen_pull
    pullup (weak1) (down[i]);
  end

  // Passed through an instance, a net of an interface, an array, and by an upward name
  wire [3:0] passed;
  pass u_pass (
      .a(n),
      .o(passed)
  );
  fed i_fed (.a(n));
  wire [3:0] elements[2];
  assign elements[1] = n;
  upward u_upward ();

  // In a case statement, with a pull of some bits
  wire [3:0] partly;
  assign partly = i_forced.p;
  pullup (partly[3]);

  // Driven by gates, through an instance
  wire [3:0] gated;
  wire [3:0] gated_passed;
  ifc i_gated (.p(gated));
  bufif1 u_gate[3:0] (gated, 4'h5, oe);
  pass u_gated_pass (
      .a(i_gated.p),
      .o(gated_passed)
  );

  // Compared with a net that another interface, without such a force, feeds
  wire [3:0] n_other;
  wire [3:0] from_other;
  ifc_other i_other (.other(n_other));
  assign n_other = oe ? 4'h7 : 'z;
  assign from_other = i_other.other;

  // Without a driver, forced itself
  wire [3:0] n_undriven;
  ifc_other i_undriven (.other(n_undriven));

  // Through the outputs of two nested instances
  wire [3:0] passed_twice;
  pass_twice u_pass_twice (
      .a(n),
      .o(passed_twice)
  );

  // Through a net inside of an instance
  wire [3:0] passed_inner;
  pass_inner u_pass_inner (
      .a(n),
      .o(passed_inner)
  );

  // Connected through a virtual interface
  wire [3:0] vif_passed;
  pass u_vif_pass (
      .a(vif_z.p),
      .o(vif_passed)
  );

  // Forced to a value whose high impedance is not followed
  wire [3:0] n_from_vif;
  wire [3:0] n_z;
  ifc i_z (.p(n_z));
  virtual ifc vif_z = i_z;
  assign n_from_vif = vif_z.p;
  wire [3:0] n_forced;
  ifc i_forced_vif (.p(n_forced));
  wire [3:0] n_forced_direct;
  ifc i_forced_direct (.p(n_forced_direct));

  // The name of a driver's output, where the net has another driver
  wire [3:0] bus;
  ifc i_bus (.p(bus));
  pass u_bus_pass (
      .a(4'bz),
      .o(bus)
  );
  assign bus = oe ? 4'h6 : 4'bz;

  // Of nets that take a value other than by an assignment or connection of nets
  wire [1:0] parts[2];
  assign parts = '{n[3:2], n[1:0]};
  wire struct_t members;
  assign members = '{n[3:2], n[1:0]};
  wire [3:0] from_vif;
  assign from_vif = vif.p;
  wire [3:0] pulled_up;
  assign (highz0, strong1) pulled_up = 4'b0101;

  virtual ifc vif = i_forced;
  logic [3:0] expected;
  Expected scoreboard = new;

  initial begin
    force i_forced.p = 4'h5;
    // Not joined to that, so named too
    release i_driven.driven;
    release i_out.by_out;
    force i_net.net = 4'b1zz0;
    force i_forced_vif.p = n_from_vif;
    force i_forced_direct.p = vif_z.p;
    #1;
    i_released.free_p();
    if (i_driven.driven !== 4'bzzzz) $stop;
    case (i_driven.driven)
      4'bzzzz: ;
      default: $stop;
    endcase
    if (from_port !== 4'hf) $stop;
    if (i_sink.m !== 4'h5) $stop;
    if (from_net !== 4'h5) $stop;
    if (down !== 4'h0) $stop;
    if (passed !== 4'bzzzz) $stop;
    if (gated_passed !== 4'bzzzz) $stop;
    if (n === from_other) $stop;
    if (n !== n_undriven) $stop;
    if (n !== i_undriven.other) $stop;
    case (n)
      n_undriven: ;
      default: $stop;
    endcase
    case (n_undriven)
      n: ;
      default: $stop;
    endcase
    force n_undriven = 4'h5;
    if (passed_twice !== 4'h5) $stop;
    if (passed_inner !== 4'h5) $stop;
    if (n_forced !== 4'bzzzz) $stop;
    if (vif_passed !== expected) $stop;
    if (n_forced_direct !== 4'bzzzz) $stop;
    if (u_bus_pass.o !== expected) $stop;
    if ({parts[0], parts[1]} !== n) $stop;
    if ({members.high, members.low} !== n) $stop;
    if (from_vif !== n) $stop;
    if (pulled_up !== n) $stop;
    // Variables have no z
    expected = 4'bzzzz;
    if (n !== expected) $stop;
    scoreboard.value = 4'bzzzz;
    if (n !== scoreboard.value) $stop;
    if (!$isunknown(vif.p)) $stop;
    if (i_fed.second !== 4'bzzzz) $stop;
    if (elements[1] !== 4'bzzzz) $stop;
    if (u_upward.y !== 4'bzzzz) $stop;
    case (partly)
      4'b1zzz: ;
      default: $stop;
    endcase
    $finish;
  end
endmodule

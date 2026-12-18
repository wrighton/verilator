// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Force values of interface strength nets that may be z in a way not tracked: the
// unsupported cells of the t_tri_iface_force_matrix value kinds, plus values of unknown
// z-ness.

// An always driven (weak plus a strong driver) or floating interface strength net
interface tgt_if #(
    parameter bit FLOATING = 0
) (
    input bit drv_on
);
  wire [1:0] value;
  if (FLOATING) begin : g_floating
    assign (weak0, weak1) value = drv_on ? 2'b00 : 2'bzz;
  end else begin : g_always
    assign (weak0, weak1) value = 2'b10;
    assign value = drv_on ? 2'b01 : 2'bzz;
  end
endinterface

interface src_if;
  logic [1:0] l4 = 2'b11;
  bit [1:0] b2 = 2'b11;
  wire [1:0] w4 = l4;
  bit ten = 1'b0;
  wire [1:0] wt;
  assign (weak0, weak1) wt = ten ? 2'b10 : 2'bzz;
  tri0 [1:0] ps;
  assign (weak0, weak1) ps = 2'b00;
  wire [1:0] fs;
  assign (weak0, weak1) fs = 2'b10;
endinterface

module const_drv (
    output wire [1:0] o
);
  assign o = 2'b10;
endmodule

module u_partial_net;
  tgt_if tgt (1'b0);
  bit s = 1'b1;
  wire [1:0] r;
  assign r[0] = s;
  task force_value;
    force tgt.value = r;
  endtask
  initial begin
    force tgt.value = r;
  end
endmodule

module u_undriven_net;
  tgt_if tgt (1'b0);
  wire [1:0] r;
  task force_value;
    force tgt.value = r;
  endtask
  initial begin
    force tgt.value = r;
  end
endmodule

module u_tristate_concat;
  tgt_if tgt (1'b0);
  bit ten = 1'b0;
  wire [1:0] r;
  assign r = ten ? 2'b11 : 2'bzz;
  task force_value;
    force tgt.value = {r[0], 1'b1};
  endtask
  initial begin
    force tgt.value = {r[0], 1'b1};
  end
endmodule

module u_func_call;
  tgt_if tgt (1'b0);
  bit d = 1'b0;
  function automatic logic [1:0] fz(input bit x);
    return x ? 2'b01 : 2'bz1;
  endfunction
  task force_value;
    force tgt.value = fz(d);
  endtask
  initial begin
    force tgt.value = fz(d);
  end
endmodule

module u_tristate_cond;
  tgt_if tgt (1'b0);
  bit ten = 1'b0;
  bit c = 1'b1;
  wire [1:0] r;
  assign r = ten ? 2'b11 : 2'bzz;
  task force_value;
    force tgt.value = c ? r : 2'b01;
  endtask
  initial begin
    force tgt.value = c ? r : 2'b01;
  end
endmodule

module u_bitpull_net;
  tgt_if tgt (1'b0);
  bit ten = 1'b0;
  wire [1:0] r;
  assign r = ten ? 2'b11 : 2'bzz;
  pullup (r[0]);
  task force_value;
    force tgt.value = r;
  endtask
  initial begin
    force tgt.value = r;
  end
endmodule

module u_cell_const_net;
  tgt_if tgt (1'b0);
  wire [1:0] r;
  const_drv c (r);
  task force_value;
    force tgt.value = r;
  endtask
  initial begin
    force tgt.value = r;
  end
endmodule

module u_forced_pulled_src;
  tgt_if tgt (1'b0);
  src_if s ();
  initial force s.ps = 2'bzz;
  task force_value;
    force tgt.value = s.ps;
  endtask
  initial begin
    force tgt.value = s.ps;
  end
endmodule

module u_and_z_literal;
  tgt_if tgt (1'b0);
  bit [1:0] m = 2'b11;
  initial begin
    force tgt.value = m & 2'bz1;
  end
endmodule

module u_concat_z_literal;
  tgt_if tgt (1'b0);
  bit d = 1'b1;
  task force_value;
    force tgt.value = {d, 1'bz};
  endtask
  initial begin
    force tgt.value = {d, 1'bz};
  end
endmodule

module u_class_queue;
  tgt_if tgt (1'b0);
  class holder;
    logic [1:0] field;
    logic [1:0] arr[2];
  endclass
  holder held = new;
  initial begin
    force tgt.value = held.field;
    force tgt.value = held.arr[1];
  end
endmodule

// A forced tristate net may be z unless it is an interface strength net
module u_forced_tristate_src;
  tgt_if tgt (1'b0);
  bit ten = 1'b0;
  wire [1:0] r;
  assign r = ten ? 2'b11 : 2'bzz;
  initial begin
    force r = 2'b01;
    force tgt.value = r;
  end
endmodule

// A net with no tristate driver cannot be forced high impedance
module u_plain_z;
  wire [1:0] n;
  assign n = 2'b01;
  initial force n = 2'bz1;
endmodule

// The value of a force of a tristate net of a module needs a known enable too
module u_local_net;
  bit d = 1'b0;
  bit en = 1'b0;
  wire [1:0] n;
  assign n = en ? 2'b10 : 2'bzz;
  function automatic logic [1:0] fz(input bit x);
    return x ? 2'b01 : 2'bz1;
  endfunction
  initial force n = fz(d);
endmodule

module u_ports (
    tgt_if p,
    inout wire [1:0] io
);
  initial begin
    force p.value = io;
  end
endmodule

// A net forced to z through an interface inout port joined to it, passing into a net with a
// weak driver
interface joined_leaf_if (
    inout wire p
);
  initial force p = 1'bz;
endinterface

module u_joined_strength;
  wire value;
  assign value = 1'b0;
  joined_leaf_if child (value);
  wire y;
  assign y = value;
  assign (weak0, weak1) y = 1'b1;
endmodule

// A forced interface net driving, with no z of its own, a net with a weak driver
interface plain_source_if;
  bit en;
  wire n;
  assign n = en ? 1'b0 : 1'bz;
endinterface

interface plain_sink_if;
  plain_source_if s ();
  wire y;
  assign y = s.n;
  assign (weak0, weak1) y = 1'b1;
  initial force s.n = 1'b0;
endinterface

// Forces of 0 and of z through two interface inout ports joined to one net, and a net both
// forced and reached by a force of z through a joined port
interface joined_zero_if (
    inout wire p
);
  initial force p = 1'b0;
endinterface

module u_joined_two;
  wire value;
  assign value = 1'b0;
  joined_zero_if zero (value);
  joined_leaf_if z (value);
  wire y;
  assign y = value;
  assign (weak0, weak1) y = 1'b1;
endmodule

module u_joined_forced;
  wire value;
  assign value = 1'b0;
  joined_leaf_if z (value);
  wire y;
  assign y = value;
  assign (weak0, weak1) y = 1'b1;
  initial #5 force value = 1'b0;
endmodule

// A forced interface net forwarded through a select with a side effect
interface impure_source_if;
  wire [4:0] value = 5'b00011;
endinterface

interface impure_sink_if;
  wire [4:0] y;
  assign (weak0, weak1) y = 5'b01101;
endinterface

module u_impure_forward;
  int count = 0;
  function automatic int pick();
    ++count;
    return count % 5;
  endfunction
  impure_source_if src ();
  impure_sink_if dst ();
  // verilator lint_off SIDEEFFECT
  assign dst.y = count[0] ? {src.value[pick()], 4'b0000} : 'z;
  // verilator lint_on SIDEEFFECT
  initial force src.value = 5'b00z00;
endmodule

module t;
  plain_sink_if plain_sink ();
  u_impure_forward impure_forward ();
  u_joined_two joined_two ();
  u_joined_forced joined_forced ();
  u_partial_net partial_net ();
  u_joined_strength joined_strength ();
  u_undriven_net undriven_net ();
  u_tristate_concat tristate_concat ();
  u_func_call func_call ();
  u_tristate_cond tristate_cond ();
  u_bitpull_net bitpull_net ();
  u_cell_const_net cell_const_net ();
  u_forced_pulled_src forced_pulled_src ();
  u_and_z_literal and_z_literal ();
  u_concat_z_literal concat_z_literal ();
  u_class_queue class_queue ();
  u_forced_tristate_src forced_tristate_src ();
  u_local_net local_net ();
  u_plain_z plain_z ();
  tgt_if port_tgt (1'b0);
  wire [1:0] port_io;
  assign port_io = 2'bzz;
  u_ports ports (
      port_tgt,
      port_io
  );
endmodule

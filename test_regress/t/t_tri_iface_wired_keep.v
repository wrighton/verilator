// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Wand nets driven through references by a module with a value a z may reach, and by a module
// driving a value. Where the value is read from a variable the module assigns a z, continuously
// or procedurally, from a net it leaves undriven, from an input port connected to a variable
// holding a z, or is a z directly, and for a net output ports of instances drive, the drivers are
// resolved. Where it is read from a variable assigned another the module assigns a z, or one
// assigned from an input port tied to a z, and for a net forced through a reference and one with
// a driver in its interface that has a delay or reads a net, the net keeps its drivers.
module pass (
    output wire o,
    input logic v
);
  assign o = v;
endmodule
interface ifc_var;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
interface ifc_proc;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
interface ifc_chain;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
interface ifc_und;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
interface ifc_pzv;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
interface ifc_pvar;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
interface ifc_frc;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
interface ifc_pin;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
interface ifc_dir;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
module drv_var (
    ifc_var i,
    input logic e
);
  logic v;
  assign v = e ? 1'b0 : 1'bz;
  assign i.d = v;
endmodule
module val_var (
    ifc_var i,
    input logic x
);
  assign i.d = x;
endmodule
module drv_proc (
    ifc_proc i,
    input logic e
);
  logic v;
  always_comb v = e ? 1'b0 : 1'bz;
  assign i.d = v;
endmodule
module val_proc (
    ifc_proc i,
    input logic x
);
  assign i.d = x;
endmodule
module drv_chain (
    ifc_chain i,
    input logic e
);
  logic a;
  logic v;
  assign a = e ? 1'b0 : 1'bz;
  assign v = a;
  assign i.d = v;
endmodule
module val_chain (
    ifc_chain i,
    input logic x
);
  assign i.d = x;
endmodule
module drv_und (
    ifc_und i
);
  wire v;
  assign i.d = v;
endmodule
module val_und (
    ifc_und i,
    input logic x
);
  assign i.d = x;
endmodule
module drv_pzv (
    ifc_pzv i,
    input logic p
);
  assign i.d = p;
endmodule
module val_pzv (
    ifc_pzv i,
    input logic x
);
  assign i.d = x;
endmodule
module drv_pvar (
    ifc_pvar i,
    input wire p
);
  logic v;
  assign v = p;
  assign i.d = v;
endmodule
module val_pvar (
    ifc_pvar i,
    input logic x
);
  assign i.d = x;
endmodule
module drv_frc (
    ifc_frc i,
    input logic p
);
  assign i.d = p;
endmodule
module val_frc (
    ifc_frc i,
    input logic x
);
  assign i.d = x;
endmodule
module drv_pin (
    ifc_pin i,
    input logic p
);
  pass u (
      i.d,
      p
  );
endmodule
module val_pin (
    ifc_pin i,
    input logic x
);
  assign i.d = x;
endmodule
module drv_dir (
    ifc_dir i,
    input logic e
);
  assign i.d = e ? 1'b0 : 1'bz;
endmodule
module val_dir (
    ifc_dir i,
    input logic x
);
  assign i.d = x;
endmodule
interface ifc_pinz;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
module pass_vz (
    output wire o,
    input logic e
);
  logic a;
  logic v;
  assign a = e ? 1'b0 : 1'bz;
  assign v = a;
  assign o = v;
endmodule
module drv_pinz (
    ifc_pinz i,
    input logic e
);
  pass_vz u (
      i.d,
      e
  );
endmodule
module val_pinz (
    ifc_pinz i,
    input logic x
);
  assign i.d = x;
endmodule
interface ifc_pio;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
module pass_io (
    inout wire io,
    input logic v
);
  assign io = v;
endmodule
module drv_pio (
    ifc_pio i,
    input logic v
);
  pass_io u (
      i.d,
      v
  );
endmodule
module val_pio (
    ifc_pio i,
    input logic x
);
  assign i.d = x;
endmodule
interface ifc_pins;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
module pass_s (
    output wire o,
    input logic v
);
  assign (weak0, weak1) o = v;
endmodule
module drv_pins (
    ifc_pins i,
    input logic v
);
  pass_s u (
      i.d,
      v
  );
endmodule
module val_pins (
    ifc_pins i,
    input logic x
);
  assign i.d = x;
endmodule
interface ifc_kz;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
module pass_z (
    output wire o,
    input logic e
);
  assign o = e ? 1'b0 : 1'bz;
endmodule
module drv_kz0 (
    ifc_kz i,
    input logic e
);
  pass_z u (
      i.d,
      e
  );
endmodule
module drv_kz1 (
    ifc_kz i,
    input logic e
);
  assign i.d = e ? 1'b1 : 1'bz;
endmodule
interface ifc_dly;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
  logic o = 1'b1;
  assign #1 d = o;
endinterface
interface ifc_own (
    input wire p
);
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
  assign d = p;
endinterface
module val_dly (
    ifc_dly i,
    input logic x
);
  assign i.d = x;
endmodule
module val_own (
    ifc_own i,
    input logic x
);
  assign i.d = x;
endmodule

module t;
  logic e = 1'b0;
  logic x = 1'b1;
  logic zv = 1'bz;
  wire pn = 1'b1;
  ifc_dly u_dly ();
  ifc_own u_own (pn);
  val_dly x_dly (
      u_dly,
      x
  );
  val_own x_own (
      u_own,
      x
  );
  initial force u_frc.d = 1'b1;
  // Test: an output port giving a z taking no part
  // An output port whose value a z reaches through a variable keeping the net's drivers
  ifc_pinz u_pinz ();
  drv_pinz d_pinz (
      u_pinz,
      e
  );
  val_pinz x_pinz (
      u_pinz,
      x
  );
  // An output port driven with a strength keeping the net's drivers
  ifc_pins u_pins ();
  drv_pins d_pins (
      u_pins,
      x
  );
  val_pins x_pins (
      u_pins,
      x
  );
  // An inout port keeping the net's drivers
  ifc_pio u_pio ();
  drv_pio d_pio (
      u_pio,
      x
  );
  val_pio x_pio (
      u_pio,
      x
  );
  ifc_kz u_kz ();
  drv_kz0 d_kz0 (
      u_kz,
      e
  );
  drv_kz1 d_kz1 (
      u_kz,
      e
  );
  initial begin
    #1;
    e_kz_check();
  end
  task automatic e_kz_check;
    wait (e);
    #0;
    `checkh(u_kz.d, 1'b0);
  endtask
  ifc_var u_var ();
  ifc_proc u_proc ();
  ifc_chain u_chain ();
  ifc_und u_und ();
  ifc_pzv u_pzv ();
  ifc_pvar u_pvar ();
  ifc_frc u_frc ();
  ifc_pin u_pin ();
  ifc_dir u_dir ();
  drv_var d_var (
      u_var,
      e
  );
  val_var x_var (
      u_var,
      x
  );
  drv_proc d_proc (
      u_proc,
      e
  );
  val_proc x_proc (
      u_proc,
      x
  );
  drv_chain d_chain (
      u_chain,
      e
  );
  val_chain x_chain (
      u_chain,
      x
  );
  drv_und d_und (u_und);
  val_und x_und (
      u_und,
      x
  );
  drv_pzv d_pzv (
      u_pzv,
      zv
  );
  val_pzv x_pzv (
      u_pzv,
      x
  );
  drv_pvar d_pvar (
      u_pvar,
      1'bz
  );
  val_pvar x_pvar (
      u_pvar,
      x
  );
  drv_frc d_frc (
      u_frc,
      x
  );
  val_frc x_frc (
      u_frc,
      x
  );
  drv_pin d_pin (
      u_pin,
      x
  );
  val_pin x_pin (
      u_pin,
      x
  );
  drv_dir d_dir (
      u_dir,
      e
  );
  val_dir x_dir (
      u_dir,
      x
  );
  initial begin
    #1;
    `checkh(u_var.d, 1'b1);
    `checkh(u_proc.d, 1'b1);
    `checkh(u_und.d, 1'b1);
    `checkh(u_pzv.d, 1'b1);
    `checkh(u_dir.d, 1'b1);
    e = 1'b1;
    #1;
    `checkh(u_var.d, 1'b0);
    `checkh(u_proc.d, 1'b0);
    `checkh(u_dir.d, 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Leela Pakanati
// SPDX-License-Identifier: CC0-1.0

interface iface;
  logic a, b;
  // Dotted path to non-existent signal
  modport mp1(input .in(nonexist.sig));
  // Complex expression not supported as modport expression
  modport mp2(input .in(~a));
endinterface

interface iface_inner;
  logic v;
endinterface

interface iface_port (
    iface_inner ip
);
  // Dotted path through interface port to non-existent signal
  modport mp3(input .in(ip.nonexist));
  logic [7:0] vec;
  // Member select of a variable without members
  modport mp4(input .in(vec.foo));
endinterface

// Names outside the interface, of an instance and a variable beside it
interface iface_peer;
  logic z;
  modport mp5(input.peer(z), input.q(peer.v));
  modport mp6(input.q2(sib));
  modport mp7(input.q3(peer.v));
endinterface

// A variable of a package, of the name of one of the interface
package pkg_e;
  logic d;
endpackage
interface iface_pkg;
  logic d;
  modport mp10(input.q(pkg_e::d));
endinterface

// Two ports of one name, even naming one variable
interface iface_dup;
  logic d, o;
  modport mp8(input.d(o), input.w(d), input.w(iface_dup.d));
endinterface

module t;
  iface intf ();
  iface_inner inner ();
  iface_port intf_port (inner);
  iface_inner peer ();
  logic sib;
  iface_peer intf_peer ();
  iface_dup intf_dup ();
  iface_pkg intf_pkg ();
endmodule

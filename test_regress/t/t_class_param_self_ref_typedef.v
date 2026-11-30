// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// IEEE 1800-2023 8.25.1: inside a parameterized class, a bare class name used
// without #() denotes the current specialization. A typedef reached through
// such a self reference must resolve against the specialization's type
// parameters, not the template's defaults. Covers both a typedef declared in
// the class itself and one inherited from a base class. With a parameter list,
// or through a typedef, the name denotes that specialization instead, the
// default one for #(), also in out-of-block methods. A bare reference from a
// nested class denotes the specialization enclosing it.

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

package pkg;
  class item_base #(
      type DATA = int
  );
    DATA value;
  endclass

  class holder #(
      type FIN = int
  );
    typedef item_base#(FIN) my_item_t;

    virtual function holder::my_item_t get_bare();
      my_item_t item;
      return item;
    endfunction
  endclass

  // Same, but the typedef is inherited from a base class instead.
  class base_holder #(
      type FIN = int
  );
    typedef item_base#(FIN) my_item_t;
  endclass

  class derived #(
      type FIN = int
  ) extends base_holder #(FIN);
    virtual function derived::my_item_t get_bare();
      my_item_t item;
      return item;
    endfunction
  endclass
endpackage

// Another class of the same name
package srp;
  class sr;
    typedef logic [2:0] T;
  endclass
endpackage

// Through a typedef of the class, and from a nested class, also when the class names
// another specialization
class sr #(
    int K = 5
);
  typedef logic [K-1:0] T;
  typedef sr#() D;
  typedef sr B;
  typedef sr#(8) E;
  D::T vd;
  B::T vb;
  E::T ve;
  sr#()::T va;
  sr#(.K(K))::T vi;
  sr#(2)::T v2;
  srp::sr::T vo;
  class N;
    sr::T vn;
    sr#()::T vnd;
    srp::sr::T vno;
  endclass
  N n = new;
endclass

// Specialized through a chain of extended type parameters
virtual class bc #(
    int K = 128,
    int B = 128
);
  typedef enum {
    S128 = 128,
    S256 = 256
  } ks_e;
  typedef bit [K-1:0] key_t;
  localparam int DK = bc#()::K;
  localparam int CK = bc::K;
  ks_e ks;
  int kw;
  static function int width();
    return K;
  endfunction
  extern virtual function void set_key(bit [K-1:0] key, bc#()::ks_e k = bc#()::S128);
  function void set_in(bc#()::ks_e k = bc#()::S256);
    ks = ks_e'(k);
  endfunction
  function void set_vals(bc#(128, 128)::ks_e k, bc#(K, B)::ks_e c, bc::ks_e b);
    ks = ks_e'(k);
    if (c != b) `stop;
  endfunction
  function int dwidth();
    return $bits(bc#()::key_t) + 1000 * bc#()::width();
  endfunction
  function int cwidth();
    return $bits(bc::key_t) + 1000 * bc::width();
  endfunction
endclass

function void bc::set_key(bit [K-1:0] key, bc#()::ks_e k = bc#()::S128);
  ks = ks_e'(k);
  kw = $bits(key);
endfunction

virtual class mo #(
    type T = bc#(),
    int IV = 128
) extends T;
endclass

class aes #(
    int K = 256,
    int B = 128
) extends bc #(K, B);
endclass

class gm #(
    type T = bc#(),
    int K = 256,
    int B = 128,
    int IV = 96
) extends mo #(T, IV);
  extern virtual function void set_key(bit [K-1:0] key, bc#()::ks_e k = bc#()::S128);
  function T::ks_e of(bc#()::ks_e k);
    return T::ks_e'(k);
  endfunction
endclass

function void gm::set_key(bit [K-1:0] key, bc#()::ks_e k = bc#()::S128);
  super.set_key(key, k);
endfunction

class gcm #(
    type T = bc#(),
    int K = 256,
    int B = 128,
    int IV = 96
) extends gm #(T, K, B, IV);
endclass

module t;
  import pkg::*;

  // Non-default parameters, so the specialization differs from the template
  // default and the bug is observable.
  holder #(byte) h;
  derived #(shortint) d;

  initial begin
    automatic holder #(byte)::my_item_t got;
    automatic derived #(shortint)::my_item_t got_inherited;
    h = new;
    got = h.get_bare();
    `checkd($bits(got.value), 8);
    d = new;
    got_inherited = d.get_bare();
    `checkd($bits(got_inherited.value), 16);
  end

  // Through a typedef, and from a nested class
  initial begin
    automatic sr #(13) s = new;
    `checkd($bits(s.vd), 5);
    `checkd($bits(s.vb), 5);
    `checkd($bits(s.n.vn), 13);
    `checkd($bits(s.n.vnd), 5);
    `checkd($bits(s.ve), 8);
    `checkd($bits(s.va), 5);
    `checkd($bits(s.vi), 13);
    `checkd($bits(s.v2), 2);
    `checkd($bits(s.vo), 3);
    `checkd($bits(s.n.vno), 3);
  end

  // The default specialization named with #() in a specialization
  initial begin
    automatic gcm #(aes#(256), 256) g = new;
    automatic aes #(256) a = new;
    `checkd(a.DK, 128);
    `checkd(a.CK, 256);
    `checkd(a.dwidth(), 128128);
    `checkd(a.cwidth(), 256256);
    g.set_key('1, bc#()::S256);
    `checkd(g.ks, 256);
    `checkd(g.kw, 256);
    g.set_key('1);
    `checkd(g.ks, 128);
    a.set_in();
    `checkd(a.ks, 256);
    a.set_in(bc#()::S128);
    `checkd(a.ks, 128);
    a.set_vals(bc#()::S256, aes#(256)::S128, aes#(256)::S128);
    `checkd(a.ks, 256);
    `checkd(g.of(bc#()::S256), 256);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

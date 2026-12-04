// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package w_pkg;
  typedef struct packed {
    logic [999:0] a;
    logic [446:0] b;
  } s_t;
  // Not yet a constant where a reference below is first elaborated
  localparam int W = $bits(s_t);
endpackage

class item_c #(
    int W = 8
);
  bit [W-1:0] d;
endclass

class iter_c #(
    type T = int
);
  T obj;
  function new(T o);
    obj = o;
  endfunction
endclass

// Type parameters whose defaults read other parameters
class mon_c #(
    int W = 64,
    type REQ = item_c#(W),
    RSP = REQ
);
  typedef mon_c#(W, REQ, RSP) self_t;
  REQ req;
  RSP rsp;
  function iter_c#(self_t) iter();
    iter_c #(self_t) it = new(this);
    return it;
  endfunction
endclass

// Statics count the specializations of a class that are made
package count_pkg;
  int count = 0;
  function automatic int note();
    count++;
    return count;
  endfunction
endpackage

class noisy_c #(
    int W = 8
);
  static int s = count_pkg::note();
  bit [W-1:0] d;
endclass

class other_c;
endclass

// No specialization of the default is made for a reference giving another type
class mon2_c #(
    int W = 64,
    type REQ = noisy_c#(W),
    RSP = REQ
);
  REQ req;
endclass

// Classes of one name in different scopes are other templates
package pa;
  class id_c #(
      int W = 1
  );
    static int id = 1;
  endclass
endpackage
package pb;
  class id_c #(
      int W = 1
  );
    static int id = 2;
  endclass
endpackage
class outer_a;
  class id_c #(
      int W = 1
  );
    static int id = 3;
  endclass
endclass
class outer_b;
  class id_c #(
      int W = 1
  );
    static int id = 4;
  endclass
endclass
class mon3_c #(
    int W = 1,
    type REQ = pa::id_c#(W)
);
  static function int which();
    return REQ::id;
  endfunction
endclass
class mon4_c #(
    int W = 1,
    type REQ = outer_a::id_c#(W)
);
  static function int which();
    return REQ::id;
  endfunction
endclass

// A four-state value names another specialization than a two-state one
class bits_c #(
    logic [3:0] P = 4'b0000
);
  static function string s();
    return $sformatf("%b", P);
  endfunction
endclass
class mon5_c #(
    logic [3:0] Q = 4'b0000,
    type REQ = bits_c#(Q)
);
  static function string s();
    return REQ::s();
  endfunction
endclass

// A type pin of the width its default reads but other bounds or direction is another type
class vec_c #(
    int W = 7,
    type T = logic [W-1:0]
);
  static function int left();
    return $left(T);
  endfunction
  static function int low();
    return $low(T);
  endfunction
endclass
class vec2_c #(
    int W = 4,
    type T = logic [1:0][W-1:0]
);
  static function int left();
    return $left(T);
  endfunction
endclass
interface vec_if #(
    parameter int W = 7,
    parameter type T = logic [W-1:0]
);
  T t;
endinterface

module t;
  /* verilator lint_off ASCRANGE */
  vec_if #(.T(logic [6:0])) vi_same ();
  vec_if #(.W(7), .T(logic [0:6])) vi_rev ();
  vec_if #(.W(7), .T(logic [7:1])) vi_off ();
  /* verilator lint_on ASCRANGE */

  initial begin
    automatic vec_c #() v_none = new;
    automatic vec_c #(7, logic [6:0]) v_same = v_none;
    automatic vec2_c #() v2_none = new;
    automatic vec2_c #(4, logic [1:0][3:0]) v2_same = v2_none;
    automatic virtual vec_if vi = vi_same;
    `checkd(vec_c#(7, logic [6:0])::left(), 6);
    /* verilator lint_off ASCRANGE */
    `checkd(vec_c#(7, logic [0:6])::left(), 0);
    `checkd(vec_c#(7, logic [7:1])::low(), 1);
    `checkd(vec2_c#(4, logic [0:1][3:0])::left(), 0);
    /* verilator lint_on ASCRANGE */
    `checkd(vec2_c#(4, logic [1:0][3:0])::left(), 1);
    `checkd($left(vi.t), 6);
    `checkd($left(vi_rev.t), 0);
    vi_rev.t = 7'b1000000;
    `checkd(vi_rev.t[0], 1'b1);
    `checkd($low(vi_off.t), 1);
    vi_off.t = 7'b0000001;
    `checkd(vi_off.t[1], 1'b1);
  end

  initial begin
    // The same specialization however written
    automatic mon_c #() m_none = new;
    automatic mon_c #(64) m_w = m_none;
    automatic mon_c #(64, item_c#(64)) m_wq = m_w;
    automatic mon_c #(64, item_c#(64), item_c#(64)) m_all = m_wq;
    automatic mon_c #(.RSP(item_c#(64)), .W(64)) m_named = m_all;
    automatic mon_c #(.REQ(item_c#(64))) m_req = m_named;
    // Of a width read from a package, written as an expression or not
    automatic mon_c #(.W(w_pkg::W + 1)) m_expr = new;
    automatic mon_c #(1448, item_c#(1448), item_c#(1448)) m_lit = m_expr;
    // Others than the defaults
    automatic mon_c #(64, item_c#(8)) m_other = new;
    automatic mon_c #(64, item_c#(8), item_c#(8)) m_other_all = m_other;
    automatic mon_c #(64, item_c#(64), item_c#(4)) m_rsp = new;
    automatic iter_c #(mon_c#(1448)) it = m_lit.iter();
    automatic mon2_c #(32, other_c) m2_other = new;
    automatic mon2_c #(16, other_c, other_c) m2_other_all = new;
    automatic mon2_c #(32, noisy_c#(8)) m2_noisy = new;
    m_req.req = new;
    `checkd($bits(m_req.req.d), 64);
    `checkd($bits(m_req.rsp.d), 64);
    `checkd(it.obj == m_expr, 1'b1);
    m_other_all.req = new;
    m_other_all.rsp = new;
    `checkd($bits(m_other_all.req.d), 8);
    `checkd($bits(m_other_all.rsp.d), 8);
    m_rsp.req = new;
    m_rsp.rsp = new;
    `checkd($bits(m_rsp.req.d), 64);
    `checkd($bits(m_rsp.rsp.d), 4);
    `checkd(mon3_c#(1, pb::id_c#(1))::which(), 2);
    `checkd(mon3_c#(1)::which(), 1);
    `checkd(mon4_c#(1, outer_b::id_c#(1))::which(), 4);
    `checkd(mon4_c#(1)::which(), 3);
    if (mon5_c#(4'b0000, bits_c#(4'bxxxx))::s() != "xxxx") $stop;
    if (mon5_c#(4'b0000)::s() != "0000") $stop;
    // Only noisy_c#(8)
    `checkd(count_pkg::count, 1);
    m2_noisy.req = new;
    `checkd($bits(m2_noisy.req.d), 8);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

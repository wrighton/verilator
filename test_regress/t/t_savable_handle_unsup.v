// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface ifc;
  int v;
endinterface

class Obj;
  int n;
endclass

package hp;
  class PObj;
    int n;
  endclass
  PObj h;
endpackage

class Held;
  static Obj h;
endclass

module t (
    input clk,
    output int o
);
  ifc i ();
  typedef struct {
    int a;
    logic [94:0] w;
  } plain_t;
  typedef struct {
    int a;
    plain_t in;
    Obj h;
    Obj h2;
  } with_handle_t;
  Obj h;
  virtual ifc vi;
  event e;
  Obj hq[$];
  with_handle_t s;
  plain_t pq[$];
  with_handle_t hs[$];
  int ka[Obj];
  plain_t pa[2];
  plain_t pd[];
  plain_t pas[int];
  plain_t pw[*];
  Obj ha[2];
  int plain;
  always @(posedge clk) begin
    plain <= plain + 1;
    if (plain == 1) begin
      h = Held::h;
      vi = i;
      hq.push_back(h);
      s.h = h;
      s.h2 = h;
      pq.push_back(pa[1]);
      hs.push_back(s);
      ka[h] = 1;
      pa[plain%2].a = plain;
      pd = new[1];
      pas[plain] = pa[0];
      pw[plain] = pa[1];
      ha[0] = h;
      ha[1] = h;
      ->e;
    end
  end
  always @(e)
    o = plain + vi.v + hq.size() + (s.h == s.h2 ? 1 : 0) + pq.size() + hs.size() + ka.size() + pd.size() + pas.size() + pw.size() + (h == null ? 1 : 0)
      + (ha[0] == ha[1] ? 1 : 0) + (hp::h == null ? 1 : 0);
endmodule

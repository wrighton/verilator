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
    Obj h;
    Obj h2;
  } with_handle_t;
  typedef struct {
    int a;
    logic [94:0] w;
  } plain_t;
  Obj h;
  virtual ifc vi;
  event e;
  Obj hq[$];
  with_handle_t s;
  plain_t pq[$];
  with_handle_t hs[$];
  int ka[Obj];
  plain_t pa[2];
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
      ->e;
    end
  end
  always @(e)
    o = plain + vi.v + hq.size() + (s.h == s.h2 ? 1 : 0) + pq.size() + hs.size() + ka.size() + (h == null ? 1 : 0);
endmodule

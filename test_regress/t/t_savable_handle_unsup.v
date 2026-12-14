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
  } with_handle_t;
  Obj h;
  virtual ifc vi;
  event e;
  Obj hq[$];
  with_handle_t s;
  int plain;
  always @(posedge clk) begin
    plain <= plain + 1;
    if (plain == 1) begin
      h = Held::h;
      vi = i;
      hq.push_back(h);
      s.h = h;
      ->e;
    end
  end
  always @(e) o = plain + vi.v + hq.size() + (s.h == null ? 1 : 0) + (h == null ? 1 : 0);
endmodule

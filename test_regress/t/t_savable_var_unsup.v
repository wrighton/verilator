// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface ifc;
  int v;
endinterface
class Held;
  typedef struct {
    int a;
    int b;
  } pair_t;
  static pair_t s;
endclass

module t (
    input clk,
    output int o
);
  ifc i0 ();
  ifc i1 ();
  typedef struct {
    int a;
    logic [94:0] w;
  } plain_t;
  typedef union {
    int a;
    bit [31:0] b;
  } word_t;
  virtual ifc vi;
  virtual ifc va[2];
  event e;
  event ea[2];
  word_t u;
  plain_t pq[$];
  plain_t pa[2];
  plain_t pd[];
  plain_t pas[int];
  plain_t pw[*];
  int pk[plain_t];
  plain_t ps;
  logic d;
  int plain;
  initial begin
    vi = i0;
    va[0] = i0;
    va[1] = i1;
  end
  always @(posedge clk) begin
    plain <= plain + 1;
    if (plain == 1) begin
      u.a = plain;
      Held::s.a = plain;
      pq.push_back(pa[1]);
      pa[plain%2].a = plain;
      pd = new[1];
      pas[plain] = pa[0];
      pw[plain] = pa[1];
      pk[pa[0]] = plain;
      ps.a = plain;
      d = 1'b1;
      ->e; ->ea[0]; ->ea[1];
    end
  end
  always @(e or ea[0])
    o = plain + vi.v + va[0].v + va[1].v + u.b + Held::s.a + pq.size() + pd.size() + pas.size() + pw.size() + pk.size();
  always @(ea[1]) o = 0;
  // A sampled value function's past values, and a clocking block's skewed samples
  always @(posedge clk) if ($past(ps) == ps) o = 1;
  clocking cb @(posedge clk);
    input #3 d;
  endclocking
  always @(cb) o = int'(cb.d);
endmodule
